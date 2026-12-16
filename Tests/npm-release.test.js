const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync, existsSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join, resolve } = require('node:path');
const { test } = require('node:test');
const { REPOSITORY, MAIN, git, allowed, releaseNotes } = require('../.github/scripts/release-plan');
const {
    registryVersion, remoteRef, planRelease, checkoutCandidate, archiveIntegrity, commitRelease, publishRelease, finalizeRelease,
} = require('../.github/scripts/npm-release');

const root = resolve(__dirname, '..');
const now = Date.parse('2026-12-15T10:00:00Z');
const hour = 60 * 60 * 1000;
const changelog = `# Changelog\n\n## [Unreleased]\n\n### Fixed\n\n- Fix something.\n\n## [1.4.0] - 2026-12-05\n\n- Existing notes.\n\n[Unreleased]: https://github.com/${REPOSITORY}/compare/v1.4.0...HEAD\n[1.4.0]: historical link\n`;

function fixture(t, { tagged = true, notes = changelog } = {}) {
    const previous = process.cwd();
    const tmp = mkdtempSync(join(tmpdir(), 'quickquit-release-test-'));
    const repo = join(tmp, 'source');
    mkdirSync(repo);
    process.chdir(repo);
    t.after(() => {
        process.chdir(previous);
        rmSync(tmp, { force: true, recursive: true });
    });
    git('init', '-q', '-b', 'main');
    git('config', 'user.name', 'Test maintainer');
    git('config', 'user.email', 'maintainer@example.invalid');
    git('config', 'commit.gpgsign', 'false');
    git('config', 'tag.gpgsign', 'false');
    git('config', 'core.hooksPath', '/dev/null');
    git('init', '-q', '--bare', join(tmp, 'remote.git'));
    git('remote', 'add', 'origin', join(tmp, 'remote.git'));
    writeFileSync('package.json', '{\n  "name": "quickquit",\n  "version": "1.4.0"\n}\n');
    writeFileSync('CHANGELOG.md', notes);
    git('add', '.');
    let id = 0;
    function commit(subject, { age = 25 * hour, body, file } = {}) {
        writeFileSync(file || `change-${++id}`, subject);
        git('add', '.');
        const date = new Date(now - age).toISOString();
        execFileSync('git', ['commit', '-qm', subject, ...(body ? ['-m', body] : [])], {
            env: { ...process.env, GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date },
        });
        return git('rev-parse', 'HEAD').trim();
    }
    const base = commit('Initial version');
    if (tagged) git('tag', '-a', 'v1.4.0', '-m', 'Previous release');
    const arrivals = [];
    function sync({ reported = true, pushedAt } = {}) {
        const before = remoteRef(MAIN);
        const after = git('rev-parse', 'HEAD').trim();
        git('push', '-q', 'origin', `HEAD:${MAIN}`, '--tags');
        if (reported && before !== after) {
            arrivals.push({ before, after, timestamp: pushedAt ?? git('show', '-s', '--format=%cI', after).trim() });
        }
    }
    sync();
    const versions = new Map();
    const releases = new Map();
    const ports = {
        readRef: remoteRef,
        registry: async version => versions.get(version) ?? null,
        release: async version => releases.get(version) ?? null,
        activity: async () => arrivals,
        publish: async path => versions.set('1.4.1', archiveIntegrity(path)),
        createRelease: async (tag, body) => releases.set(tag.slice(1), { body }),
    };
    async function plan(options = {}) {
        git('fetch', '-q', '--tags', 'origin');
        return planRelease({ source: git('rev-parse', 'HEAD').trim(), now, ...ports, ...options });
    }
    function revert(sha, merge = false) {
        const date = new Date(now - 25 * hour).toISOString();
        execFileSync('git', ['revert', '--no-edit', ...(merge ? ['-m', '1'] : []), sha], {
            env: { ...process.env, GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date },
        });
        return git('rev-parse', 'HEAD').trim();
    }
    return { base, tmp, commit, sync, plan, revert, ports, versions, releases, arrivals };
}

for (const [label, age, expected] of [['23 hours 59 minutes', 24 * hour - 60_000, undefined],
    ['exactly 24 hours', 24 * hour, 'new'], ['more than 24 hours', 25 * hour, 'new']]) {
    test(`commit age of ${label}`, async t => {
        const repo = fixture(t);
        repo.commit('fix: restore window', { age });
        repo.sync();
        assert.equal((await repo.plan()).mode, expected);
    });
}

