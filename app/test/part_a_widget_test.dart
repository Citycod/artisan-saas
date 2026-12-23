import 'package:artisan_quote/main.dart';
import 'package:artisan_quote/screens/home_screen.dart';
import 'package:artisan_quote/screens/onboarding_screen.dart';
import 'package:artisan_quote/theme/app_theme.dart';
import 'package:artisan_quote/theme/app_colors.dart';
import 'package:artisan_quote/widgets/app_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('first launch can skip the story', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var saved = false;
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: false,
        saveOnboarding: () async {
          saved = true;
        },
      ),
    );
    expect(find.text('Talk your job.'), findsOneWidget);
    await tester.ensureVisible(find.text('Start'));
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('Your work fine.'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    expect(saved, isTrue);
    expect(find.text('Talk the job'), findsOneWidget);
  });

  testWidgets('returning launch goes straight to Home without stories', (
    tester,
  ) async {
    await tester.pumpWidget(
      ArtisanQuoteApp(onboarded: true, saveOnboarding: () async {}),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('Talk the job'), findsOneWidget);
    expect(find.text('Your work fine.'), findsNothing);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('all three bundled story photos load', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    for (var index = 0; index < 3; index++) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: StoryScreen(index: index, onNext: () {}, onSkip: () {}),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Story $index failed');
    }
  });

  testWidgets('Story 3 receipt and total fit at 390×844 without scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: StoryScreen(index: 2, onNext: () {}, onSkip: () {}),
      ),
    );
    final scroll = find.byType(SingleChildScrollView);
    final total = find.text('₦5,000,000');
    expect(find.text('Cabinets, wood'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(total, findsOneWidget);
    expect(
      tester.getTopLeft(total).dy,
      greaterThan(tester.getTopLeft(scroll).dy),
    );
    expect(
      tester.getBottomLeft(total).dy,
      lessThanOrEqualTo(tester.getBottomLeft(scroll).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final state in HomeVisualState.values) {
    testWidgets('Home $state renders', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: HomeScreen(initialState: state),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final title = switch (state) {
        HomeVisualState.idle => 'Talk the job',
        HomeVisualState.listening => 'I dey hear you…',
        HomeVisualState.recorded => 'You wan send am?',
        HomeVisualState.printed => 'E don ready. Check am.',
      };
      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Home preview moves through four states', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
    );
    await tester.tap(find.text('Tap to talk'));
    await tester.pump();
    expect(find.text('I dey hear you…'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(find.text('You wan send am?'), findsOneWidget);
    await tester.tap(find.text('Send am'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('E don ready. Check am.'), findsOneWidget);
    expect(find.text('Example quote'), findsOneWidget);
  });

  testWidgets('360×640 at 1.3× text has no overflow on every Part A screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    Widget smallScreen(Widget screen) => MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: screen,
    );

    await tester.pumpWidget(smallScreen(SplashScreen(onStart: () {})));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull, reason: 'Splash overflowed');
    await tester.ensureVisible(find.text('Start'));
    await tester.pump();
    expect(
      tester.takeException(),
      isNull,
      reason: 'Splash after scroll overflowed',
    );

    for (var index = 0; index < 3; index++) {
      await tester.pumpWidget(
        smallScreen(
          StoryScreen(
            key: ValueKey(index),
            index: index,
            onNext: () {},
            onSkip: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: 'Story $index overflowed');
      if (index == 2) {
        await tester.ensureVisible(find.text('₦5,000,000'));
        await tester.pump();
        expect(
          tester.getBottomLeft(find.text('₦5,000,000')).dy,
          lessThanOrEqualTo(
            tester.getBottomLeft(find.byType(SingleChildScrollView)).dy,
          ),
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Story 3 receipt clipped after scrolling',
        );
      }
    }

    for (final state in HomeVisualState.values) {
      await tester.pumpWidget(
        smallScreen(HomeScreen(key: ValueKey(state), initialState: state)),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull, reason: '$state overflowed');
      if (state == HomeVisualState.idle) {
        for (final label in ['Snap', 'Type', 'Screenshot']) {
          final text = tester.widget<Text>(find.text(label));
          expect(text.overflow, isNot(TextOverflow.ellipsis));
          expect(tester.getSize(find.text(label)).width, greaterThan(0));
        }
      }
    }
  });

  testWidgets('Home quote sheet fills width and See all responds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
    );
    final sheet = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).color == AppColors.mint,
    );
    expect(sheet, findsOneWidget);
    expect(tester.getSize(sheet).width, 390);
    expect(find.text('Mrs Adeyemi'), findsOneWidget);
    expect(find.text('Mr Okafor · Wardrobe'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    await tester.tap(find.text('See all'));
    await tester.pump();
    expect(find.textContaining('coming'), findsOneWidget);
  });

  testWidgets('Android Back returns to the previous story', (tester) async {
    await tester.pumpWidget(
      ArtisanQuoteApp(onboarded: false, saveOnboarding: () async {}),
    );
    await tester.ensureVisible(find.text('Start'));
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Talk am, we go write am.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Your work fine.'), findsOneWidget);
  });

  testWidgets('story waveform obeys reduced motion', (tester) async {
    Widget host(bool reduced) => MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: StoryScreen(index: 1, onNext: () {}, onSkip: () {}),
    );
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(host(true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('recording preview bars move and obey reduced motion', (
    tester,
  ) async {
    Widget host(bool reduced) => MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: const HomeScreen(initialState: HomeVisualState.listening),
    );
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(host(true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('outline button has dark text on light surface', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppButton(
            label: 'Read',
            style: AppButtonStyle.outlineLight,
            onPressed: () {},
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Read'));
    expect(text.style!.color, AppColors.deep);
  });

  testWidgets('reduced motion and hidden screen stop idle motion', (
    tester,
  ) async {
    Widget orbHost({required bool reduceMotion, required bool visible}) =>
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: TickerMode(enabled: visible, child: child!),
          ),
          home: const HomeScreen(),
        );

    await tester.pumpWidget(orbHost(reduceMotion: false, visible: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(orbHost(reduceMotion: true, visible: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(orbHost(reduceMotion: false, visible: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(orbHost(reduceMotion: false, visible: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('receipt print finishes immediately with reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const HomeScreen(initialState: HomeVisualState.printed),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('₦5,000,000'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('splash greeting pauses for reduced motion and app pause', (
    tester,
  ) async {
    Widget splashHost(bool reduceMotion) => MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: SplashScreen(onStart: () {}),
    );
    String greeting() =>
        tester.widget<Text>(find.byKey(const Key('splash_greeting'))).data!;

    await tester.pumpWidget(splashHost(false));
    final first = greeting();
    await tester.pump(const Duration(seconds: 2));
    expect(greeting(), isNot(first));

    await tester.pumpWidget(splashHost(true));
    final stopped = greeting();
    await tester.pump(const Duration(seconds: 4));
    expect(greeting(), stopped);

    await tester.pumpWidget(splashHost(false));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final paused = greeting();
    await tester.pump(const Duration(seconds: 4));
    expect(greeting(), paused);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 2));
    expect(greeting(), isNot(paused));
  });

  testWidgets('listening preview has no language button or live words', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const HomeScreen(initialState: HomeVisualState.listening),
      ),
    );
    expect(find.text('Pidgin'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    expect(
      find.text('Design preview · no recording or quote saved'),
      findsOneWidget,
    );
  });
}
