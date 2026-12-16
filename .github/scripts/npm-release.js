const { execFileSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const { appendFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { dirname, join, resolve } = require('node:path');
const {
    REPOSITORY, PACKAGE, MAIN, integrityPattern, git, isAncestor, commits, allowed,
    quietPeriod, tagAt, bumpFor, bumpVersion, effectiveCommits, qualifying, managed, releaseNotes, updateChangelog,
} = require('./release-plan');

const REGISTRY = 'https://registry.npmjs.org';
const FILES = ['package.json', 'CHANGELOG.md'];

function dmgComplete(release, version) {
    const assets = new Set(release.assets?.filter(asset => asset.state !== 'starter').map(asset => asset.name));
    return [`QuickQuit-${version}.dmg`, `QuickQuit-${version}.dmg.sha256`, 'QuickQuit.dmg']
        .every(name => assets.has(name));
}

async function get(url, fetcher, headers = {}) {
    const response = await fetcher(url, {
        headers: { 'Cache-Control': 'no-cache', ...headers }, redirect: 'error', signal: AbortSignal.timeout(30_000),
    });
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`${new URL(url).hostname} returned HTTP ${response.status}.`);
    return response.json();
}

async function registryVersion(version, fetcher = fetch) {
    const data = await get(`${REGISTRY}/${PACKAGE}/${version}`, fetcher);
    if (data === null) return null;
    if (data.name !== PACKAGE || data.version !== version || !integrityPattern.test(data.dist?.integrity)) {
        throw new Error(`Unexpected registry metadata for ${PACKAGE}@${version}.`);
    }
    return data.dist.integrity;
}

async function github(path) {
    const headers = { Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28' };
    if (process.env.GH_TOKEN) headers.Authorization = `Bearer ${process.env.GH_TOKEN}`;
    return get(`https://api.github.com/repos/${REPOSITORY}/${path}`, fetch, headers);
}

function remoteRef(ref) {
    const refs = new Map(git('ls-remote', 'origin', ref, `${ref}^{}`).trim().split('\n')
        .filter(Boolean).map(line => line.split('\t').reverse()));
    return refs.get(`${ref}^{}`) || refs.get(ref);
}

function requireHead(source, readRef) {
    if (readRef(MAIN) !== source) throw new Error('Remote main moved. Start a fresh run from main.');
}

function checkTag(version, expected, readRef) {
    const tag = `v${version}`;
    const actual = readRef(`refs/tags/${tag}`);
    if (actual && actual !== expected) throw new Error(`Git tag ${tag} already points to ${actual}.`);
    return actual;
}

function published(version, actual, expected) {
    if (actual === null) return false;
    if (actual !== expected || !expected) throw new Error(`npm already has a different package for ${PACKAGE}@${version}.`);
    return true;
}

async function planRelease(options) {
    const { emergency = '', expectedVersion = '', event } = options;
    if (emergency === '' || emergency === 'false') {
        if (expectedVersion !== '') throw new Error('Expected version requires emergency mode.');
        return calculatePlan(options, false);
    }
    if (emergency !== 'true' || event !== 'workflow_dispatch' || !allowed(options)) {
        throw new Error('Emergency release requires manual dispatch on the original main branch.');
    }
    if (expectedVersion !== '1.5.1') throw new Error('Emergency release requires expected version 1.5.1.');
    const plan = await calculatePlan(options, true);
    // Pin every publishing and recovery path without overriding the computed bump.
    if (plan.version !== expectedVersion) {
        throw new Error(plan.reason || 'Computed release does not match the expected version.');
    }
    return plan;
}

async function calculatePlan({ source, now, readRef, registry, release, activity }, skipWait) {
    if (readRef(MAIN) !== source) return { reason: 'This run is for an older main commit.' };
    const firstParent = commits('--first-parent', source);
    const lastChange = firstParent.find(commit => !managed(commit));
    if (!lastChange) return { reason: 'No non-release commit on main.' };
    const arrivals = (await activity()).filter(entry => entry.before !== entry.after && entry.after === lastChange.sha);
    if (!arrivals.length) return { reason: 'Waiting for GitHub to report the latest non-release commit on main.' };
    if (!skipWait && !quietPeriod(lastChange.time, arrivals.map(entry => Date.parse(entry.timestamp ?? entry.pushed_at)), now)) {
        return { reason: 'Main has not been quiet for 24 hours.' };
    }

    const tag = tagAt(source);
    if (!tag) throw new Error('No stable vMAJOR.MINOR.PATCH tag is reachable from main.');
    const baseline = git('rev-parse', `${tag}^{commit}`).trim();
    const active = effectiveCommits(baseline, source);
    const activeShas = new Set(active.map(commit => commit.sha));
    const pending = firstParent.filter(commit => activeShas.has(commit.sha))
        .map(managed).find(Boolean);
    const tagged = managed(commits('-1', baseline)[0]);
    const taggedRelease = tagged && await release(tagged.version);
    if (tagged && taggedRelease?.draft) throw new Error(`A draft GitHub release already exists for ${tag}.`);
    if (pending && tagged && !taggedRelease) {
        throw new Error(`Finish the GitHub release for ${tag} before starting another release.`);
    }
    const recovery = pending || (tagged && !taggedRelease ? tagged : null);
    if (recovery) {
        const { version, integrity, releaseCommit, parent } = recovery;
        const alreadyTagged = checkTag(version, releaseCommit, readRef);
        const alreadyPublished = published(version, await registry(version), integrity);
        if (alreadyTagged && !alreadyPublished) throw new Error(`Tag v${version} exists but the validated package is missing from npm.`);
        if (!alreadyPublished) {
            const original = qualifying(effectiveCommits(baseline, parent));
            if (original.some(entry => !activeShas.has(entry.sha))) {
                throw new Error(`A qualifying change was reverted after v${version} was prepared. Resolve the pending release before retrying.`);
            }
        }
        return { mode: alreadyPublished ? 'finalize' : 'resume', source, ...recovery };
    }
    const changes = qualifying(active);
    if (!changes.length || git('rev-parse', `${baseline}^{tree}`).trim() === git('rev-parse', `${source}^{tree}`).trim()) {
        if (taggedRelease && !dmgComplete(taggedRelease, tagged.version)) {
            if (!checkTag(tagged.version, tagged.releaseCommit, readRef)) throw new Error(`Tag v${tagged.version} is missing.`);
            return { mode: 'dmg', ...tagged };
        }
        return { reason: 'No unreverted feature, fix, or breaking change.' };
    }
    const manifest = JSON.parse(git('show', `${source}:package.json`));
    if (manifest.name !== PACKAGE || `v${manifest.version}` !== tag) {
        throw new Error(`The package manifest on main disagrees with ${tag}. Resolve the version before releasing.`);
    }
    const version = bumpVersion(tag, Math.max(...changes.map(bumpFor)));
    checkTag(version, undefined, readRef);
    published(version, await registry(version));
    return { mode: 'new', source, tag, version, date: new Date(now).toISOString().slice(0, 10) };
}

function checkoutCandidate(plan) {
    if (plan.mode === 'resume') {
        git('checkout', '--detach', plan.releaseCommit);
        return;
    }
    if (plan.mode !== 'new' || git('rev-parse', 'HEAD').trim() !== plan.source) {
        throw new Error('Candidate must be generated from the planned main commit.');
    }
    const changes = qualifying(effectiveCommits(plan.tag, plan.source));
    const manifest = readFileSync('package.json', 'utf8');
    const version = JSON.parse(manifest).version;
    const changelog = updateChangelog(readFileSync('CHANGELOG.md', 'utf8'), plan.tag, plan.version, plan.date, changes);
    writeFileSync('package.json', manifest.replace(`"version": "${version}"`, `"version": "${plan.version}"`));
    if (JSON.parse(readFileSync('package.json', 'utf8')).version !== plan.version) throw new Error('Failed to set package version.');
    writeFileSync('CHANGELOG.md', changelog);
    git('add', '--', ...FILES);
}

function archiveIntegrity(path) {
    return `sha512-${createHash('sha512').update(readFileSync(path)).digest('base64')}`;
}

function pushVersionCommit(source) {
    const path = mkdtempSync(join(tmpdir(), 'quickquit-release-push-'));
    try {
        // Git supplies the advertised old ref to pre-push and checks it again on the server.
        // This also rejects a rewind between the explicit head check and the push.
        writeFileSync(join(path, 'pre-push'), `#!/bin/sh
while read -r local_ref local_sha remote_ref remote_sha; do
    if [ "$remote_ref" != '${MAIN}' ] || [ "$remote_sha" != '${source}' ]; then
        echo 'Remote main moved. Start a fresh run from main.' >&2
        exit 1
    fi
done
`, { mode: 0o700 });
        git('-c', `core.hooksPath=${path}`, 'push', 'origin', `HEAD:${MAIN}`);
    } finally {
        rmSync(path, { recursive: true, force: true });
    }
}

async function commitRelease(plan, { tree, integrity }, { readRef, registry }) {
    if (!integrityPattern.test(integrity)) throw new Error('Missing validated package integrity.');
    checkoutCandidate(plan);
    if (git('write-tree').trim() !== tree) throw new Error('Candidate tree differs from the validated tree.');
    checkTag(plan.version, undefined, readRef);
    published(plan.version, await registry(plan.version));
    requireHead(plan.source, readRef);
    git('-c', 'user.name=github-actions[bot]', '-c', 'user.email=41898282+github-actions[bot]@users.noreply.github.com',
        'commit', '-m', `chore(release): v${plan.version}`, '-m', `Release-Package-Integrity: ${integrity}`);
    const sha = git('rev-parse', 'HEAD').trim();
    pushVersionCommit(plan.source);
    return sha;
}

async function publishRelease(plan, path, { readRef, registry, publish }) {
    if (!integrityPattern.test(plan.integrity) || archiveIntegrity(path) !== plan.integrity) {
        throw new Error('Archive differs from the package recorded in the release commit.');
    }
    const tag = checkTag(plan.version, plan.releaseCommit, readRef);
    if (published(plan.version, await registry(plan.version), plan.integrity)) return;
    if (tag) throw new Error(`Tag v${plan.version} already exists but the package is missing from npm.`);
    requireHead(plan.expectedHead, readRef);
    await publish(path);
}

async function finalizeRelease(plan, { readRef, registry, release, createRelease }) {
    if (!published(plan.version, await registry(plan.version), plan.integrity)) {
        throw new Error('Validated package is not visible on npm yet. A new run can resume.');
    }
    git('fetch', '--no-tags', 'origin', MAIN);
    if (!isAncestor(plan.releaseCommit, 'FETCH_HEAD')) throw new Error('The release commit is no longer on main.');
    const tag = `v${plan.version}`;
    if (!checkTag(plan.version, plan.releaseCommit, readRef)) git('push', 'origin', `${plan.releaseCommit}:refs/tags/${tag}`);
    const existing = await release(plan.version);
    if (existing?.draft) throw new Error(`A draft GitHub release already exists for ${tag}.`);
    if (!existing) {
        const changelog = git('show', `${plan.releaseCommit}:CHANGELOG.md`);
        await createRelease(tag, releaseNotes(changelog, plan.version));
    }
}

function output(key, value) {
    appendFileSync(process.env.GITHUB_OUTPUT, `${key}=${value}\n`);
}

async function main() {
    const env = process.env;
    if (!allowed({ repository: env.GITHUB_REPOSITORY, ref: env.GITHUB_REF, event: env.GITHUB_EVENT_NAME })) {
        throw new Error('Release commands only run on the original main branch through schedule or workflow_dispatch.');
    }
    const [command, artifact] = process.argv.slice(2);
    const services = {
        readRef: remoteRef,
        registry: registryVersion,
        release: version => github(`releases/tags/v${version}`),
        activity: async () => {
            const data = await github('activity?ref=refs%2Fheads%2Fmain&per_page=100');
            if (!Array.isArray(data) || data.some(entry => !Number.isFinite(Date.parse(entry.timestamp ?? entry.pushed_at)))) {
                throw new Error('Unexpected GitHub main activity response.');
            }
            return data;
        },
        publish: path => execFileSync('npm', ['publish', resolve(path), '--registry', REGISTRY, '--ignore-scripts'], {
            stdio: 'inherit', cwd: dirname(resolve(path)),
        }),
        createRelease: (tag, notes) => execFileSync('gh', ['release', 'create', tag, '--repo', REPOSITORY,
            '--verify-tag', '--title', tag, '--notes-file', '-'], { input: notes, stdio: ['pipe', 'inherit', 'inherit'] }),
    };
    if (command === 'plan') {
        const plan = await planRelease({
            source: git('rev-parse', 'HEAD').trim(), now: Date.now(), ...services,
            repository: env.GITHUB_REPOSITORY, ref: env.GITHUB_REF, event: env.GITHUB_EVENT_NAME,
            emergency: env.EMERGENCY, expectedVersion: env.EXPECTED_VERSION,
        });
        if (plan.reason) return process.stdout.write(`${plan.reason}\n`);
        output('mode', plan.mode);
        output('plan', JSON.stringify(plan));
        if (plan.mode === 'dmg') {
            output('commit', plan.releaseCommit);
            output('version', plan.version);
        }
        return;
    }
    const plan = JSON.parse(env.RELEASE_PLAN);
    switch (command) {
    case 'candidate':
        checkoutCandidate(plan);
        break;
    case 'record-validation': {
        git('diff', '--exit-code', '--');
        const integrity = archiveIntegrity(artifact);
        if (plan.integrity && plan.integrity !== integrity) throw new Error('The rebuilt archive differs from the recorded package.');
        output('integrity', integrity);
        output('tree', git('write-tree').trim());
        break;
    }
    case 'commit':
        output('commit', await commitRelease(plan, { tree: env.VALIDATED_TREE, integrity: env.VALIDATED_INTEGRITY }, services));
        break;
    case 'publish':
    case 'finalize': {
        const releaseCommit = plan.releaseCommit || env.RELEASE_COMMIT;
        const integrity = plan.integrity || env.VALIDATED_INTEGRITY;
        const releasePlan = { ...plan, releaseCommit, integrity, expectedHead: plan.mode === 'new' ? releaseCommit : plan.source };
        if (command === 'publish') await publishRelease(releasePlan, artifact, services);
        else {
            await finalizeRelease(releasePlan, services);
            output('commit', releaseCommit);
            output('version', plan.version);
        }
        break;
    }
    default:
        throw new Error(`Unknown release command: ${command}`);
    }
}

if (require.main === module) main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});

module.exports = { registryVersion, remoteRef, planRelease, checkoutCandidate, archiveIntegrity, commitRelease, publishRelease, finalizeRelease };
