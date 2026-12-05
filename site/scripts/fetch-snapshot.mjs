// fetch-snapshot.mjs — Regenerates public/tracking/snapshot.js from the public GitHub API.
//
// Runs automatically as the `prebuild`/`predev` step of the site, or on demand with
// `npm run snapshot`. It never fails the build: on any network/API error (or rate
// limit) it writes an empty snapshot and exits 0.
//
// Pure helpers (`renderSnapshot`, `buildStandalonePrs`) are exported for unit tests;
// the fetch only happens when this file is executed directly.

import { readFile, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const REPO = 'Zimberts/MediaVore';
const ISSUES_URL = `https://api.github.com/repos/${REPO}/issues?state=all`;
const PULLS_URL = `https://api.github.com/repos/${REPO}/pulls?state=all`;
const MAX_PAGES = 50;
const PER_PAGE = 100;

/** Absolute path of the generated snapshot file. */
export const snapshotPath = join(
  dirname(fileURLToPath(import.meta.url)),
  '..',
  'public',
  'tracking',
  'snapshot.js',
);

/** Absolute path of the repo's release manifest (two levels up from site/scripts). */
const releaseManifestPath = join(
  dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
  '.release-please-manifest.json',
);

/**
 * Read the last released version (`{".": "1.4.5"}`) from the repo root manifest.
 * Returns `null` when the file is missing, unreadable or malformed.
 */
export async function readReleasedVersion() {
  try {
    const raw = await readFile(releaseManifestPath, 'utf8');
    const manifest = JSON.parse(raw);
    const version = manifest && manifest['.'];
    return typeof version === 'string' && version.trim() ? version.trim() : null;
  } catch {
    return null;
  }
}

function apiHeaders() {
  const headers = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'mediavore-site-build',
  };
  const token = process.env.GITHUB_TOKEN;
  if (token) headers.Authorization = `Bearer ${token}`;
  return headers;
}

/**
 * Fetch every page of a GitHub list endpoint (`per_page=100`, stop on a short page,
 * at most MAX_PAGES pages). Throws on any non-OK response, including 403/429 rate limits.
 */
export async function fetchAllPages(baseUrl) {
  const all = [];
  for (let page = 1; page <= MAX_PAGES; page++) {
    const res = await fetch(`${baseUrl}&per_page=${PER_PAGE}&page=${page}`, {
      headers: apiHeaders(),
    });
    if (!res.ok) {
      if (res.status === 403 || res.status === 429) {
        throw new Error(`GitHub API rate limit (${res.status}) on page ${page}`);
      }
      throw new Error(`GitHub API error ${res.status} (page ${page})`);
    }
    const batch = await res.json();
    if (!Array.isArray(batch) || batch.length === 0) break;
    all.push(...batch);
    if (batch.length < PER_PAGE) break;
  }
  return all;
}

/**
 * Derive the SNAPSHOT_STANDALONE_PRS array (same shape as in the committed file) from
 * the standalone cases: the primary PR object plus the case-level body and labels.
 */
export function buildStandalonePrs(cases) {
  return cases
    .filter(c => c.type === 'standalone_pr')
    .map(c => {
      const pr = c.primaryPr || {};
      return {
        number: pr.number,
        title: pr.title,
        state: pr.state,
        isDraft: pr.isDraft,
        branch: pr.branch,
        url: pr.url,
        mergedAt: pr.mergedAt,
        createdAt: pr.createdAt,
        body: c.body,
        labels: c.labels,
        ciStatus: pr.ciStatus,
        checks: pr.checks,
        approvedBy: pr.approvedBy,
        reviewDecision: pr.reviewDecision,
      };
    });
}

/**
 * Pre-fetch the CI status (check-runs on the head SHA) and the review decision of
 * every OPEN PR of the merged `cases`, mutating the PR objects in place. This is
 * what keeps the runtime's first load light: the generated snapshot already carries
 * the CI/review data, so the page only re-fetches PRs whose head moved since the build.
 *
 * `fetchJson(url)` must resolve with the parsed JSON body or reject. Failures are
 * per-PR and silent (the PR simply stays `ciStatus: NONE`); a rate limit makes the
 * loop stop early to spare the quota. Returns the number of enriched PRs.
 */
