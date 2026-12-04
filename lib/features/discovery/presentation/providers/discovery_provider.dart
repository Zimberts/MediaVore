import 'package:flutter/foundation.dart';

/// Modes of the Discover tab.
enum DiscoverMode { explore, swipe }

/// UI state of the Discover tab; data stays in `SearchProvider` and
/// `BookSearchProvider`.
class DiscoveryProvider extends ChangeNotifier {
  DiscoveryProvider();

  DiscoverMode _mode = DiscoverMode.explore;
  bool _booksOnly = false;

  DiscoverMode get mode => _mode;

  /// The « Livres » type chip is selected: only books are searched and shown.
  bool get booksOnly => _booksOnly;

  void setMode(DiscoverMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
  }

  void setBooksOnly(bool value) {
    if (value == _booksOnly) return;
    _booksOnly = value;
    notifyListeners();
  }
}
