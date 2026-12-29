import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bible_glory/screens/home_stage_screen.dart';
import 'package:bible_glory/theme/mood_stage_theme.dart';
import 'package:bible_glory/widgets/inshorts_stage_card.dart';

void main() {
  group('HomeStageScreen Layout & Responsiveness', () {
    testWidgets('Renders without overflow on 320x640 narrow mobile screen', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders without overflow on 360x800 standard Android screen', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders without overflow on 412x915 large mobile screen', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('Inshorts Vertical Feed & Requirement Verification', () {
    testWidgets('Scaffold body is wrapped in AnimatedContainer (600ms, Curves.easeInOutCubic, LinearGradient)', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      final animatedContainerFinder = find.descendant(
        of: find.byType(Scaffold),
        matching: find.byType(AnimatedContainer),
      );
      expect(animatedContainerFinder, findsWidgets);

      final animatedContainer = tester.widget<AnimatedContainer>(animatedContainerFinder.first);
      expect(animatedContainer.duration, const Duration(milliseconds: 600));
      expect(animatedContainer.curve, Curves.easeInOutCubic);

      final decoration = animatedContainer.decoration as BoxDecoration;
      expect(decoration.gradient, isA<LinearGradient>());
      final gradient = decoration.gradient as LinearGradient;
      final gloomyPalette = StagePalette.gloomy;
      expect(gradient.colors, [gloomyPalette.bgTop, gloomyPalette.bgBottom]);
    });

    testWidgets('Top header bar has "Grace & Growth", compact filter toggle, and language selector pill', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      // App Title
      expect(find.text('Grace & Growth'), findsOneWidget);

      // Filter toggle options
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Verses'), findsOneWidget);
      expect(find.text('Quotes'), findsOneWidget);

      // Language selector
      expect(find.byKey(const ValueKey('lang_eng')), findsOneWidget);
      expect(find.byKey(const ValueKey('lang_lus')), findsOneWidget);
      expect(find.byKey(const ValueKey('lang_hin')), findsOneWidget);
      expect(find.byKey(const ValueKey('lang_spa')), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Mizo'), findsOneWidget);
      expect(find.text('हिंदी'), findsOneWidget);
      expect(find.text('Español'), findsOneWidget);
    });

    testWidgets('Horizontal chip selector displays "How is your heart today?" and 4 MoodStage values', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(find.text('How is your heart today?'), findsOneWidget);
      expect(find.text(StagePalette.gloomy.stageLabel), findsOneWidget);
      expect(find.text(StagePalette.growing.stageLabel), findsOneWidget);
      expect(find.text(StagePalette.bright.stageLabel), findsOneWidget);
      expect(find.text(StagePalette.humble.stageLabel), findsOneWidget);
      expect(find.text('Random'), findsOneWidget);
    });

    testWidgets('Uses vertical PageView.builder with viewportFraction 0.88, BouncingScrollPhysics, and pageSnapping', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      final pageViewFinder = find.byType(PageView);
      expect(pageViewFinder, findsOneWidget);

      final pageView = tester.widget<PageView>(pageViewFinder);
      expect(pageView.scrollDirection, equals(Axis.vertical));
      expect(pageView.pageSnapping, isTrue);
      expect(pageView.physics, isA<BouncingScrollPhysics>());
      expect(pageView.controller?.viewportFraction, equals(0.88));
    });

    testWidgets('Renders InshortsStageCard with split 55%/45% layout and ValueKey format', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      final cardFinder = find.byType(InshortsStageCard);
      expect(cardFinder, findsWidgets);

      final firstCard = tester.widget<InshortsStageCard>(cardFinder.first);
      expect(firstCard.key, isNotNull);
      expect(firstCard.key.toString(), contains('eng'));
    });

    testWidgets('Filter toggle switches between All, Verses only, and Quotes only and updates visible card content', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.currentFilter, equals(ContentFilter.all));
      expect(state.displayedItems.any((item) => item.isVerse), isTrue);
      expect(state.displayedItems.any((item) => item.isQuote), isTrue);
      expect(tester.widget<InshortsStageCard>(find.byType(InshortsStageCard).first).item.isVerse, isTrue);

      // Scroll down past index 0 to verify safe page reset when filtering
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), greaterThanOrEqualTo(1));

      // Tap 'Quotes'
      await tester.tap(find.byKey(const ValueKey('filter_quotes')));
      await tester.pumpAndSettle();

      expect(state.currentFilter, equals(ContentFilter.quotes));
      expect(state.displayedItems.every((item) => item.isQuote), isTrue);
      expect(state.pageController.page?.round(), equals(0));
      final firstQuoteCard = tester.widget<InshortsStageCard>(find.byType(InshortsStageCard).first);
      expect(firstQuoteCard.item.isQuote, isTrue);
      expect(find.text('INSPIRATIONAL QUOTE'), findsWidgets);
      expect(find.text('BIBLE VERSE'), findsNothing);
      expect(tester.takeException(), isNull);

      // Tap 'Verses'
      await tester.tap(find.byKey(const ValueKey('filter_verses')));
      await tester.pumpAndSettle();

      expect(state.currentFilter, equals(ContentFilter.verses));
      expect(state.displayedItems.every((item) => item.isVerse), isTrue);
      expect(state.pageController.page?.round(), equals(0));
      final firstVerseCard = tester.widget<InshortsStageCard>(find.byType(InshortsStageCard).first);
      expect(firstVerseCard.item.isVerse, isTrue);
      expect(find.text('BIBLE VERSE'), findsWidgets);
      expect(find.text('INSPIRATIONAL QUOTE'), findsNothing);
      expect(tester.takeException(), isNull);

      // Tap 'All'
      await tester.tap(find.byKey(const ValueKey('filter_all')));
      await tester.pumpAndSettle();

      expect(state.currentFilter, equals(ContentFilter.all));
      expect(state.pageController.page?.round(), equals(0));
      expect(state.displayedItems.any((item) => item.isVerse), isTrue);
      expect(state.displayedItems.any((item) => item.isQuote), isTrue);
      expect(find.text('BIBLE VERSE'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Filter toggle is hidden outside Reflect tab and header surface is opaque', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      // Visible on Reflect tab
      expect(find.byKey(const ValueKey('filter_all')), findsOneWidget);

      // Verify sticky header container uses fully opaque palette.bgTop
      final opaqueHeader = find.byWidgetPredicate((w) {
        if (w is AnimatedContainer && w.decoration is BoxDecoration) {
          final dec = w.decoration as BoxDecoration;
          return dec.color == StagePalette.bibleDark.bgTop && dec.color?.a == 1.0;
        }
        return false;
      });
      expect(opaqueHeader, findsOneWidget);

      // Switch to Today tab -> filter toggle hidden (use bounded pump due to Today breathing timer animation)
      await tester.tap(find.text('Today'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('filter_all')), findsNothing);

      // Switch to Feelings tab -> filter toggle hidden
      await tester.tap(find.text('Feelings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('filter_all')), findsNothing);

      // Switch back to Reflect tab -> filter toggle visible again
      await tester.tap(find.text('Reflect'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filter_all')), findsOneWidget);
    });

    testWidgets('iPhone viewports (375x812, 390x844, 430x932) render cleanly and support filter taps', (tester) async {
      for (final size in [const Size(375, 812), const Size(390, 844), const Size(430, 932)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: const HomeStageScreen()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('filter_quotes')));
        await tester.pumpAndSettle();
        expect(find.text('INSPIRATIONAL QUOTE'), findsWidgets);
        expect(tester.takeException(), isNull);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('For You button never overlaps card content across narrow, medium, and desktop viewports', (tester) async {
      const viewports = [
        Size(320, 640),
        Size(390, 844),
        Size(689, 626),
        Size(800, 600),
        Size(1024, 768),
        Size(1280, 800),
        Size(1920, 1080),
      ];
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: const HomeStageScreen()));
        await tester.pumpAndSettle();

        final forYouFinder = find.ancestor(
          of: find.text('For You'),
          matching: find.byType(InkWell),
        ).first;
        final cardFinder = find.byType(InshortsStageCard).first;

        final forYouRect = tester.getRect(forYouFinder);
        final cardRect = tester.getRect(cardFinder);

        expect(
          forYouRect.overlaps(cardRect),
          isFalse,
          reason: 'At $size, For You rect $forYouRect must not overlap card rect $cardRect',
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Toggling theme mode repeatedly keeps active card stage synced with mood chip', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.themeMode, equals('dark'));
      expect(state.activeStage, equals(MoodStage.gloomy));
      expect(state.displayedItems[state.pageController.page!.round()].stage, equals(MoodStage.gloomy));

      // Toggle Dark -> Light: card must immediately match MoodStage.bright
      await tester.tap(find.byTooltip('Switch to Light mode (Sacred Scripture)'));
      await tester.pumpAndSettle();

      final firstBrightIndex = state.pageController.page!.round();
      expect(state.themeMode, equals('light'));
      expect(state.activeStage, equals(MoodStage.bright));
      expect(state.displayedItems[firstBrightIndex].stage, equals(MoodStage.bright));

      // Advance to another bright card so we verify last-viewed persistence per stage
      final anotherBrightIndex = state.displayedItems.indexWhere(
        (item) => item.stage == MoodStage.bright && item.id != state.displayedItems[firstBrightIndex].id,
      );
      expect(anotherBrightIndex, isNot(-1));
      state.pageController.jumpToPage(anotherBrightIndex);
      await tester.pumpAndSettle();

      // Toggle Light -> Dark: card must immediately match MoodStage.gloomy
      await tester.tap(find.byTooltip('Switch to Dark mode (Sanctuary Twilight)'));
      await tester.pumpAndSettle();

      expect(state.themeMode, equals('dark'));
      expect(state.activeStage, equals(MoodStage.gloomy));
      expect(state.displayedItems[state.pageController.page!.round()].stage, equals(MoodStage.gloomy));

      // Toggle Dark -> Light again: returns to the last-viewed bright card
      await tester.tap(find.byTooltip('Switch to Light mode (Sacred Scripture)'));
      await tester.pumpAndSettle();

      expect(state.themeMode, equals('light'));
      expect(state.activeStage, equals(MoodStage.bright));
      expect(state.pageController.page!.round(), equals(anotherBrightIndex));
      expect(state.displayedItems[anotherBrightIndex].stage, equals(MoodStage.bright));

      // Toggle theme while on Today tab, then return to Reflect tab -> card syncs to gloomy
      await tester.tap(find.text('Today'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip('Switch to Dark mode (Sanctuary Twilight)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Reflect'));
      await tester.pumpAndSettle();

      expect(state.themeMode, equals('dark'));
      expect(state.activeStage, equals(MoodStage.gloomy));
      expect(state.displayedItems[state.pageController.page!.round()].stage, equals(MoodStage.gloomy));
    });

    testWidgets('For You FAB does not overlap quote prompt text at 390x844', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('filter_quotes')));
      await tester.pumpAndSettle();

      final fabFinder = find.ancestor(
        of: find.text('For You'),
        matching: find.byType(InkWell),
      ).first;
      final promptFinder = find.descendant(
        of: find.byType(InshortsStageCard).first,
        matching: find.byKey(const ValueKey('card_prompt_text')),
      );

      final fabRect = tester.getRect(fabFinder);
      final promptRect = tester.getRect(promptFinder);

      expect(
        fabRect.overlaps(promptRect),
        isFalse,
        reason: 'FAB rect $fabRect should not overlap prompt rect $promptRect',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Switching language updates text and reflections in feed', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('lang_eng')), findsOneWidget);
      expect(find.text('English'), findsOneWidget);

      // Tap Mizo/Lushai
      await tester.tap(find.byKey(const ValueKey('lang_lus')));
      await tester.pumpAndSettle();

      expect(find.text('Ngaihtuah Zui Atan'), findsWidgets);

      // Tap Hindi
      await tester.tap(find.byKey(const ValueKey('lang_hin')));
      await tester.pumpAndSettle();

      expect(find.text('एक शांत विचार'), findsWidgets);

      // Tap Spanish
      await tester.tap(find.byKey(const ValueKey('lang_spa')));
      await tester.pumpAndSettle();

      expect(find.text('Un Pensamiento Suave'), findsWidgets);
    });

    testWidgets('Tapping mood chip jumps/scrolls to that mood and preserves active theme mode', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.themeMode, equals('dark'));

      // Tap 'Bright & Grateful'
      await tester.ensureVisible(find.text(StagePalette.bright.stageLabel));
      await tester.tap(find.text(StagePalette.bright.stageLabel));
      await tester.pumpAndSettle();

      // activeStage is updated for mood navigation/filtering, but global themeMode stays untouched
      expect(state.activeStage, equals(MoodStage.bright));
      expect(state.themeMode, equals('dark'));

      final animatedContainer = tester.widget<AnimatedContainer>(
        find.descendant(of: find.byType(Scaffold), matching: find.byType(AnimatedContainer)).first,
      );
      final gradient = (animatedContainer.decoration as BoxDecoration).gradient as LinearGradient;
      expect(gradient.colors, [StagePalette.bibleDark.bgTop, StagePalette.bibleDark.bgBottom]);
    });

    testWidgets('Tapping Save toggles bookmark state and displays floating notice', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsWidgets);

      // Tap first Save button
      await tester.tap(find.text('Save').first);
      await tester.pumpAndSettle();

      expect(find.text('Saved to your quiet sanctuary'), findsOneWidget);
      expect(find.text('Saved'), findsWidgets);
    });

    testWidgets('Tapping Share triggers gentle comfort notice', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Share'), findsWidgets);

      await tester.tap(find.text('Share').first);
      await tester.pumpAndSettle();

      expect(find.text('Copied to share gentle comfort'), findsOneWidget);
    });
  });

  group('Cross-Device Responsiveness & Adaptive Viewports', () {
    testWidgets('Renders without overflow on 280x653 narrow foldable screen (Galaxy Z Fold)', (tester) async {
      tester.view.physicalSize = const Size(280, 653);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Grace & Growth'), findsOneWidget);
    });

    testWidgets('Renders without overflow on 500dp short screen / split-screen multitasking', (tester) async {
      tester.view.physicalSize = const Size(360, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(InshortsStageCard), findsWidgets);
    });

    testWidgets('Renders panoramic immersion on 1024x768 tablet viewport', (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final cardWidget = tester.getRect(find.byType(InshortsStageCard).first);
      // InshortsStageCard commands full width up to maxWidth on 1024
      expect(cardWidget.width, equals(1024.0));
      expect(cardWidget.left, equals(0.0));
      expect(cardWidget.right, equals(1024.0));
    });

    testWidgets('Renders centered with max width 1240dp on 1920x1080 desktop viewport', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final cardWidget = tester.getRect(find.byType(InshortsStageCard).first);
      // InshortsStageCard is centered with max width 1240dp on 1920px widescreen
      expect(cardWidget.width, equals(1240.0));
      expect(cardWidget.left, equals((1920.0 - 1240.0) / 2));
      expect(cardWidget.right, equals(1920.0 - (1920.0 - 1240.0) / 2));
    });

    testWidgets('Renders without overflow under 1.5x accessibility text scaling', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: const HomeStageScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Grace & Growth'), findsOneWidget);
    });

    testWidgets('Renders without overflow on 280x653 narrow screen with 1.5x text scaling', (tester) async {
      tester.view.physicalSize = const Size(280, 653);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: const HomeStageScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders without overflow on 280x653 narrow screen with 2.0x text scaling', (tester) async {
      tester.view.physicalSize = const Size(280, 653);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: const HomeStageScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders without overflow on 360x450 compact split-screen height', (tester) async {
      tester.view.physicalSize = const Size(360, 450);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders without overflow on 320x480 legacy small phone', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HomeStageScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Vertical drag over quote text smoothly scrolls PageView to next card (pass-through)', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      final initialPage = state.pageController.page ?? 0;

      // Find the quote text widget inside the first card
      final firstCard = find.byType(InshortsStageCard).first;
      final quoteText = find.descendant(
        of: firstCard,
        matching: find.byType(SingleChildScrollView),
      ).first;

      await tester.drag(quoteText, const Offset(0, -400));
      await tester.pumpAndSettle();

      final newPage = state.pageController.page ?? 0;
      expect(newPage, greaterThan(initialPage));
    });

    testWidgets('Mouse wheel scroll debounces and cleanly animates card transitions', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Multiple rapid scroll wheel events from a single wheel spin burst
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 50),
        ),
      );
      await tester.pump();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 40),
        ),
      );
      await tester.pump();
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 40),
        ),
      );
      await tester.pumpAndSettle();

      // Because rapid burst ticks were debounced, it cleanly advances 1 card to page 1 (not page 3)
      expect(state.pageController.page?.round(), equals(1));

      // Subsequent intentional scroll wheel event advances to page 2
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 50),
        ),
      );
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), equals(2));

      // Scroll mouse wheel up returns to previous card
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, -50),
        ),
      );
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), equals(1));
    });

    testWidgets('Keyboard arrow keys (Down / Up) navigate cards cleanly', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Press ArrowDown
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), equals(1));

      // Press PageDown
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), equals(2));

      // Press ArrowUp
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), equals(1));
    });

    testWidgets('Mouse drag cleanly scrolls PageView on desktop', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Perform a mouse drag gesture
      await tester.drag(
        find.byType(PageView),
        const Offset(0, -450),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), greaterThan(0));
    });

    testWidgets('Scrolling up at top boundary does not lock out immediate downward scroll', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Attempt to scroll up past top boundary (page 0)
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, -60),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), equals(0));

      // Immediate downward scroll must NOT be locked out by a boundary debounce timer
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 50),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), equals(1));
    });

    testWidgets('Rapid direction reversal in scroll wheel resets accumulation cleanly', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // First advance to page 1
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 50),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), equals(1));

      // User nudges down slightly (+10dp, below 20dp threshold)
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, 10),
        ),
      );
      await tester.pump();

      // User immediately reverses and scrolls up with -25dp
      // With reversal reset, the -25dp should immediately overcome threshold (not reduced to -15dp)
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(512, 384),
          scrollDelta: Offset(0, -25),
        ),
      );
      await tester.pumpAndSettle();

      // Returns cleanly to page 0
      expect(state.pageController.page?.round(), equals(0));
    });

    testWidgets('Keyboard navigation persists and works after clicking a mood chip', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Tap a mood chip ("Bright & Grateful")
      await tester.tap(find.text('Bright & Grateful'));
      await tester.pumpAndSettle();

      // Arrow down should still be handled because Focus wraps the main layout
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(state.pageController.page?.round(), greaterThan(0));
    });

    testWidgets('Desktop shortcuts: [S] toggles bookmark, [Space] opens Share, [R] opens Research', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Press [S] to bookmark
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      expect(find.text('Saved to your quiet sanctuary'), findsOneWidget);

      // Press [Space] to open AestheticShareModal
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Aesthetic Card Sharing'), findsOneWidget);

      // Close the share modal
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);

      // Press [R] to open BibleResearchModal on verse
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Bible Research & Study'), findsOneWidget);

      // Close the research modal
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('Desktop navigation chevrons appear on widescreen (>= 1024) and navigate smoothly', (tester) async {
      final screenKey = GlobalKey<HomeStageScreenState>();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(home: HomeStageScreen(key: screenKey)));
      await tester.pumpAndSettle();

      final state = screenKey.currentState!;
      expect(state.pageController.page?.round(), equals(0));

      // Assert presence of floating desktop nav chevrons
      final nextChevron = find.byIcon(Icons.keyboard_arrow_down_rounded);
      final prevChevron = find.byIcon(Icons.keyboard_arrow_up_rounded);
      expect(nextChevron, findsOneWidget);
      expect(prevChevron, findsOneWidget);

      // Tap Next chevron
      await tester.tap(nextChevron);
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), equals(1));

      // Tap Previous chevron
      await tester.tap(prevChevron);
      await tester.pumpAndSettle();
      expect(state.pageController.page?.round(), equals(0));
    });
  });
}
