import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/utils/notification_center_filter.dart';
import 'package:mediavore/core/utils/release_groups.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

/// One of the three home-screen widgets the app pushes.
enum HomeWidgetKind {
  /// "Up next" / « À regarder »: series in progress.
  upNext('up_next', 'fr.zimberts.mediavore.widgets.UpNextWidgetProvider'),

  /// "Upcoming" / « Prochaines sorties »: followed releases.
  upcoming('upcoming', 'fr.zimberts.mediavore.widgets.UpcomingWidgetProvider'),

  /// "Search" / « Recherche »: a shortcut straight into the search.
  search('search', 'fr.zimberts.mediavore.widgets.SearchWidgetProvider');

  const HomeWidgetKind(this.key, this.provider);

  /// Shared preferences key the payload is stored under for the widgets.
  final String key;

  /// Fully qualified Android `AppWidgetProvider` class the data is pushed to.
  final String provider;
}

/// Maximum number of rows shown by the "Up next" and "Upcoming" widgets.
const int kHomeWidgetMaxRows = 10;

/// One row of a home-screen widget.
class HomeWidgetRow extends Equatable {
  const HomeWidgetRow({
    required this.tmdbId,
    required this.type,
    required this.title,
    required this.subtitle,
    this.date,
    this.progress,
    this.posterPath,
    this.posterFile,
  });

  /// TMDB id of the title; tapping the widget row opens it in the app.
  final int tmdbId;
  final MediaType type;
  final String title;

  /// Short line under the title: the next episode ("S2 E5") for a series in
  /// progress, or what the release is ("Already released", "Movie", ...).
  final String subtitle;

  /// Localized absolute date of an "Upcoming" release; `null` elsewhere.
  final String? date;

  /// Share of a series seen, from 0 to 1; `null` when unknown (no progress).
  final double? progress;

  /// Raw poster path of the title, used to resolve [posterFile]; not serialized.
  final String? posterPath;

  /// Absolute path of the poster on disk, filled by the sync service.
  final String? posterFile;

  /// Row with a [posterFile]; other fields unchanged.
  HomeWidgetRow withPosterFile(String? posterFile) => HomeWidgetRow(
    tmdbId: tmdbId,
    type: type,
    title: title,
    subtitle: subtitle,
    date: date,
    progress: progress,
    posterPath: posterPath,
    posterFile: posterFile,
  );

  Map<String, dynamic> toJson() => {
    'tmdbId': tmdbId,
    'type': type.name,
    'title': title,
    'subtitle': subtitle,
    if (date != null) 'date': date,
    if (progress != null) 'progress': progress,
    if (posterFile != null) 'posterFile': posterFile,
  };

  factory HomeWidgetRow.fromJson(Map<String, dynamic> json) => HomeWidgetRow(
    tmdbId: json['tmdbId'] as int,
    type:
        MediaType.values.asNameMap()[json['type'] as String] ??
        MediaType.unknown,
    title: json['title'] as String,
    subtitle: json['subtitle'] as String,
    date: json['date'] as String?,
    progress: (json['progress'] as num?)?.toDouble(),
    posterFile: json['posterFile'] as String?,
  );

  @override
  List<Object?> get props => [
    tmdbId,
    type,
    title,
    subtitle,
    date,
    progress,
    posterPath,
    posterFile,
  ];
}

/// Pre-localized content of one widget: labels, the empty text and the rows.
class HomeWidgetSection extends Equatable {
  const HomeWidgetSection({
    required this.header,
    required this.empty,
    required this.description,
    required this.items,
  });

  /// Widget title shown at the top.
  final String header;

  /// Text shown when [items] is empty.
  final String empty;

  /// One-line description for the widget picker.
  final String description;

  final List<HomeWidgetRow> items;

  HomeWidgetSection withItems(List<HomeWidgetRow> items) => HomeWidgetSection(
    header: header,
    empty: empty,
    description: description,
    items: items,
  );

