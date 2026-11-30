/// Whether this build updates itself from GitHub Releases (#487).
///
/// Only the APK attached to GitHub releases sets it, with
/// `--dart-define=MEDIAVORE_GITHUB_UPDATES=true`; the same define makes
/// `android/app/build.gradle.kts` add `REQUEST_INSTALL_PACKAGES` and the APK
/// `FileProvider` to the manifest. The Play Store AAB and iOS builds leave it
/// off: Google Play forbids self-updates through that permission, and a Play
/// install could not install the GitHub APK anyway (different signature).
const bool githubUpdatesEnabled = bool.fromEnvironment(
  'MEDIAVORE_GITHUB_UPDATES',
);
