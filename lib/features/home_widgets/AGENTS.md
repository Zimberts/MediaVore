# home_widgets/ — conventions

Android home-screen widgets ("Up next", "Upcoming", "Search"), pushed through the
`home_widget` plugin. This feature prepares the JSON payloads **and** handles the
tap routes that open the app (`presentation/launch`); the widgets themselves are
Kotlin/Glance on the Android side (later passes).

## Key files

- `data/home_widget_snapshot.dart` — `HomeWidgetSnapshot` (+ `HomeWidgetSection`,
  `HomeWidgetRow`, `HomeWidgetKind`) and the pure `buildHomeWidgetSnapshot`:
  reuses `filterReleases` / `groupReleases` and pre-localizes every string.
- `data/home_widget_gateway.dart` — `HomeWidgetGateway` interface and
  `HomeWidgetPluginGateway` (`home_widget` plugin; no-op off Android).
- `data/widget_poster_resolver.dart` — poster path → local file
  (`WidgetPosterResolver` + `PosterCacheResolver` via `AppImageCacheManager`).
- `data/home_widget_sync_service.dart` — `HomeWidgetSyncService`: rebuilds the three
  widgets, resilient and coalescing.
- `presentation/launch/widget_launch_route.dart` — `WidgetLaunchRoute` + `parse`:
  maps the `mediavore://widget/<route>` URIs the widgets open the app with to typed
  routes (media / home / upcoming / search), ignoring anything else.

## Launch and sync wiring (MainPage, background task)

- Tap handling lives in `_MainPageState` (`lib/features/search/presentation/pages/
  main_page.dart`): `HomeWidget.widgetClicked` stream + one post-frame read of
  `HomeWidget.initiallyLaunchedFromHomeWidget()`, both routed through
  `WidgetLaunchRoute.parse` → `_handleWidgetLaunch`. Unknown/malformed URIs open the
  app normally; launches received during first-run onboarding are replayed after it.
  `_handleLink` stays share-strict: only `mediavore://share` / `/share` deep links
  import a list.
- Search launch = Discover tab + `SearchProvider.requestSearchFocus()` (broadcast
  stream the Discover page listens to → `_onDiscoverReselected`).
- Foreground sync: a ~2 s debounced `SearchProvider` listener (compared data
  change signatures avoid no-op pushes) + a final push on
  `AppLifecycleState.paused`; nothing before the first frame, no-op when
  `locator` has no `HomeWidgetSyncService` (bare widget tests).
- Background sync: `background_task_service.dart` calls `HomeWidgetSyncService.sync()`
  at the end of the daily task and on the no-TMDB-credential path, so widgets always
  get the best local data.

## Gotchas

- The widgets are Android-only: `HomeWidgetPluginGateway` is a no-op elsewhere, and
  the plugin calls are always made from a `try` in the sync service (never throws).
- One JSON payload per widget under a shared-preferences key (`HomeWidgetKind.key`):
  `{header, empty, description, items, updatedAt}`; rows are
  `{tmdbId, type, title, subtitle, date?, progress?, posterFile?}`. Kotlin parses
  them; keep the shape additive.
- Reuse `homeEpisodeCode` for episode labels and `upcomingGroupReleased` for
  "Already released"; never invent parallel keys.
- Poster files come from `AppImageCacheManager` (w185); an uncached poster is
  fetched on demand during sync, and a failure just drops the poster.
- Manual media (negative `tmdbId`) is skipped: the widgets can only open real TMDB
  titles.

Parent: [`lib/AGENTS.md`](../../AGENTS.md) · Root: [`AGENTS.md`](../../../AGENTS.md)
