import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/l10n/locale_service.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_gateway.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_snapshot.dart';
import 'package:mediavore/features/home_widgets/data/widget_poster_resolver.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

/// Rebuilds the data of the three home-screen widgets ("Up next", "Upcoming",
/// "Search") and pushes it through [HomeWidgetGateway].
///
/// Resilient by design: a failure is logged and the widgets keep their last
/// good data. Concurrent [sync] calls coalesce into the in-flight run and
/// schedule at most one extra run afterwards, so repeated triggers (a tab
/// change, a background task, a notification refresh) never pile up.
@lazySingleton
class HomeWidgetSyncService {
  HomeWidgetSyncService({
    required MediaRepository repository,
    required LocaleService localeService,
    required HomeWidgetGateway gateway,
    required WidgetPosterResolver posterResolver,
  }) : _repository = repository,
       _localeService = localeService,
       _gateway = gateway,
       _posters = posterResolver;

  final MediaRepository _repository;
  final LocaleService _localeService;
  final HomeWidgetGateway _gateway;
  final WidgetPosterResolver _posters;

  Future<void>? _inFlight;
  bool _rerunQueued = false;

  /// Rebuilds and pushes the three widgets.
  ///
  /// While a sync is running, a new call returns the same future and requests
  /// one extra run once the current one is done. On a host with no widgets
  /// (`!gateway.isSupported`) the call returns immediately without reading
  /// anything. Never throws.
  Future<void> sync() {
    if (!_gateway.isSupported) {
      debugPrint('Home widget sync skipped: no Android home widgets here.');
      return Future<void>.value();
    }
    final inFlight = _inFlight;
    if (inFlight != null) {
      _rerunQueued = true;
      return inFlight;
    }
    final run = _pushNow();
    _inFlight = run;
    return run;
  }

  Future<void> _pushNow() async {
    try {
      final locale = _localeService.current;
      // Absolute date labels (DateFormat) need the locale's symbols; in a
      // background isolate nothing has loaded them yet.
      await initializeDateFormatting(locale.code);
      final l10n = lookupAppLocalizations(locale.locale);
      final inProgress = await _repository.getInProgressItems();
      final notified = await _repository.getNotifiedItems();
      final seen = await _repository.getSeenItems();
      final updatedAt = DateTime.now();

      var snapshot = buildHomeWidgetSnapshot(
        inProgress: inProgress,
        notified: notified,
        seen: seen,
        now: updatedAt,
        l10n: l10n,
      );
      snapshot = await _withPosters(snapshot);

      for (final kind in HomeWidgetKind.values) {
        await _gateway.update(
          kind,
          snapshot.contentOf(kind).toPayload(updatedAt),
        );
      }
    } catch (error, stackTrace) {
      // Catch everything, not just `on Exception`: a range or cast error
      // must never escape either.
      debugPrint('Home widget sync failed: $error\n$stackTrace');
    } finally {
      _inFlight = null;
      if (_rerunQueued) {
        _rerunQueued = false;
        unawaited(sync());
      }
    }
  }

  /// Resolves a poster file for every row that has a poster path; a broken
  /// poster never fails the whole sync, it is just left without one.
  Future<HomeWidgetSnapshot> _withPosters(HomeWidgetSnapshot snapshot) async {
    var resolved = snapshot;
    for (final kind in HomeWidgetKind.values) {
      final items = await Future.wait([
        for (final row in snapshot.contentOf(kind).items) _withPoster(row),
      ]);
      resolved = resolved.withRows(kind, items);
    }
    return resolved;
  }

  Future<HomeWidgetRow> _withPoster(HomeWidgetRow row) async {
    final path = row.posterPath;
    if (path == null) return row;
    try {
      return row.withPosterFile(await _posters.resolve(path));
    } catch (_) {
      return row;
    }
  }
}
