# Releasing

Releases are cut by [release-please](https://github.com/googleapis/release-please) from the
Conventional Commits on `main` (decision A of #237, epic #244). Nobody edits the version or
pushes a tag by hand.

## How a release happens

1. Every merge to `main` runs `.github/workflows/release.yml`: first `ci.yml` (analyze + test),
   then release-please. A red `main` never produces a release PR update, a tag or a build.
2. release-please opens or updates **one** PR, `chore(release): vX.Y.Z`, which edits
   `pubspec.yaml` (`version:`), `lib/core/utils/app_version.dart` (version shown in *About*,
   line marked `x-release-please-version`), `CHANGELOG.md` and `.release-please-manifest.json`.
   The next version comes from the commits since the last release:

   | Commit on `main` (= squashed PR title) | Bump |
   | --- | --- |
   | `fix:`, `perf:` | patch `1.1.0 → 1.1.1` |
   | `feat:` | minor `1.1.0 → 1.2.0` |
   | `feat!:` or footer `BREAKING CHANGE:` | major `1.1.0 → 2.0.0` |
   | `chore`, `ci`, `docs`, `refactor`, `test`, `build`, `style` | none on their own (hidden from the changelog) |

   A commit footer `Release-As: 1.3.0` forces a version. A non-conforming commit is ignored.
   The `bump` type is obsolete: only the release PR changes the version.
3. **To release, run the manual checklist** (`DOCS/release-checklist.md`), tick its box in the
   release PR (footer set by `pull-request-footer`), **then merge the release PR** (squash). The run on that merge creates the tag `vX.Y.Z`
   and the GitHub release (notes = the changelog section), then builds the Android APK and AAB
   from the tag in the same workflow and attaches the APK to that release.

Config: `release-please-config.json` (release type `dart`, tags `vX.Y.Z` without component,
changelog sections) and `.release-please-manifest.json` (current version, bootstrapped at
`1.1.0`). `bootstrap-sha` only bounds the first changelog when no `v1.1.0` GitHub release is
found; it is ignored afterwards.

## Version and build number (#236)

- `pubspec.yaml` `version: X.Y.Z+N`: `X.Y.Z` is owned by release-please. Before building a tag,
  CI runs `tool/check_release_version.sh vX.Y.Z` and fails if `X.Y.Z` differs from the tag.
  `appVersion` in `lib/core/utils/app_version.dart` must equal it too: a unit test fails otherwise.
- The `+N` in `pubspec.yaml` is **not** used for builds (release-please increments it, which is
  harmless). CI passes `--build-number ${{ github.run_number }}`: it grows with every run of
  `release.yml`, so two runs never share a build number (Android `versionCode`, iOS
  `CFBundleVersion`). A re-run of the same run keeps its number, which is fine since it rebuilds
  the same commit; a store will reject a second upload of that number.
- `run_number` restarts at 1 for a new workflow file (`release.yml` replaced `android-build.yml`).
  If a store already holds a higher build number, add a fixed offset in the build step.

## Android artifacts (#238)

The `android` job of `release.yml` builds, with the upload key (`DOCS/android-release-signing.md`)
and the same build number:

- `app-release.apk` (direct download from the GitHub release) and `app-release.aab` (Play Store);
- `app-release.apk.sha256` and `app-release.aab.sha256` (`sha256sum` format with bare file names:
  check a download with `sha256sum -c app-release.apk.sha256`); the hashes are also printed in
  the run summary.

They are uploaded as the workflow artifact `mediavore-android-release` (7 days), which later jobs
of the same run attach to the release. Before that, `tool/check_16kb_alignment.sh` fails the job
unless the artifacts support 16 KB memory pages (Android 15+, required by Google Play): every
`LOAD` segment of the 64-bit native libraries (`arm64-v8a`, `x86_64`) has an alignment ≥ 16 KB,
and, for the APK, `zipalign -c -P 16` passes (uncompressed libraries start on a 16 KB boundary).
Run it locally on a build with `tool/check_16kb_alignment.sh build/app/outputs/flutter-apk/app-release.apk`
(needs `readelf`, `unzip`, and `ANDROID_HOME` with build-tools ≥ 35, or `ZIPALIGN=/path/to/zipalign`).

## GitHub release (#239)

release-please creates the release; the `github-release` job of the same run then attaches
`mediavore-vX.Y.Z.apk`, `mediavore-vX.Y.Z.apk.sha256`, and the stable aliases `mediavore.apk` /
`mediavore.apk.sha256`, and appends the SHA-256 to the notes.
The job then fails the run if `releases/latest/download/mediavore.apk` (or its `.sha256`) does
not answer HTTP 200 for the latest release; a manual run of `release.yml` on the tag re-attaches
the assets.
The `pages` job then runs `.github/workflows/pages.yml` to rebuild and deploy the showcase website
(`site/`) with the new version, release date, file size, and SHA-256 fingerprint.
The release is therefore visible a few minutes before its APK. The job is idempotent
(`--clobber`, notes edited once): re-run it if the upload failed, or dispatch the workflow on the
tag, which rebuilds and re-attaches the APK to the existing release (it fails if the tag has no
release). Release notes are not regenerated by GitHub: they are release-please's changelog
section, built from the Conventional Commits since the previous tag.

## iOS / TestFlight (#241)

The `ios` job (macOS runner) builds `flutter build ipa` from the same tag with the same build
number, signs it with the Apple Distribution certificate and App Store profile stored as
secrets, and uploads it to App Store Connect with `xcrun altool`. The build then appears in
TestFlight after Apple's processing; submitting it for App Store review stays manual. Details,
secrets and setup: `DOCS/ios-release.md`.

## Manual test build

*Actions → Release → Run workflow* on any branch or tag: runs analyze/test then builds the APK
and AAB (artifact `mediavore-android-release`) and the signed IPA (artifact
`mediavore-ios-release`), without release-please. On a tag ref the pubspec/tag check runs too,
then the APK is attached to that tag's existing GitHub release.
The IPA is uploaded to TestFlight only if the `testflight` input is checked.
App Store Connect refuses it if the `pubspec.yaml` version is already released on the App Store
(bump the version, or test from the open release PR's branch).
The `play_track` input (`none` by default) also uploads that AAB to the chosen Google Play track.

## Google Play upload (#242, optional)

The `play-store` job of `release.yml` uploads `app-release.aab` of the same run (artifact
`mediavore-android-release`, checksum verified) to Google Play with
[`r0adkll/upload-google-play`](https://github.com/r0adkll/upload-google-play). It is opt-in:

- without the secret `PLAY_SERVICE_ACCOUNT_JSON` the job only logs a notice and succeeds;
- on a release, the AAB goes to the track in the repository variable `PLAY_TRACK`
  (default `internal`); on a manual run, only if `play_track` is not `none`;
- release status = variable `PLAY_RELEASE_STATUS` (default `completed`, i.e. rolled out to the
  track's testers). Set it to `draft` while the app has never been rolled out: the Play API
  rejects any other status on a draft app.

Google Play refuses a `versionCode` it already holds: the build number (`run_number`, see above)
must stay above every AAB already uploaded, including manual ones.

## One-time setup (repository admin)

1. **Token for release-please.** With the default `GITHUB_TOKEN`, the release PR triggers no
   workflow, so its required checks (CI, PR title) never run and it cannot be merged without
   bypassing protection. Create one of:
   - a **fine-grained PAT** on `Zimberts/MediaVore` with *Contents: read and write*,
     *Pull requests: read and write*, *Issues: read and write*, stored as the Actions secret
     `RELEASE_PLEASE_TOKEN` (expires: renew it);
   - or a **GitHub App** with the same permissions, installed on the repo; then replace the
     token line in `release.yml` with an `actions/create-github-app-token` step (secrets
     `RELEASE_APP_ID`, `RELEASE_APP_PRIVATE_KEY`). Preferred for an organization: not tied to
     a person, no expiry.

   Without the secret the workflow still works and warns; the release PR then needs its
   checks run by hand (e.g. close/reopen it, or push an empty commit to its branch).
2. *Settings → Actions → General → Workflow permissions*: allow GitHub Actions to create and
   approve pull requests (needed only for the `GITHUB_TOKEN` fallback).
3. *Settings → General → Pull Requests*: allow **squash merging only**, default message
   = PR title, so the PR title (checked by CI) is the commit release-please reads.
4. Android signing secrets: `DOCS/android-release-signing.md`.
5. iOS signing and App Store Connect secrets: `DOCS/ios-release.md`.
6. Google Play upload (optional, owner of the Play developer account):
   1. **App record.** Play Console → *Create app* (package `fr.zimberts.mediavore`). The API
      cannot create an app nor make its first upload: run *Actions → Release → Run workflow*
      (`play_track` = `none`), download the AAB from the run's artifact and upload it by hand
      to *Testing → Internal testing* (this also enrolls the app in Play App Signing, the CI key
      staying the upload key). Using the CI build keeps its `versionCode` in the CI sequence.
   2. **Service account.** Google Cloud console, any project: enable the *Google Play Android
      Developer API*, create a service account (no Cloud role), *Keys → Add key → JSON*.
   3. **Access.** Play Console → *Users and permissions → Invite new users*: the service
      account e-mail, app `MediaVore`, permissions *Release to testing tracks* (plus *Release
      apps to production* only if `PLAY_TRACK` will be `production`). It can take up to 24 h
      before the API accepts the account.
   4. **GitHub.** Actions secret `PLAY_SERVICE_ACCOUNT_JSON` = the whole JSON file; optional
      Actions variables `PLAY_TRACK` and `PLAY_RELEASE_STATUS` (`draft` until the first rollout).
