import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';

// sync-core.js is a classic browser script; importing it in Node (ESM) just executes
// it and leaves globalThis.TrackingSyncCore set by its IIFE.
await import(new URL('../public/tracking/sync-core.js', import.meta.url));
const {
  compareSemver,
  versionLabels,
  currentVersion,
  activeTagChips,
  staleOpenCaseNumbers,
  staleOpenPrNumbers,
  latestChecks,
  computeCiStatus,
  aggregateReviews,
  mergeGitHubData,
} = globalThis.TrackingSyncCore;

const { renderSnapshot, readReleasedVersion, enrichOpenPrCi } = await import('./fetch-snapshot.mjs');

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

describe('TrackingSyncCore.compareSemver', () => {
  it('should compare numeric components', () => {
    assert.ok(compareSemver('1.4.5', '1.5.0') < 0);
    assert.ok(compareSemver('1.5.0', '1.4.5') > 0);
    assert.ok(compareSemver('1.10.0', '1.9.0') > 0);
    assert.equal(compareSemver('1.5.0', '1.5.0'), 0);
  });

  it('should tolerate a leading v and missing components', () => {
    assert.equal(compareSemver('v1.5.0', '1.5.0'), 0);
    assert.ok(compareSemver('v1.11', '1.9.10') > 0);
    assert.equal(compareSemver('1.5', '1.5.0'), 0);
    assert.ok(compareSemver('v1.5.0', '2.0.0') < 0);
  });
});

describe('TrackingSyncCore.versionLabels', () => {
  it('should return the distinct version labels sorted newest first', () => {
    const cases = [
      { labels: ['v1.4.0', 'bug'] },
      { labels: ['v1.6.0', 'v1.5.0'] },
      { labels: ['v1.5.0', 'release'] },
      { labels: ['PR Directe'] },
      { labels: [] },
    ];
    assert.deepEqual(versionLabels(cases), ['v1.6.0', 'v1.5.0', 'v1.4.0']);
  });

  it('should return an empty array when there are no version labels', () => {
    assert.deepEqual(versionLabels([]), []);
    assert.deepEqual(versionLabels([{ labels: ['bug', 'release'] }]), []);
    assert.deepEqual(versionLabels([{ labels: ['v2', '1.5', 'v1.5.0-beta'] }]), []);
  });
});

describe('TrackingSyncCore.currentVersion', () => {
  function openCase(num, labels) {
    return { issueNumber: num, effectiveNumber: num, state: 'OPEN', labels };
  }
  function closedCase(num, labels) {
    return { issueNumber: num, effectiveNumber: num, state: 'CLOSED', labels };
  }

  it('should pick the lowest version strictly above the released one with open cases', () => {
    const cases = [
      openCase(1, ['v1.5.0']),
      openCase(2, ['v1.6.0']),
      closedCase(3, ['v1.4.0']),
    ];
    assert.equal(currentVersion(cases, '1.4.5'), 'v1.5.0');
  });

  it('should skip a version whose cases are all closed', () => {
    const cases = [
      closedCase(1, ['v1.5.0']),
      openCase(2, ['v1.6.0']),
    ];
    assert.equal(currentVersion(cases, '1.4.5'), 'v1.6.0');
  });

  it('should fall back to the highest label when nothing is above the released version', () => {
    const cases = [openCase(1, ['v1.4.0']), openCase(2, ['v1.3.0'])];
    assert.equal(currentVersion(cases, '1.4.5'), 'v1.4.0');
  });

  it('should return the highest label when the released version is unknown', () => {
    const cases = [openCase(1, ['v1.5.0']), openCase(2, ['v1.6.0'])];
    assert.equal(currentVersion(cases, null), 'v1.6.0');
  });

  it('should return null when there are no version labels', () => {
    assert.equal(currentVersion([], '1.4.5'), null);
    assert.equal(currentVersion([openCase(1, ['bug'])], '1.4.5'), null);
  });
});

