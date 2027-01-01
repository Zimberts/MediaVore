# MediaVore Showcase Website

Static Astro site deployed to GitHub Pages at <https://zimberts.github.io/MediaVore/>.

## Deployment

`.github/workflows/pages.yml` builds and deploys the site. It runs:

- on every push to `main` that touches `site/**` (the `deploy` job of `site.yml`, after the checks pass);
- after each app release (the `pages` job of `release.yml`), to refresh the version and APK fingerprint;
- manually (`workflow_dispatch`), preferably from `main`, which the `github-pages` environment accepts.

One-time repository setting: **Settings → Pages → Build and deployment → Source: GitHub Actions**.

## Local development

```bash
cd site
npm ci
npm run dev
```

## Checks & build

```bash
npm run check      # TypeScript & Astro diagnostics
npm test           # Unit tests + i18n key parity check
npm run build      # Static build into dist/
```

## Project tracking page

`public/tracking/` holds an internal issues/PR tracking dashboard (French UI) that tracks
issues, PRs, CI status and the dependency graph between issues. It is reachable from the
footer link on the landing page and is split from `.tracking-source/pr_dependency_graph.html`
into `index.html`, `styles.css`, `sync-core.js`, `markdown.js`, `snapshot.js` and `app.js` (relative URLs
only, since the site is served under `/MediaVore/`).

- Live data comes from the GitHub API with an **incremental sync**: every load or manual
  refresh fetches only the open issues (`issues?state=open`) and open PRs (`pulls?state=open`),
  merges them into the local cache, and refreshes CI/reviews only for open PRs whose head moved
  or whose checks are still running (a handful of API calls per refresh). The number of API calls
  is shown in the sync label's tooltip and in `console.info`.
- On first load the page opens on the **home view**: the dependency graph scoped to the
  **current version** (`vX.Y.Z` labels, the current one detected from `snapshot.js`'s
  `SNAPSHOT_RELEASED_VERSION`), open issues with a PR that is open or not yet merged. The chosen
  view (graph/cards/table) is persisted in `localStorage`.
- The **« Charger l'historique »** button runs the heavier work out of the sync loop, on demand:
  it loads the closed issues/PRs once (then only changes since the last full load via `since=`),
  backfills CI status for closed PRs (10 per click), and marks the open cases that disappeared
  from the open lists for re-verification. Switching the version filter to « Toutes les versions »
  or the issue filter to « Issues Fermées » triggers it automatically.
- `snapshot.js` is a generated snapshot of public GitHub data used as a fallback when the API
  is rate-limited. It is **not versioned** (see the root `.gitignore`): `scripts/fetch-snapshot.mjs`
  regenerates it at build time (`prebuild` / `predev`, also `npm run snapshot` on demand). It uses
  `GITHUB_TOKEN` when the environment variable is present, and falls back to an empty snapshot
  (with a warning) when the GitHub API fails, so the build never fails because of GitHub. It also
  writes `SNAPSHOT_RELEASED_VERSION` (read from the repo's `.release-please-manifest.json`).
- `markdown.js` renders issue/PR bodies (GitHub-flavoured subset: headings, lists, task lists,
  tables, code, quotes, links, `#123` references) in the inspector drawer. It is escape-first:
  raw HTML from a body is shown as text, never emitted, and links accept only `http(s)` URLs,
  because the page keeps a GitHub token in `localStorage`. Tests: `scripts/markdown.test.mjs`.
- `sync-core.js` is the shared pure merging core (GitHub issues/PRs → dashboard cases) used both
  by `app.js` at runtime and by `scripts/fetch-snapshot.mjs` at build time. It also holds the
  version helpers (`versionLabels`, `currentVersion`, `compareSemver`) and the stale-open
  detection (whole cases and the linked PRs inside them) used by the incremental sync.
- A GitHub token entered in the page's token modal (stored in `localStorage`) is optional and
  client-side only: it is sent only to `api.github.com`. Without it, the incremental sync still
  works within the unauthenticated API quota.

## Adding a new language

1. Copy `src/i18n/en.json` to `src/i18n/<code>.json` and translate all values.
2. Import it and add an entry in `LOCALES` inside `src/i18n/index.ts`.
3. Add `<code>` to `i18n.locales` in `astro.config.mjs`.
4. Add `src/pages/<code>/index.astro` rendering `<LandingPage locale="<code>" />`.
5. Run `npm test && npm run check && npm run build` to verify key parity and static output.