const emergency = {
    repository: REPOSITORY, ref: MAIN, event: 'workflow_dispatch', emergency: 'true', expectedVersion: '1.5.1',
};

function recentPatch(t) {
    const repo = fixture(t);
    writeFileSync('package.json', JSON.stringify({ name: 'quickquit', version: '1.5.0' }));
    repo.commit('Previous release');
    git('tag', 'v1.5.0');
    repo.commit('fix(settings): prevent a crash when minimizing Settings', { age: hour });
    repo.sync();
    return repo;
}

test('only the explicit emergency dispatch skips the 24-hour wait', async t => {
    const repo = recentPatch(t);
    for (const event of ['schedule', 'workflow_dispatch']) {
        assert.match((await repo.plan({ ...emergency, event, emergency: 'false', expectedVersion: '' })).reason, /quiet/);
    }
    const plan = await repo.plan(emergency);
    assert.equal(plan.mode, 'new');
    assert.equal(plan.version, '1.5.1');
    repo.versions.set('1.5.1', 'another archive');
    await assert.rejects(repo.plan(emergency), /npm already has/);
    repo.arrivals.length = 0;
    await assert.rejects(repo.plan(emergency), /Waiting for GitHub/);
});

test('emergency dispatch rejects other repositories, refs, events and unexpected versions', async t => {
    const repo = recentPatch(t);
    for (const override of [
        { repository: 'fork/QuickQuit' }, { ref: 'refs/heads/develop' }, { event: 'schedule' },
        { expectedVersion: '' }, { expectedVersion: '1.5.2' }, { expectedVersion: '1.5.1\n' },
    ]) {
        await assert.rejects(repo.plan({ ...emergency, ...override }));
    }
    repo.commit('feat: unrelated new feature', { age: hour });
    repo.sync();
    await assert.rejects(repo.plan(emergency));
});

test('a new non-release commit resets the clock even if it is documentation', async t => {
    const repo = fixture(t);
    repo.commit('feat: add settings');
    repo.commit('docs: explain settings', { age: hour });
    repo.sync();
    assert.match((await repo.plan()).reason, /quiet/);
});

test('server arrival time resets the clock for a backdated push', async t => {
    const repo = fixture(t);
    const after = repo.commit('fix: use the current window');
    repo.sync({ reported: false });
    assert.match((await repo.plan()).reason, /Waiting for GitHub/);
    repo.arrivals.push({ before: repo.base, after, pushed_at: new Date(now - hour).toISOString() });
    assert.match((await repo.plan()).reason, /quiet/);
});

test('a release-shaped subject cannot hide a newly pushed batch of backdated changes', async t => {
    const repo = fixture(t);
    repo.commit('feat: add settings');
    repo.commit('chore(release): v1.4.0');
    repo.sync({ pushedAt: new Date(now - hour).toISOString() });
    assert.match((await repo.plan()).reason, /Waiting for GitHub|quiet/);
});

for (const [label, messages, version] of [
    ['patch', ['fix(window): restore window'], '1.4.1'],
    ['minor', ['feat: add settings (#42)'], '1.5.0'],
    ['major', ['feat(settings)!: replace preferences'], '2.0.0'],
    ['major from a breaking footer', [['refactor(config): simplify settings', 'BREAKING CHANGE: update the settings keys']], '2.0.0'],
    ['highest bump across several commits', ['ci: check packaging', 'fix: correct retry', 'feat: add command', 'test: add coverage'], '1.5.0'],
    ['breaking change takes precedence over features and fixes', ['fix: correct retry', 'feat: add command', 'fix(cli)!: change exit status'], '2.0.0'],
    ['documentation and chores only', ['docs: update the manual', 'chore: update tooling'], undefined],
    ['tests, style and CI only', ['test: add coverage', 'style: align output', 'ci: test packages'], undefined],
    ['empty range', [], undefined],
]) {
    test(label, async t => {
        const repo = fixture(t);
        for (const message of messages) {
            const [subject, body] = Array.isArray(message) ? message : [message];
            repo.commit(subject, { body });
        }
        repo.sync();
        assert.equal((await repo.plan()).version, version);
    });
}