describe('TrackingSyncCore.staleOpenCaseNumbers', () => {
  const cases = [
    { id: 'issue-5', type: 'issue', issueNumber: 5, effectiveNumber: 5, state: 'OPEN', labels: [] },
    { id: 'issue-6', type: 'issue', issueNumber: 6, effectiveNumber: 6, state: 'OPEN', labels: [] },
    { id: 'issue-7', type: 'issue', issueNumber: 7, effectiveNumber: 7, state: 'CLOSED', labels: [] },
    { id: 'pr-8', type: 'standalone_pr', prNumber: 8, effectiveNumber: 8, state: 'OPEN', labels: ['PR Directe'] },
  ];

  it('should return the open cases missing from the freshly fetched open lists', () => {
    assert.deepEqual(staleOpenCaseNumbers(cases, [5, 6, 8]), []);
    assert.deepEqual(staleOpenCaseNumbers(cases, [5, 8]), [6]);
    assert.deepEqual(staleOpenCaseNumbers(cases, [5, 6, 7, 8]), []);
    assert.deepEqual(staleOpenCaseNumbers(cases, []), [5, 6, 8]);
  });

  it('should ignore closed cases and accept numeric or string present numbers', () => {
    const stale = staleOpenCaseNumbers(cases, ['6', 8]);
    assert.deepEqual(stale, [5]);
  });
});

describe('TrackingSyncCore.staleOpenPrNumbers', () => {
  const cases = [
    {
      id: 'issue-1',
      type: 'issue',
      prs: [
        { number: 10, state: 'OPEN' },   // missing from the fresh open pulls -> stale
        { number: 11, state: 'OPEN' },   // present in the open pulls -> ok
        { number: 12, state: 'MERGED' }, // no longer open -> ok
      ],
    },
    { id: 'issue-2', type: 'issue', prs: [{ number: 13, state: 'CLOSED' }] },
    {
      // Standalone PR cases keep their stale state at the case level
      // (staleOpenCaseNumbers handles them): their PR must not be listed here.
      id: 'pr-14',
      type: 'standalone_pr',
      prNumber: 14,
      effectiveNumber: 14,
      prs: [{ number: 14, state: 'OPEN' }],
    },
    { id: 'issue-3', type: 'issue', prs: [] },
  ];

  it('should return the linked OPEN PRs missing from the fresh open pulls list', () => {
    assert.deepEqual(staleOpenPrNumbers(cases, [11]), [10]);
    assert.deepEqual(staleOpenPrNumbers(cases, [10, 11]), []);
    assert.deepEqual(staleOpenPrNumbers(cases, []), [10, 11]);
    // Standalone PR cases are excluded whatever the open pulls list contains.
    assert.deepEqual(staleOpenPrNumbers(cases, [11, 14]), [10]);
  });

  it('should ignore missing PR numbers and accept string present numbers', () => {
    const single = [{ id: 'issue-1', type: 'issue', prs: [{ number: 20, state: 'OPEN' }] }];
    assert.deepEqual(staleOpenPrNumbers(single, ['20']), []);
    assert.deepEqual(staleOpenPrNumbers(single, ['99']), [20]);
    assert.deepEqual(staleOpenPrNumbers(single, []), [20]);
    assert.deepEqual(staleOpenPrNumbers([{ id: 'issue-2', type: 'issue', prs: [] }], []), []);
  });
});

describe('TrackingSyncCore.latestChecks', () => {
  it('should deduplicate runs by name keeping the most recently started one and normalize status', () => {
    const runs = [
      { name: 'ci', status: 'completed', conclusion: 'failure', started_at: '2026-01-01T10:00:00Z' },
      { name: 'ci', status: 'completed', conclusion: 'success', started_at: '2026-01-01T11:00:00Z' },
      { name: 'lint', status: 'in_progress', conclusion: null, started_at: '2026-01-01T10:30:00Z' },
      { name: 'test', status: 'queued', conclusion: null, started_at: null },
    ];
    assert.deepEqual(latestChecks(runs), [
      { name: 'ci', status: 'COMPLETED', conclusion: 'SUCCESS' },
      { name: 'lint', status: 'IN_PROGRESS', conclusion: null },
      { name: 'test', status: 'QUEUED', conclusion: null },
    ]);
  });

  it('should handle a missing or empty check_runs array', () => {
    assert.deepEqual(latestChecks(), []);
    assert.deepEqual(latestChecks([]), []);
    assert.deepEqual(latestChecks(undefined), []);
  });
});