  /// JSON stored for the widget: labels, rows and when the data was produced
  /// ([updatedAt], in UTC). This is the payload Kotlin/Glance renders.
  Map<String, dynamic> toJson({required DateTime updatedAt}) => {
    'header': header,
    'empty': empty,
    'description': description,
    'items': [for (final row in items) row.toJson()],
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// [toJson], encoded for `HomeWidget.saveWidgetData`.
  String toPayload(DateTime updatedAt) =>
      jsonEncode(toJson(updatedAt: updatedAt));

  factory HomeWidgetSection.fromJson(Map<String, dynamic> json) =>
      HomeWidgetSection(
        header: json['header'] as String,
        empty: json['empty'] as String,
        description: json['description'] as String,
        items: [
          for (final row in json['items'] as List<dynamic>)
            HomeWidgetRow.fromJson(row as Map<String, dynamic>),
        ],
      );

  @override
  List<Object?> get props => [header, empty, description, items];
}

/// Everything the three home-screen widgets display, already localized.
///
/// Built by [buildHomeWidgetSnapshot] (pure: no I/O, no Flutter dependency)
/// and pushed by `HomeWidgetSyncService`.
class HomeWidgetSnapshot extends Equatable {
  const HomeWidgetSnapshot({
    required this.upNext,
    required this.upcoming,
    required this.search,
  });

  /// "Up next" / « À regarder »: series in progress, non-paused first.
  final HomeWidgetSection upNext;

  /// "Upcoming" / « Prochaines sorties »: dated releases, oldest first.
  final HomeWidgetSection upcoming;

  /// "Search" / « Recherche »: a shortcut into the search, no rows.
  final HomeWidgetSection search;

  /// The section pushed to the widget of [kind].
  HomeWidgetSection contentOf(HomeWidgetKind kind) => switch (kind) {
    HomeWidgetKind.upNext => upNext,
    HomeWidgetKind.upcoming => upcoming,
    HomeWidgetKind.search => search,
  };

  /// Section of [kind] whose rows got posters; other sections unchanged.
  HomeWidgetSnapshot withRows(
    HomeWidgetKind kind,
    List<HomeWidgetRow> items,
  ) => HomeWidgetSnapshot(
    upNext: kind == HomeWidgetKind.upNext ? upNext.withItems(items) : upNext,
    upcoming: kind == HomeWidgetKind.upcoming
        ? upcoming.withItems(items)
        : upcoming,
    search: kind == HomeWidgetKind.search ? search.withItems(items) : search,
  );

  Map<String, dynamic> toJson({required DateTime updatedAt}) => {
    for (final kind in HomeWidgetKind.values)
      kind.key: contentOf(kind).toJson(updatedAt: updatedAt),
  };

  factory HomeWidgetSnapshot.fromJson(Map<String, dynamic> json) =>
      HomeWidgetSnapshot(
        upNext: HomeWidgetSection.fromJson(
          json[HomeWidgetKind.upNext.key] as Map<String, dynamic>,
        ),
        upcoming: HomeWidgetSection.fromJson(
          json[HomeWidgetKind.upcoming.key] as Map<String, dynamic>,
        ),
        search: HomeWidgetSection.fromJson(
          json[HomeWidgetKind.search.key] as Map<String, dynamic>,
        ),
      );