test('a prepared release commit never counts as a change or restarts the clock', async t => {
    const repo = fixture(t);
    repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const sha = await commitRelease(candidate.plan, candidate, repo.ports);
    repo.arrivals.push({ before: candidate.plan.source, after: sha, timestamp: new Date(now - hour).toISOString() });
    assert.equal((await repo.plan()).mode, 'resume');
});

test('chooses a stable reachable tag and rejects an uninitialized version history', async t => {
    const repo = fixture(t, { tagged: false });
    git('tag', 'v01.4.0');
    git('tag', 'v9.0.0-rc.1');
    git('tag', 'instant');
    repo.commit('feat: add settings');
    repo.sync();
    await assert.rejects(repo.plan(), /No stable/);
    git('tag', 'v1.4.0', repo.base);
    repo.sync();
    assert.equal((await repo.plan()).version, '1.5.0');
});

test('Git reverts cancel a feature and a fix even with other changed files', async t => {
    const repo = fixture(t);
    const feat = repo.commit('feat: add settings');
    const fix = repo.commit('fix: restore window');
    repo.revert(feat);
    const revert = repo.revert(fix);
    repo.commit('docs: update the manual');
    repo.sync();
    assert.equal((await repo.plan()).mode, undefined);
    repo.revert(revert);
    repo.sync();
    assert.equal((await repo.plan()).version, '1.4.1');
});

test('regular PR merges import branch commits and a merge revert cancels them', async t => {
    const repo = fixture(t);
    git('checkout', '-qb', 'feature');
    repo.commit('feat: add settings');
    git('checkout', '-q', 'main');
    const date = new Date(now - 25 * hour).toISOString();
    execFileSync('git', ['merge', '-q', '--no-ff', '-m', 'Merge pull request #42', 'feature'], {
        env: { ...process.env, GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date },
    });
    const merge = git('rev-parse', 'HEAD').trim();
    repo.sync();
    assert.equal((await repo.plan()).version, '1.5.0');
    repo.revert(merge, true);
    repo.commit('docs: update the manual');
    repo.sync();
    assert.equal((await repo.plan()).version, undefined);
});

test('a squash revert can name the original commit with a Reverts footer', async t => {
    const repo = fixture(t);
    const feat = repo.commit('feat: add settings');
    repo.commit('fix: revert settings rollout (#43)', { body: `Reverts: ${feat}` });
    repo.sync();
    assert.equal((await repo.plan()).version, undefined);
});

test('reverting one of two merged reverts restores the feature', async t => {
    const repo = fixture(t);
    const feature = repo.commit('feat: add settings');
    git('branch', 'other-revert');
    const mainRevert = repo.revert(feature);
    git('checkout', '-q', 'other-revert');
    repo.revert(feature);
    repo.commit('docs: explain this branch');
    git('checkout', '-q', 'main');
    const date = new Date(now - 25 * hour).toISOString();
    execFileSync('git', ['merge', '-q', '--no-ff', '-m', 'Merge independent revert', 'other-revert'], {
        env: { ...process.env, GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date },
    });
    repo.sync();
    assert.equal((await repo.plan()).version, undefined);
    repo.revert(mainRevert);
    repo.sync();
    assert.equal((await repo.plan()).version, '1.5.0');
});

test('an empty net tree cannot release even when the commit subject qualifies', async t => {
    const repo = fixture(t);
    const date = new Date(now - 25 * hour).toISOString();
    execFileSync('git', ['commit', '--allow-empty', '-qm', 'feat: empty commit'], { env: { ...process.env, GIT_COMMITTER_DATE: date } });
    repo.sync();
    assert.equal((await repo.plan()).version, undefined);
});

test('Git tag collision outside main and npm version collision fail closed', async t => {
    const repo = fixture(t);
    git('checkout', '-qb', 'other');
    repo.commit('fix: unrelated');
    git('tag', 'v1.4.1');
    git('checkout', '-q', 'main');
    repo.commit('fix: restore window');
    repo.sync();
    await assert.rejects(repo.plan(), /Git tag v1.4.1 already points/);
    git('tag', '-d', 'v1.4.1');
    git('push', '-q', 'origin', ':refs/tags/v1.4.1');
    repo.versions.set('1.4.1', 'external');
    await assert.rejects(repo.plan(), /npm already has a different package/);
});

