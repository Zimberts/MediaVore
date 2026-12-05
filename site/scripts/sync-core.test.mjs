import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';

// sync-core.js is a classic browser script; importing it in Node (ESM) just executes
// it and leaves globalThis.TrackingSyncCore set by its IIFE.
await import(new URL('../public/tracking/sync-core.js', import.meta.url));
const { mergeGitHubData } = globalThis.TrackingSyncCore;

const { renderSnapshot } = await import('./fetch-snapshot.mjs');

function makeIssue(number, title, body, overrides = {}) {
  return {
    number,
    title,
    body,
    state: 'open',
    labels: [],
    milestone: null,
    html_url: `https://github.com/Zimberts/MediaVore/issues/${number}`,
    created_at: '2026-01-01T00:00:00Z',
    updated_at: '2026-01-02T00:00:00Z',
    closed_at: null,
    ...overrides,
  };
}

function makePull(number, title, overrides = {}) {
  return {
    number,
    title,
    body: '',
    state: 'open',
    draft: false,
    merged_at: null,
    head: { ref: 'some-branch', sha: 'sha-' + number },
    html_url: `https://github.com/Zimberts/MediaVore/pull/${number}`,
    created_at: '2026-01-01T00:00:00Z',
    updated_at: '2026-01-02T00:00:00Z',
    labels: [],
    ...overrides,
  };
}

describe('TrackingSyncCore.mergeGitHubData', () => {
  it('should pair a PR to its issue via the branch and mark merged PRs as MERGED', () => {
    const cases = [];
    const issue = makeIssue(123, 'Do the thing', 'Body');
    const pr = makePull(900, 'feat: do the thing', {
      head: { ref: 'feat/123-some-slug', sha: 'abc123' },
      merged_at: '2026-03-01T10:00:00Z',
    });

    const result = mergeGitHubData(cases, [issue], [pr]);

    assert.deepEqual(result, { newIssuesCount: 1, updatedCount: 0 });
    const c = cases.find(x => x.effectiveNumber === 123);
    assert.ok(c, 'issue case exists');
    assert.equal(c.hasPr, true);
    assert.equal(c.prs.length, 1);
    assert.equal(c.primaryPr.number, 900);
    assert.equal(c.primaryPr.branch, 'feat/123-some-slug');
    assert.equal(c.primaryPr.state, 'MERGED');
  });

  it('should pair a PR through (#n) in the title, and another through "Closes #n" in the body', () => {
    const cases = [];
    const issue45 = makeIssue(45, 'Title-linked issue', '');
    const issue46 = makeIssue(46, 'Body-linked issue', '');
    const prByTitle = makePull(901, 'feat: add the feature (#45)', {
      head: { ref: 'refactor-widget', sha: 'aaa' },
    });
    const prByBody = makePull(902, 'feat: fix the bug', {
      head: { ref: 'release-branch', sha: 'bbb' },
      body: 'Closes #46',
    });

    mergeGitHubData(cases, [issue45, issue46], [prByTitle, prByBody]);

    const c45 = cases.find(x => x.effectiveNumber === 45);
    assert.ok(c45.hasPr);
    assert.equal(c45.primaryPr.number, 901);
    const c46 = cases.find(x => x.effectiveNumber === 46);
    assert.ok(c46.hasPr);
    assert.equal(c46.primaryPr.number, 902);
  });

  it('should create a standalone_pr case (with the "PR Directe" label) for an unlinked PR', () => {
    const cases = [];
    const pr = makePull(777, 'chore: housekeeping', {
      head: { ref: 'renovate/updates', sha: 'ccc' },
    });

    mergeGitHubData(cases, [], [pr]);

    assert.equal(cases.length, 1);
    const c = cases[0];
    assert.equal(c.type, 'standalone_pr');
    assert.equal(c.prNumber, 777);
    assert.equal(c.issueNumber, null);
    assert.ok(c.labels.includes('PR Directe'), 'has PR Directe label');
    assert.equal(c.primaryPr.number, 777);
  });

  it('should extract dependencies from "Dépend de :" bodies and ignore "aucune"', () => {
    const cases = [];
    const withDeps = makeIssue(50, 'Depends on others', 'Dépend de : #10, #11');
    const withoutDeps = makeIssue(51, 'No dependencies', 'Dépend de : aucune');

    mergeGitHubData(cases, [withDeps, withoutDeps], []);

    assert.deepEqual(cases.find(x => x.issueNumber === 50).deps, [10, 11]);
    assert.deepEqual(cases.find(x => x.issueNumber === 51).deps, []);
  });

  it('should update an existing case in place and count it as updated', () => {
    const cases = [
      { id: 'issue-123', type: 'issue', issueNumber: 123, effectiveNumber: 123, state: 'OPEN', title: 'Old title', labels: [], milestone: null, updatedAt: null, closedAt: null, prs: [], hasPr: false, primaryPr: null },
    ];
    const fresh = makeIssue(123, 'New title', '', { state: 'closed', labels: [{ name: 'bug' }] });

    const result = mergeGitHubData(cases, [fresh], []);

    assert.equal(result.newIssuesCount, 0);
    assert.equal(result.updatedCount, 1);
    assert.equal(cases[0].title, 'New title');
    assert.equal(cases[0].state, 'CLOSED');
    assert.deepEqual(cases[0].labels, ['bug']);
  });
});

describe('fetch-snapshot.mjs renderSnapshot', () => {
  it('should emit a snapshot evaluable in a VM that defines both constants', () => {
    const cases = [{ id: 'issue-1', type: 'issue', effectiveNumber: 1, title: 'x' }];
    const standalonePrs = [{ number: 42, title: 'y' }];
    const out = renderSnapshot(cases, standalonePrs, '2026-12-05T00:00:00.000Z');

    assert.match(out, /^\/\/ Snapshot generated on 2026-12-05T00:00:00.000Z/);
    const [gotCases, gotPrs] = vm.runInNewContext(
      `${out}; [SNAPSHOT_CASES, SNAPSHOT_STANDALONE_PRS]`,
      {},
    );
    // JSON comparison: the VM arrays come from a different realm, so prototypes differ.
    assert.equal(JSON.stringify(gotCases), JSON.stringify(cases));
    assert.equal(JSON.stringify(gotPrs), JSON.stringify(standalonePrs));
  });

  it('should define both constants as empty arrays when given no data', () => {
    const out = renderSnapshot([], [], '2026-12-05T00:00:00.000Z');
    const [gotCases, gotPrs] = vm.runInNewContext(
      `${out}; [SNAPSHOT_CASES, SNAPSHOT_STANDALONE_PRS]`,
      {},
    );
    assert.equal(JSON.stringify(gotCases), '[]');
    assert.equal(JSON.stringify(gotPrs), '[]');
  });
});
