// Device integration test entry point (#473): replays the shared app
// journeys against real Android plugins (native Isar, path_provider,
// secure storage) while keeping TMDB and background sync mocked.
import 'package:integration_test/integration_test.dart';

import '../test/app/journeys/discover_add_test.dart';
import '../test/app/journeys/export_import_test.dart';
import '../test/app/journeys/first_launch_test.dart';
import '../test/app/journeys/lists_test.dart';
import '../test/app/journeys/movie_seen_test.dart';
import '../test/app/journeys/offline_errors_test.dart';
import '../test/app/journeys/series_test.dart';
import '../test/app/journeys/swipe_test.dart';
import '../test/app/journeys/together_test.dart';
import '../test/helpers/embedded_fixtures.dart';
import '../test/helpers/fixture_reader.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerTestFixtures(
    text: embeddedTextFixtures,
    binaryBase64: embeddedBinaryFixturesBase64,
  );

  registerFirstLaunchJourney();
  registerDiscoverAddJourney();
  registerMovieSeenJourney();
  registerSeriesJourney();
  registerSwipeJourney();
  registerListsJourney();
  registerExportImportJourney();
  registerTogetherJourney();
  registerOfflineErrorsJourney();
}