  @override
  List<Object?> get props => [upNext, upcoming, search];
}

/// Builds the content of the three home-screen widgets.
///
/// Pure: everything user-facing is pre-localized through [l10n] and the clock
/// is passed in, so the output is fully deterministic.
///
/// - "Up next": series in progress, non-paused first (each group sorted by
///   last activity, newest first), manual media skipped, capped at [maxRows].
/// - "Upcoming": the dated releases of [`filterReleases`] (seen and
///   >30-day-old TV releases hidden) through [`groupReleases`], in period
///   order (released → this week → this month → later, oldest first), capped
///   at [maxRows]; releases without a date are not shown.
HomeWidgetSnapshot buildHomeWidgetSnapshot({
  required List<InProgressItem> inProgress,
  required List<NotifiedItem> notified,
  required List<SeenItem> seen,
  required DateTime now,
  required AppLocalizations l10n,
  int maxRows = kHomeWidgetMaxRows,
}) {
  return HomeWidgetSnapshot(
    upNext: HomeWidgetSection(
      header: l10n.widgetUpNextTitle,
      empty: l10n.widgetUpNextEmpty,
      description: l10n.widgetUpNextDescription,
      items: _inProgressRows(inProgress, l10n, maxRows),
    ),
    upcoming: HomeWidgetSection(
      header: l10n.widgetUpcomingTitle,
      empty: l10n.upcomingNothingPlanned,
      description: l10n.widgetUpcomingDescription,
      items: _upcomingRows(notified, seen, now, l10n, maxRows),
    ),
    search: HomeWidgetSection(
      header: l10n.widgetSearchTitle,
      empty: '',
      // The search pill shows the Discover search hint.
      description: l10n.discoverSearchHintWithBooks,
      items: const [],
    ),
  );
}

List<HomeWidgetRow> _inProgressRows(
  List<InProgressItem> items,
  AppLocalizations l10n,
  int maxRows,
) {
  int byRecent(InProgressItem a, InProgressItem b) =>
      b.lastActivity.compareTo(a.lastActivity);

  // Manual media (negative ids) cannot be opened from a widget: skip them.
  final real = [
    for (final item in items)
      if (item.tmdbId >= 0) item,
  ];
  final active = [
    for (final item in real)
      if (!item.paused) item,
  ]..sort(byRecent);
  final paused = [
    for (final item in real)
      if (item.paused) item,
  ]..sort(byRecent);

  return [
    for (final item in [...active, ...paused].take(maxRows))
      HomeWidgetRow(
        tmdbId: item.tmdbId,
        type: item.next.type,
        title: titleOrUnknown(item.title, l10n),
        subtitle: l10n.homeEpisodeCode(item.seasonNumber, item.episodeNumber),
        progress: item.progress,
        posterPath: item.posterPath,
      ),
  ];
}

List<HomeWidgetRow> _upcomingRows(
  List<NotifiedItem> notified,
  List<SeenItem> seen,
  DateTime now,
  AppLocalizations l10n,
  int maxRows,
) {
  // Same rules as "Upcoming" on Home: hidden when already seen, or a TV
  // release aired more than 30 days ago; only dated releases are listed.
  final visible = filterReleases(
    items: notified,
    seenItems: seen,
    now: now,
  ).visible;
  final groups = groupReleases(visible, now: now);

  final rows = <HomeWidgetRow>[];
  for (final item in groups.dated) {
    if (rows.length >= maxRows) break;
    final released =
        releasePeriodOf(item.releaseDate!, now) == ReleasePeriod.released;
    rows.add(
      HomeWidgetRow(
        tmdbId: item.tmdbId,
        type: item.type,
        title: item.title,
        subtitle: released
            ? _releasedSubtitle(item, l10n)
            : _releaseSubtitle(item, l10n),
        // Already-released rows show the group label instead of a date.
        date: released ? null : _widgetDateLabel(l10n, item.releaseDate!),
        posterPath: item.posterPath,
      ),
    );
  }
  return rows;
}

String _releaseSubtitle(NotifiedItem item, AppLocalizations l10n) {
  final episode = _episodeCode(item, l10n);
  if (episode != null) return episode;
  return item.type == MediaType.tv ? l10n.mediaKindSeries : l10n.mediaKindMovie;
}

/// Subtitle of an already-released row: the episode label for an aired TV
/// episode, the shared "Already released" label for anything else.
String _releasedSubtitle(NotifiedItem item, AppLocalizations l10n) {
  final episode = _episodeCode(item, l10n);
  if (episode != null) return l10n.widgetReleasedEpisode(episode);
  return l10n.upcomingGroupReleased;
}

/// Localized episode code of [item] when it is a TV episode with season and
/// episode numbers, `null` otherwise.
String? _episodeCode(NotifiedItem item, AppLocalizations l10n) {
  final season = item.seasonNumber;
  final episode = item.episodeNumber;
  if (item.type == MediaType.tv && season != null && episode != null) {
    return l10n.homeEpisodeCode(season, episode);
  }
  return null;
}

/// Absolute, localized date, e.g. "Wed, Nov 4" / "mer. 4 nov.".
///
/// Widgets have a small font and no room for long relative phrases, so the
/// release date is always absolute. Falls back to English when the locale
/// data is not loaded (e.g. a background isolate).
String _widgetDateLabel(AppLocalizations l10n, DateTime date) {
  try {
    return DateFormat.MMMEd(l10n.localeName).format(date.toLocal());
  } catch (_) {
    return DateFormat.MMMEd('en_US').format(date.toLocal());
  }
}
