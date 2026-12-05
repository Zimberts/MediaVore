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
into `index.html`, `styles.css`, `sync-core.js`, `snapshot.js` and `app.js` (relative URLs
only, since the site is served under `/MediaVore/`).

- Live data comes from the GitHub API; the page still syncs live on load every 2 minutes.
- `snapshot.js` is a generated snapshot of public GitHub data used as a fallback when the API
  is rate-limited. It is **not versioned** (see the root `.gitignore`): `scripts/fetch-snapshot.mjs`
  regenerates it at build time (`prebuild` / `predev`, also `npm run snapshot` on demand). It uses
  `GITHUB_TOKEN` when the environment variable is present, and falls back to an empty snapshot
  (with a warning) when the GitHub API fails, so the build never fails because of GitHub.
- `sync-core.js` is the shared pure merging core (GitHub issues/PRs → dashboard cases) used both
  by `app.js` at runtime and by `scripts/fetch-snapshot.mjs` at build time.
- A GitHub token entered in the page's token modal (stored in `localStorage`) is optional and
  client-side only: it is sent only to `api.github.com`.

## Adding a new language

1. Copy `src/i18n/en.json` to `src/i18n/<code>.json` and translate all values.
2. Import it and add an entry in `LOCALES` inside `src/i18n/index.ts`.
3. Add `<code>` to `i18n.locales` in `astro.config.mjs`.
4. Add `src/pages/<code>/index.astro` rendering `<LandingPage locale="<code>" />`.
5. Run `npm test && npm run check && npm run build` to verify key parity and static output.
