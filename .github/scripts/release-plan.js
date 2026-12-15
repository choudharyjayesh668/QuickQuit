const { execFileSync, spawnSync } = require('node:child_process');

const REPOSITORY = 'choudharyjayesh668/QuickQuit';
const PACKAGE = 'quickquit';
const MAIN = 'refs/heads/main';
const DAY_MS = 24 * 60 * 60 * 1000;
const VERSION = '(?:0|[1-9]\\d*)\\.(?:0|[1-9]\\d*)\\.(?:0|[1-9]\\d*)';
const releaseSubject = new RegExp(`^chore\\(release\\): v(${VERSION})$`);
const integrityPattern = /^sha512-[A-Za-z0-9+/]{86}==$/;

function git(...args) {
    const env = { ...process.env };
    delete env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
    delete env.ACTIONS_ID_TOKEN_REQUEST_URL;
    return execFileSync('git', args, { env, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
}

function isAncestor(older, newer) {
    const result = spawnSync('git', ['merge-base', '--is-ancestor', older, newer]);
    if (result.status === 0 || result.status === 1) return result.status === 0;
    throw new Error(`Could not check Git ancestry for ${older} and ${newer}.`);
}

function commits(...args) {
    const fields = git('log', '-z', '--format=%H%x00%P%x00%ct%x00%s%x00%b', ...args).split('\0');
    fields.pop();
    const entries = [];
    for (let index = 0; index < fields.length; index += 5) {
        const [sha, parents, time, subject, body] = fields.slice(index, index + 5);
        entries.push({ sha, parents: parents.split(' ').filter(Boolean), time: Number(time) * 1000, subject, body });
    }
    return entries;
}

function allowed({ repository, ref, event }) {
    return repository === REPOSITORY && ref === MAIN && ['schedule', 'workflow_dispatch'].includes(event);
}

function quietPeriod(lastCommit, activities, now) {
    const lastChange = Math.max(lastCommit, ...activities);
    return now - lastChange >= DAY_MS;
}

function tagAt(head) {
    return git('tag', '--merged', head, '--sort=-version:refname').trim().split('\n')
        .find(tag => new RegExp(`^v${VERSION}$`).test(tag));
}

function bumpFor({ subject, body }) {
    if (releaseSubject.test(subject)) return 0;
    const header = /^([a-z]+)(?:\([^()]+\))?(!)?: \S/.exec(subject);
    if (!header) return 0;
    if (header[2] || /^BREAKING[ -]CHANGE: \S/m.test(body)) return 3;
    if (header[1] === 'feat') return 2;
    return header[1] === 'fix' ? 1 : 0;
}

function bumpVersion(tag, bump) {
    const [major, minor, patch] = tag.slice(1).split('.').map(BigInt);
    if (bump === 3) return `${major + 1n}.0.0`;
    if (bump === 2) return `${major}.${minor + 1n}.0`;
    return `${major}.${minor}.${patch + 1n}`;
}

// Walk newest first so reverting a revert restores the original commit.
function effectiveCommits(base, head) {
    const history = commits('--topo-order', `${base}..${head}`);
    const bySha = new Map(history.map(commit => [commit.sha, commit]));
    const decisions = new Map();
    function targetsOf(commit) {
        const references = [...commit.body.matchAll(/^(?:This reverts commit |Reverts: )([a-f0-9]{7,40})(?=[.,\s]|$)/gim)];
        const targets = new Set();
        for (const [, prefix] of references) {
            const matches = history.filter(entry => entry.sha.startsWith(prefix.toLowerCase()));
            if (matches.length !== 1 || !commit.parents.some(parent => isAncestor(matches[0].sha, parent))) continue;
            const target = matches[0];
            targets.add(target.sha);
            if (target.parents.length > 1) {
                // Git's default merge revert uses the first parent as its mainline.
                const mainline = /^changes made to ([a-f0-9]{7,40})\.?$/m.exec(commit.body)?.[1];
                const parent = mainline && target.parents.find(sha => sha.startsWith(mainline));
                if (mainline && !parent) throw new Error(`Invalid merge-revert mainline in ${commit.sha}.`);
                for (const sha of git('rev-list', target.sha, `^${parent || target.parents[0]}`, `^${base}`).trim().split('\n')) {
                    targets.add(sha);
                }
            }
        }
        return targets;
    }
    function applyRevert(targets, active) {
        for (const sha of targets) {
            if (decisions.has(sha)) continue;
            decisions.set(sha, !active);
            // A newer restoration wins over independent older reverts of the same change.
            applyRevert(targetsOf(bySha.get(sha)), !active);
        }
    }
    return history.filter(commit => {
        if (decisions.get(commit.sha) === false) return false;
        const targets = targetsOf(commit);
        if (!targets.size) return true;
        applyRevert(targets, true);
        return false;
    });
}

function qualifying(entries) {
    return entries.filter(commit => bumpFor(commit) > 0);
}

function managed(commit) {
    const version = releaseSubject.exec(commit?.subject)?.[1];
    const integrity = /^Release-Package-Integrity: (\S+)$/m.exec(commit?.body)?.[1];
    if (!version || !integrity) return null;
    if (!integrityPattern.test(integrity) || commit.parents.length !== 1) {
        throw new Error(`Invalid release metadata in ${commit.sha}.`);
    }
    return { version, integrity, releaseCommit: commit.sha, parent: commit.parents[0] };
}

function releaseNotes(changelog, version) {
    const start = new RegExp(`^## \\[${version.replaceAll('.', '\\.')}\\] - \\d{4}-\\d{2}-\\d{2}$`, 'm');
    const heading = start.exec(changelog);
    if (!heading) throw new Error(`Missing changelog section for v${version}.`);
    return changelog.slice(heading.index + heading[0].length).split(/\n(?:## |\[Unreleased\]:)/, 1)[0].trim();
}

function updateChangelog(changelog, tag, version, date, changes) {
    const section = /^## \[Unreleased\]\n([\s\S]*?)(?=^## \[)/m;
    const reference = /^\[Unreleased\]: .*$/m;
    if (!section.test(changelog) || !reference.test(changelog) || changelog.includes(`## [${version}]`)) {
        throw new Error('CHANGELOG.md is missing its Unreleased section or link, or already contains this version.');
    }
    const [, entries] = section.exec(changelog);
    const fallback = changes.map(({ subject, sha }) => `- ${subject} (${sha.slice(0, 7)})`).join('\n');
    const notes = entries.trim() || `### Changes\n\n${fallback}`;
    const compare = `https://github.com/${REPOSITORY}/compare`;
    return changelog
        .replace(section, () => `## [Unreleased]\n\n## [${version}] - ${date}\n\n${notes}\n\n`)
        .replace(reference, `[Unreleased]: ${compare}/v${version}...HEAD\n[${version}]: ${compare}/${tag}...v${version}`);
}

module.exports = {
    REPOSITORY, PACKAGE, MAIN, releaseSubject, integrityPattern, git, isAncestor, commits, allowed,
    quietPeriod, tagAt, bumpFor, bumpVersion, effectiveCommits, qualifying, managed, releaseNotes, updateChangelog,
};