describe('TrackingSyncCore.computeCiStatus', () => {
  const check = (status, conclusion) => ({ status, conclusion });

  it('should return NONE without any check', () => {
    assert.equal(computeCiStatus([]), 'NONE');
    assert.equal(computeCiStatus(), 'NONE');
  });

  it('should return FAILURE when any check failed', () => {
    assert.equal(computeCiStatus([check('COMPLETED', 'FAILURE')]), 'FAILURE');
    assert.equal(computeCiStatus([check('COMPLETED', 'SUCCESS'), check('COMPLETED', 'TIMED_OUT')]), 'FAILURE');
    assert.equal(computeCiStatus([check('COMPLETED', 'ACTION_REQUIRED')]), 'FAILURE');
  });

  it('should return IN_PROGRESS while anything is still running', () => {
    assert.equal(computeCiStatus([check('IN_PROGRESS', null)]), 'IN_PROGRESS');
    assert.equal(computeCiStatus([check('COMPLETED', 'SUCCESS'), check('QUEUED', null)]), 'IN_PROGRESS');
  });

  it('should return SUCCESS when everything completed without failure', () => {
    assert.equal(computeCiStatus([check('COMPLETED', 'SUCCESS')]), 'SUCCESS');
    assert.equal(computeCiStatus([check('COMPLETED', 'NEUTRAL'), check('COMPLETED', 'SKIPPED')]), 'SUCCESS');
  });
});

describe('TrackingSyncCore.aggregateReviews', () => {
  const review = (login, state) => ({ user: { login }, state });

  it('should keep only the last meaningful state per reviewer', () => {
    const reviews = [
      review('alice', 'COMMENTED'),
      review('alice', 'APPROVED'),
      review('bob', 'APPROVED'),
      review('bob', 'DISMISSED'),
      review('bob', 'CHANGES_REQUESTED'),
      review('carol', 'COMMENTED'),
      { state: 'APPROVED' }, // no user: ignored
    ];
    assert.deepEqual(aggregateReviews(reviews), {
      approvedBy: ['alice'],
      reviewDecision: 'CHANGES_REQUESTED',
    });
  });

  it('should report APPROVED without pending changes', () => {
    assert.deepEqual(aggregateReviews([review('alice', 'APPROVED'), review('bob', 'APPROVED')]), {
      approvedBy: ['alice', 'bob'],
      reviewDecision: 'APPROVED',
    });
  });

  it('should report REVIEW_REQUIRED when nobody reviewed', () => {
    assert.deepEqual(aggregateReviews([]), { approvedBy: [], reviewDecision: 'REVIEW_REQUIRED' });
  });
});

describe('fetch-snapshot.mjs enrichOpenPrCi', () => {
  it('should enrich OPEN PRs with CI status, checks, review decision and ciSha', async () => {
    const caseObj = {
      id: 'issue-5',
      effectiveNumber: 5,
      type: 'issue',
      prs: [{
        number: 500,
        state: 'OPEN',
        headSha: 'abc123',
        ciStatus: 'NONE',
        checks: [],
      }],
    };
    const closedPrCase = {
      id: 'issue-6',
      effectiveNumber: 6,
      type: 'issue',
      prs: [{ number: 501, state: 'MERGED', headSha: 'def456', ciStatus: 'NONE', checks: [] }],
    };
    const cases = [caseObj, closedPrCase];

    const fetchJson = async url => {
      if (url.includes('/commits/abc123/check-runs')) {
        return { check_runs: [{ name: 'ci', status: 'completed', conclusion: 'success', started_at: '2026-01-01T00:00:00Z' }] };
      }
      if (url.includes('/pulls/500/reviews')) {
        return [{ user: { login: 'alice' }, state: 'APPROVED' }];
      }
      throw new Error('unexpected url ' + url);
    };

    const enriched = await enrichOpenPrCi(cases, fetchJson);
    assert.equal(enriched, 1);
    const pr = cases[0].prs[0];
    assert.equal(pr.ciStatus, 'SUCCESS');
    assert.equal(pr.ciSha, 'abc123');
    assert.equal(pr.checks.length, 1);
    assert.equal(pr.reviewDecision, 'APPROVED');
    assert.deepEqual(pr.approvedBy, ['alice']);
    assert.equal(cases[1].prs[0].ciStatus, 'NONE'); // closed PR untouched
  });

  it('should leave a PR as NONE when the fetch fails and move on', async () => {
    const cases = [
      { id: 'issue-7', effectiveNumber: 7, type: 'issue', prs: [{ number: 700, state: 'OPEN', headSha: 'h1', ciStatus: 'NONE', checks: [] }] },
      { id: 'issue-8', effectiveNumber: 8, type: 'issue', prs: [{ number: 800, state: 'OPEN', headSha: 'h2', ciStatus: 'NONE', checks: [] }] },
    ];
    let calls = 0;
    const fetchJson = async url => {
      calls++;
      if (url.includes('/commits/h1/')) throw new Error('GitHub API error 500');
      if (url.includes('/commits/h2/')) return { check_runs: [{ name: 'ci', status: 'completed', conclusion: 'success', started_at: 'x' }] };
      return [];
    };
    const enriched = await enrichOpenPrCi(cases, fetchJson);
    assert.equal(enriched, 2);
    assert.equal(cases[0].prs[0].ciStatus, 'NONE');
    assert.equal(cases[1].prs[0].ciStatus, 'SUCCESS');
    assert.equal(calls, 4);
  });
});

