import 'package:mediavore/core/di/injection.dart';

/// Resolves [T] from the service locator, or returns `null` when it is not
/// registered (bare widget tests, optional features).
///
/// Pages use it for dependencies that are optional in tests so that a missing
/// registration never throws before the first frame.
T? locateOrNull<T extends Object>() {
  try {
    return locator.isRegistered<T>() ? locator<T>() : null;
  } catch (_) {
    return null;
  }
}