export async function enrichOpenPrCi(cases, fetchJson) {
  const openPrs = [];
  cases.forEach(c => (c.prs || []).forEach(pr => {
    if (pr.state === 'OPEN' && pr.headSha && !openPrs.includes(pr)) openPrs.push(pr);
  }));
  const { latestChecks, computeCiStatus, aggregateReviews } = globalThis.TrackingSyncCore;
  for (const pr of openPrs) {
    try {
      const [checkRuns, reviews] = await Promise.all([
        fetchJson(`https://api.github.com/repos/${REPO}/commits/${pr.headSha}/check-runs?per_page=100`),
        fetchJson(`https://api.github.com/repos/${REPO}/pulls/${pr.number}/reviews?per_page=100`),
      ]);
      const checks = latestChecks(checkRuns && checkRuns.check_runs);
      pr.checks = checks;
      pr.ciStatus = computeCiStatus(checks);
      pr.ciSha = pr.headSha;
      const { approvedBy, reviewDecision } = aggregateReviews(reviews);
      pr.approvedBy = approvedBy;
      pr.reviewDecision = reviewDecision;
    } catch (err) {
      // A rate limit (403/429) aborts the prefetch loop to spare the quota; any
      // other transient error just keeps that PR as NONE and we move on.
      const msg = ` ${err && err.message} `.toLowerCase();
      if (msg.includes('403') || msg.includes('429') || msg.includes('rate limit')) break;
    }
  }
  return openPrs.length;
}

/**
 * Serialize a snapshot to the file content: one comment line (date + counts) then the
 * three globals consumed by index.html / app.js, `const` declarations as before.
 * `releasedVersion` is the last released version (or `null` when unreadable).
 */
export function renderSnapshot(
  cases,
  standalonePrs,
  date = new Date().toISOString(),
  releasedVersion = null,
) {
  const header =
    `// Snapshot generated on ${date} by scripts/fetch-snapshot.mjs ` +
    `(${cases.length} cases, ${standalonePrs.length} standalone PRs)`;
  return (
    `${header}\n` +
    `const SNAPSHOT_CASES = ${JSON.stringify(cases)};\n` +
    `const SNAPSHOT_STANDALONE_PRS = ${JSON.stringify(standalonePrs)};\n` +
    `const SNAPSHOT_RELEASED_VERSION = ${JSON.stringify(releasedVersion)};\n`
  );
}

async function main() {
  let cases = [];
  let standalonePrs = [];
  const releasedVersion = await readReleasedVersion();
  try {
    // The core is a classic browser script; importing it in Node (ESM) just executes
    // it and leaves globalThis.TrackingSyncCore set by its IIFE.
    await import(new URL('../public/tracking/sync-core.js', import.meta.url));
    const { mergeGitHubData } = globalThis.TrackingSyncCore;

    const [fetchedItems, fetchedPulls] = await Promise.all([
      fetchAllPages(ISSUES_URL),
      fetchAllPages(PULLS_URL),
    ]);

    // Issues are "pieces" of PRs in the issues endpoint; mergeGitHubData skips them.
    mergeGitHubData(cases, fetchedItems, fetchedPulls);
    cases.sort((a, b) => (b.effectiveNumber || 0) - (a.effectiveNumber || 0));
  } catch (err) {
    cases = [];
    console.warn(`fetch-snapshot: GitHub sync failed (${err.message}); writing an empty snapshot.`);
  }

  // Build-time CI/reviews prefetch for the OPEN PRs: the generated snapshot then
  // carries the CI data, so the runtime's first load only re-fetches PRs whose
  // head moved. Failures here never empty the snapshot (only the base fetch does).
  if (cases.length > 0) {
    const fetchJson = async url => {
      const res = await fetch(url, { headers: apiHeaders() });
      if (!res.ok) throw new Error(`GitHub API error ${res.status}`);
      return res.json();
    };
    const enriched = await enrichOpenPrCi(cases, fetchJson).catch(err => {
      console.warn(`fetch-snapshot: CI prefetch failed (${err.message}); continuing without CI data.`);
      return 0;
    });
    if (enriched > 0) {
      console.log(`fetch-snapshot: prefetched CI/reviews for ${enriched} open PR(s).`);
    }
  }
  standalonePrs = buildStandalonePrs(cases);

  await writeFile(
    snapshotPath,
    renderSnapshot(cases, standalonePrs, new Date().toISOString(), releasedVersion),
    'utf8',
  );
  console.log(`fetch-snapshot: wrote ${snapshotPath} (${cases.length} cases, ${standalonePrs.length} standalone PRs, released ${releasedVersion}).`);
}

const isDirectRun = import.meta.url === pathToFileURL(process.argv[1]).href;
if (isDirectRun) {
  main().catch(async err => {
    // Last-resort guard: never let a snapshot problem fail the site build.
    console.warn(`fetch-snapshot: unexpected failure (${err.message}); writing an empty snapshot.`);
    const releasedVersion = await readReleasedVersion();
    await writeFile(
      snapshotPath,
      renderSnapshot([], [], new Date().toISOString(), releasedVersion),
      'utf8',
    );
  });
}
