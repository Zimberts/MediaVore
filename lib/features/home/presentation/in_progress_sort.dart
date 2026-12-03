import 'package:mediavore/features/home/presentation/progress_entry.dart';

/// Orders offered on the "In progress" page.
enum InProgressSort {
  /// Most recent activity first.
  recent,

  /// Largest share done first; titles without a known progress come last.
  almostDone,

  /// By title, ignoring case.
  alphabetical,
}

/// [entries] in the order of [sort], as a new list. Ties keep the most
/// recent activity first, then kind and id, so the order is stable.
List<ProgressEntry> sortInProgress(
  Iterable<ProgressEntry> entries,
  InProgressSort sort,
) {
  int compare(ProgressEntry a, ProgressEntry b) {
    switch (sort) {
      case InProgressSort.recent:
        return compareByRecentActivity(a, b);
      case InProgressSort.almostDone:
        final byProgress = (b.progress ?? -1).compareTo(a.progress ?? -1);
        return byProgress != 0 ? byProgress : compareByRecentActivity(a, b);
      case InProgressSort.alphabetical:
        final byTitle = (a.title ?? '').toLowerCase().compareTo(
          (b.title ?? '').toLowerCase(),
        );
        return byTitle != 0 ? byTitle : compareByRecentActivity(a, b);
    }
  }

  return entries.toList()..sort(compare);
}