describe('fetch-snapshot.mjs renderSnapshot', () => {
  it('should emit a snapshot evaluable in a VM that defines all three constants', () => {
    const cases = [{ id: 'issue-1', type: 'issue', effectiveNumber: 1, title: 'x' }];
    const standalonePrs = [{ number: 42, title: 'y' }];
    const out = renderSnapshot(cases, standalonePrs, '2026-12-05T00:00:00.000Z', '1.4.5');

    assert.match(out, /^\/\/ Snapshot generated on 2026-12-05T00:00:00.000Z/);
    const [gotCases, gotPrs, gotVersion] = vm.runInNewContext(
      `${out}; [SNAPSHOT_CASES, SNAPSHOT_STANDALONE_PRS, SNAPSHOT_RELEASED_VERSION]`,
      {},
    );
    // JSON comparison: the VM arrays come from a different realm, so prototypes differ.
    assert.equal(JSON.stringify(gotCases), JSON.stringify(cases));
    assert.equal(JSON.stringify(gotPrs), JSON.stringify(standalonePrs));
    assert.equal(gotVersion, '1.4.5');
  });

  it('should keep the empty-arrays fallback and write null for the released version by default', () => {
    const out = renderSnapshot([], [], '2026-12-05T00:00:00.000Z');
    const [gotCases, gotPrs, gotVersion] = vm.runInNewContext(
      `${out}; [SNAPSHOT_CASES, SNAPSHOT_STANDALONE_PRS, SNAPSHOT_RELEASED_VERSION]`,
      {},
    );
    assert.equal(JSON.stringify(gotCases), '[]');
    assert.equal(JSON.stringify(gotPrs), '[]');
    assert.equal(gotVersion, null);
  });
});

describe('fetch-snapshot.mjs readReleasedVersion', () => {
  it('should read the version key from the repo manifest', async () => {
    const { readFile } = await import('node:fs/promises');
    const { fileURLToPath } = await import('node:url');
    const manifestPath = new URL('../../.release-please-manifest.json', import.meta.url);
    const expected = JSON.parse(await readFile(fileURLToPath(manifestPath), 'utf8'))['.'];
    assert.equal(await readReleasedVersion(), expected);
    assert.ok(typeof expected === 'string' && expected.length > 0);
  });
});

describe('TrackingSyncCore.activeTagChips', () => {
  it('should highlight only the current version at load', () => {
    assert.deepEqual([...activeTagChips('ALL', 'v1.5.0')], ['v1.5.0']);
  });
  it('should highlight « Tous les tags » when no version and no tag is selected', () => {
    assert.deepEqual([...activeTagChips('ALL', 'ALL')], ['ALL']);
  });
  it('should combine the selected version with another tag', () => {
    assert.deepEqual([...activeTagChips('bug', 'v1.5.0')].sort(), ['bug', 'v1.5.0']);
  });
  it('should highlight a non-version tag alone when every version is shown', () => {
    assert.deepEqual([...activeTagChips('bug', 'ALL')], ['bug']);
  });
});