test('moves Unreleased notes, preserves history, updates links and leaves an empty Unreleased', async t => {
    const repo = fixture(t);
    repo.commit('fix: restore window');
    repo.sync();
    const plan = await repo.plan();
    checkoutCandidate(plan);
    const result = readFileSync('CHANGELOG.md', 'utf8');
    assert.match(result, /## \[Unreleased\]\n\n## \[1.4.1\] - 2026-12-15\n\n### Fixed\n\n- Fix something\./);
    assert.ok(result.includes('[1.4.0]: historical link'));
    assert.ok(result.includes('/compare/v1.4.1...HEAD'));
    assert.ok(result.includes('/compare/v1.4.0...v1.4.1'));
    assert.equal(releaseNotes(result, plan.version), '### Fixed\n\n- Fix something.');
    assert.equal(JSON.parse(readFileSync('package.json')).version, '1.4.1');
});

test('generates release notes from qualifying commits when Unreleased is empty', async t => {
    const repo = fixture(t, { notes: changelog.replace('### Fixed\n\n- Fix something.\n\n', '') });
    repo.commit('fix: restore window');
    repo.sync();
    checkoutCandidate(await repo.plan());
    assert.match(readFileSync('CHANGELOG.md', 'utf8'), /### Changes\n\n- fix: restore window \([a-f0-9]{7}\)/);
});

async function validated(repo) {
    const plan = await repo.plan();
    checkoutCandidate(plan);
    const tree = git('write-tree').trim();
    git('restore', '--staged', '--worktree', 'package.json', 'CHANGELOG.md');
    const path = join(repo.tmp, 'archive.tgz');
    writeFileSync(path, 'mock validated archive');
    const integrity = archiveIntegrity(path);
    return { plan, tree, integrity, path };
}

test('a feature at the 24-hour boundary publishes one minor version with its tag and notes', async t => {
    const repo = fixture(t);
    repo.commit('feat(settings): add a new setting (#52)', { age: 24 * hour });
    repo.sync();
    const candidate = await validated(repo);
    assert.equal(candidate.plan.version, '1.5.0');
    const releaseCommit = await commitRelease(candidate.plan, candidate, repo.ports);
    const release = { ...candidate.plan, releaseCommit, integrity: candidate.integrity, expectedHead: releaseCommit };
    const registry = { ...repo.ports, publish: async path => repo.versions.set(release.version, archiveIntegrity(path)) };
    await publishRelease(release, candidate.path, registry);
    await publishRelease(release, candidate.path, registry);
    await finalizeRelease(release, registry);
    assert.equal(repo.versions.size, 1);
    assert.equal(remoteRef('refs/tags/v1.5.0'), releaseCommit);
    assert.match(repo.releases.get('1.5.0').body, /Fix something/);
    assert.equal((await repo.plan()).mode, 'dmg');
});

test('a new main commit during validation rejects a stale candidate', async t => {
    const repo = fixture(t);
    const first = repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    repo.commit('docs: late update');
    repo.sync();
    git('checkout', '-q', '--detach', first);
    await assert.rejects(commitRelease(candidate.plan, candidate, repo.ports), /main moved/);
    assert.equal(repo.versions.size, 0);
    assert.equal(remoteRef('refs/tags/v1.4.1'), undefined);
});

test('a competing release that wins between the head check and push cannot be overwritten', async t => {
    const repo = fixture(t);
    const source = repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const winner = repo.commit('chore(release): v1.4.1');
    git('push', '-q', 'origin', `${winner}:refs/heads/competing-release`);
    git('checkout', '-q', '--detach', source);
    function racingRef(ref) {
        const value = remoteRef(ref);
        if (ref === MAIN) git('--git-dir', join(repo.tmp, 'remote.git'), 'update-ref', MAIN, winner, source);
        return value;
    }
    await assert.rejects(commitRelease(candidate.plan, candidate, { ...repo.ports, readRef: racingRef }), /non-fast-forward/);
    assert.equal(remoteRef(MAIN), winner);
    assert.equal(repo.versions.size, 0);
});

test('a rewind between the head check and push cannot restore removed commits', async t => {
    const repo = fixture(t);
    const source = repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    function racingRef(ref) {
        const value = remoteRef(ref);
        if (ref === MAIN) git('--git-dir', join(repo.tmp, 'remote.git'), 'update-ref', MAIN, repo.base, source);
        return value;
    }
    await assert.rejects(commitRelease(candidate.plan, candidate, { ...repo.ports, readRef: racingRef }), /main moved/);
    assert.equal(remoteRef(MAIN), repo.base);
});

test('a rejected branch-protection push does not change remote release state', async t => {
    const repo = fixture(t);
    const source = repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    writeFileSync(join(repo.tmp, 'remote.git/hooks/pre-receive'), '#!/bin/sh\nexit 1\n', { mode: 0o755 });
    await assert.rejects(commitRelease(candidate.plan, candidate, repo.ports), /pre-receive hook declined/);
    assert.equal(remoteRef(MAIN), source);
    assert.equal(repo.versions.size, 0);
    assert.equal(remoteRef('refs/tags/v1.4.1'), undefined);
});

test('authentication failure, cancellation after npm, and GitHub failure recover the same version', async t => {
    const repo = fixture(t);
    repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const sha = await commitRelease(candidate.plan, candidate, repo.ports);
    const pending = { ...candidate.plan, integrity: candidate.integrity, releaseCommit: sha, expectedHead: sha };
    await assert.rejects(publishRelease(pending, candidate.path, { ...repo.ports, publish: async () => { throw new Error('OIDC rejected'); } }), /OIDC rejected/);
    assert.equal((await repo.plan()).mode, 'resume');
    assert.equal(remoteRef('refs/tags/v1.4.1'), undefined);
    let calls = 0;
    const publish = async path => { calls += 1; await repo.ports.publish(path); };
    await publishRelease(pending, candidate.path, { ...repo.ports, publish });
    await publishRelease(pending, candidate.path, { ...repo.ports, publish });
    assert.equal(calls, 1);
    assert.equal((await repo.plan()).mode, 'finalize');
    await assert.rejects(finalizeRelease(pending, { ...repo.ports, createRelease: async () => { throw new Error('GitHub unavailable'); } }), /GitHub unavailable/);
    assert.equal(remoteRef('refs/tags/v1.4.1'), sha);
    assert.equal((await repo.plan()).mode, 'finalize');
    repo.releases.set('1.4.1', { draft: true });
    await assert.rejects(repo.plan(), /draft GitHub release/);
    repo.releases.delete('1.4.1');
    await finalizeRelease(pending, repo.ports);
    await finalizeRelease(pending, repo.ports);
    assert.equal(repo.releases.get('1.4.1').body, '### Fixed\n\n- Fix something.');
    assert.deepEqual(await repo.plan(), {
        mode: 'dmg', version: '1.4.1', integrity: pending.integrity, releaseCommit: sha, parent: pending.source,
    });
    const publishedRelease = repo.releases.get('1.4.1');
    publishedRelease.assets = ['QuickQuit-1.4.1.dmg', 'QuickQuit.dmg'].map(name => ({ name }));
    assert.equal((await repo.plan()).mode, 'dmg');
    publishedRelease.assets.push({ name: 'QuickQuit-1.4.1.dmg.sha256' });
    assert.equal(calls, 1);
    assert.equal((await repo.plan()).version, undefined);
});

test('new main commits restart the wait for an unpublished candidate without changing its version', async t => {
    const repo = fixture(t);
    repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const releaseCommit = await commitRelease(candidate.plan, candidate, repo.ports);
    const source = repo.commit('feat: add a new setting');
    repo.sync({ pushedAt: new Date(now - hour).toISOString() });
    assert.match((await repo.plan()).reason, /quiet/);
    repo.arrivals.at(-1).timestamp = new Date(now - 24 * hour).toISOString();
    const pending = await repo.plan();
    assert.equal(pending.mode, 'resume');
    assert.equal(pending.source, source);
    assert.equal(pending.releaseCommit, releaseCommit);
    assert.equal(pending.version, '1.4.1');
    await publishRelease({ ...pending, expectedHead: source }, candidate.path, repo.ports);
    await finalizeRelease(pending, repo.ports);
    assert.equal((await repo.plan()).version, '1.5.0');
});

test('a reverted pending change stops recovery and a revert of the bump clears it', async t => {
    const repo = fixture(t);
    const fix = repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const release = await commitRelease(candidate.plan, candidate, repo.ports);
    repo.revert(fix);
    repo.sync();
    await assert.rejects(repo.plan(), /qualifying change was reverted/);
    repo.revert(release);
    repo.sync();
    assert.equal((await repo.plan()).mode, undefined);
});

test('altered artifacts and unrelated npm publications cannot advance the release', async t => {
    const repo = fixture(t);
    repo.commit('fix: restore window');
    repo.sync();
    const candidate = await validated(repo);
    const releaseCommit = await commitRelease(candidate.plan, candidate, repo.ports);
    const pending = { ...candidate.plan, integrity: candidate.integrity, releaseCommit, expectedHead: releaseCommit };
    writeFileSync(candidate.path, 'different bytes');
    await assert.rejects(publishRelease(pending, candidate.path, repo.ports), /Archive differs/);
    repo.versions.set('1.4.1', archiveIntegrity(candidate.path));
    await assert.rejects(repo.plan(), /different package/);
    await assert.rejects(finalizeRelease(pending, repo.ports), /different package/);
    assert.equal(remoteRef('refs/tags/v1.4.1'), undefined);
});

test('registry errors never count as a missing npm version', async () => {
    assert.equal(await registryVersion('1.4.1', async () => new Response(null, { status: 404 })), null);
    for (const code of [401, 403, 429, 503]) {
        await assert.rejects(registryVersion('1.4.1', async () => new Response(null, { status: code })), /returned HTTP/);
    }
    await assert.rejects(registryVersion('1.4.1', async () => new Response('{}')), /Unexpected registry metadata/);
});

for (const command of ['test', 'build']) {
    test(`failed ${command} cannot produce a validated archive`, t => {
        const repo = fixture(t);
        const tools = join(repo.tmp, 'bin');
        const script = join(root, '.github/scripts/validate-npm-release.sh');
        const output = join(repo.tmp, 'candidate.tgz');
        mkdirSync(tools);
        writeFileSync(join(tools, 'bun'), `#!/bin/sh\n[ "$*" != 'run ${command}' ]\n`, { mode: 0o755 });
        writeFileSync(join(tools, 'node'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
        const result = spawnSync('bash', [script, output, '--skip-desktop'], { env: { ...process.env, PATH: `${tools}:${process.env.PATH}` } });
        assert.equal(result.status, 1);
        assert.equal(existsSync(output), false);
    });
}

test('workflow serializes runs and gates writes and publishing on validation', () => {
    const workflow = readFileSync(join(root, '.github/workflows/npm-release.yml'), 'utf8');
    assert.match(workflow, /workflow_dispatch:\n    inputs:\n      emergency:[\s\S]*?type: boolean[\s\S]*?default: false/);
    assert.match(workflow, /expected_version:[\s\S]*?type: string/);
    assert.match(workflow, /inputs\.emergency/);
    assert.match(workflow, /inputs\.expected_version/);
    assert.match(workflow, /group: quickquit-npm-release\n  cancel-in-progress: false/);
    assert.match(workflow, /commit:\n    needs: \[plan, validate\]/);
    assert.match(workflow, /needs.validate.result == 'success'/);
    assert.equal(workflow.match(/id-token: write/g).length, 1);
    for (const job of ['plan', 'commit', 'publish', 'finalize', 'dmg']) {
        const block = workflow.split(new RegExp(`^  ${job}:\\n`, 'm'))[1].split(/^  \w+:\n/m)[0];
        assert.match(block, /vars.NPM_RELEASES_PAUSED != 'true'/);
    }
    assert.match(workflow, /uses: \.\/\.github\/workflows\/release-dmg\.yml/);
    assert.match(workflow, /needs.finalize.result == 'success' \|\| needs.plan.outputs.mode == 'dmg'/);
});

test('only schedule and manual events on the original main branch are authorized', () => {
    assert.equal(allowed({ repository: REPOSITORY, ref: MAIN, event: 'schedule' }), true);
    assert.equal(allowed({ repository: REPOSITORY, ref: MAIN, event: 'workflow_dispatch' }), true);
    assert.equal(allowed({ repository: 'another/QuickQuit', ref: MAIN, event: 'schedule' }), false);
    assert.equal(allowed({ repository: REPOSITORY, ref: 'refs/heads/develop', event: 'workflow_dispatch' }), false);
    assert.equal(allowed({ repository: REPOSITORY, ref: MAIN, event: 'pull_request' }), false);
});
