import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/app_message.dart';
import 'package:mediavore/core/widgets/app_tap_target.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/features/library/presentation/providers/library_provider.dart';
import 'package:mediavore/features/media_details/presentation/widgets/watchlist_icon_button.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/mocks.dart';

void main() {
  late MockMediaRepository mockRepository;
  late LibraryProvider libraryProvider;

  const tMovie = MediaItem(
    id: 101,
    title: 'Inception',
    overview: 'Dream within a dream',
    releaseDate: '2010-07-16',
  );

  setUpAll(() {
    registerFallbackValue(tMovie);
    registerFallbackValue(MediaType.movie);
  });

  setUp(() {
    mockRepository = MockMediaRepository();
    when(
      () => mockRepository.getAllListNames(),
    ).thenAnswer((_) async => ['watchlist']);
    when(
      () => mockRepository.getListEntries(any()),
    ).thenAnswer((_) async => []);
    when(
      () => mockRepository.getListPreviews(any()),
    ).thenAnswer((_) async => []);
    when(
      () => mockRepository.getWatchlistEntries(),
    ).thenAnswer((_) async => []);
    when(() => mockRepository.getLikedEntries()).thenAnswer((_) async => []);
    when(() => mockRepository.addToList(any(), any())).thenAnswer((_) async {});
    when(
      () => mockRepository.removeFromList(any(), any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => mockRepository.toggleNotification(
        any(),
        autoNotify: any(named: 'autoNotify'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockRepository.isNotified(any(), any()),
    ).thenAnswer((_) async => false);

    libraryProvider = LibraryProvider(mockRepository);
  });

  tearDown(() {
    libraryProvider.dispose();
  });

  Widget buildWidget({bool onImage = false}) {
    return ChangeNotifierProvider<LibraryProvider>.value(
      value: libraryProvider,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: const DefaultLightPalette().toThemeData(),
        builder: (context, child) => AppMessageHost(child: child!),
        home: Scaffold(
          body: WatchlistIconButton(item: tMovie, onImage: onImage),
        ),
      ),
    );
  }

  /// The button in the same 48 dp target the posters give it, in [direction].
  Widget buildSized({
    bool onImage = false,
    double? iconSize,
    TextDirection direction = TextDirection.ltr,
  }) {
    return ChangeNotifierProvider<LibraryProvider>.value(
      value: libraryProvider,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: const DefaultLightPalette().toThemeData(),
        builder: (context, child) => AppMessageHost(child: child!),
        home: Scaffold(
          body: Directionality(
            textDirection: direction,
            child: SizedBox(
              width: kMinTapTarget,
              height: kMinTapTarget,
              child: WatchlistIconButton(
                item: tMovie,
                onImage: onImage,
                iconSize: iconSize,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The dark disc drawn on an image: the circle-decorated [Container].
  Finder disc() => find.byWidgetPredicate(
    (widget) =>
        widget is Container &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).shape == BoxShape.circle,
  );

  group('WatchlistIconButton', () {
    testWidgets(
      'shows bookmark border when not in watchlist and updates immediately on tap',
      (tester) async {
        await libraryProvider.init();
        final completer = Completer<void>();
        when(
          () => mockRepository.addToList(any(), any()),
        ).thenAnswer((_) => completer.future);

        await tester.pumpWidget(buildWidget());
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
        expect(find.byIcon(Icons.bookmark), findsNothing);

        await tester.tap(find.byType(WatchlistIconButton));
        await tester.pump();

        // Should flip to bookmark icon immediately before addToList completes
        expect(find.byIcon(Icons.bookmark), findsOneWidget);
        expect(find.byIcon(Icons.bookmark_border), findsNothing);

        completer.complete();
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.bookmark), findsOneWidget);
      },
    );

    testWidgets(
      'reverts to border and shows error toast when addToList throws',
      (tester) async {
        await libraryProvider.init();
        when(
          () => mockRepository.addToList(any(), any()),
        ).thenThrow(Exception('Isar write error'));

        await tester.pumpWidget(buildWidget());
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.bookmark_border), findsOneWidget);

        await tester.tap(find.byType(WatchlistIconButton));
        await tester.pumpAndSettle();

        // Reverts back to border
        expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
        expect(find.byIcon(Icons.bookmark), findsNothing);
        expect(find.byType(AppMessageHost), findsOneWidget);
      },
    );
  });

  group('layout on image', () {
    testWidgets(
      'sits the disc in the top end corner of a 48 dp target at the badge inset',
      (tester) async {
        await libraryProvider.init();
        await tester.pumpWidget(buildSized(onImage: true, iconSize: 18));
        await tester.pumpAndSettle();

        expect(disc(), findsOneWidget);
        final box = tester.getRect(
          find
              .ancestor(
                of: find.byType(WatchlistIconButton),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        final discRect = tester.getRect(disc());
        // 18 dp icon inside 5 dp of padding on each side.
        expect(
          discRect.size,
          const Size(
            MediaPosterCard.actionDiscExtent,
            MediaPosterCard.actionDiscExtent,
          ),
        );
        expect(
          discRect.top,
          closeTo(box.top + MediaPosterCard.badgeInset, 0.01),
        );
        expect(
          discRect.right,
          closeTo(box.right - MediaPosterCard.badgeInset, 0.01),
        );

        final button = tester.getRect(find.byType(IconButton));
        expect(button.size.width, greaterThanOrEqualTo(kMinTapTarget));
        expect(button.size.height, greaterThanOrEqualTo(kMinTapTarget));
      },
    );

    testWidgets('mirrors the disc to the top start corner in RTL', (
      tester,
    ) async {
      await libraryProvider.init();
      await tester.pumpWidget(
        buildSized(onImage: true, iconSize: 18, direction: TextDirection.rtl),
      );
      await tester.pumpAndSettle();

      final box = tester.getRect(
        find
            .ancestor(
              of: find.byType(WatchlistIconButton),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      final discRect = tester.getRect(disc());
      expect(
        discRect.left,
        closeTo(box.left + MediaPosterCard.badgeInset, 0.01),
      );
      expect(discRect.top, closeTo(box.top + MediaPosterCard.badgeInset, 0.01));
    });

    testWidgets('keeps the icon centered when not on an image', (tester) async {
      await libraryProvider.init();
      await tester.pumpWidget(buildSized(iconSize: 18));
      await tester.pumpAndSettle();

      final box = tester.getRect(
        find
            .ancestor(
              of: find.byType(WatchlistIconButton),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      final icon = tester.getRect(find.byIcon(Icons.bookmark_border));
      expect(icon.center.dx, closeTo(box.center.dx, 0.01));
      expect(icon.center.dy, closeTo(box.center.dy, 0.01));
    });
  });
}
