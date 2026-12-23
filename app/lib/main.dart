import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/home_screen.dart';
import 'navigation/capture_route_observer.dart';
import 'screens/onboarding_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = SharedPreferencesAsync();
  final onboarded = await preferences.getBool('onboarding_complete') ?? false;
  runApp(
    ArtisanQuoteApp(
      onboarded: onboarded,
      saveOnboarding: () => preferences.setBool('onboarding_complete', true),
    ),
  );
}

enum _RouteStage { splash, story, home }

class ArtisanQuoteApp extends StatefulWidget {
  const ArtisanQuoteApp({
    super.key,
    required this.onboarded,
    required this.saveOnboarding,
  });

  final bool onboarded;
  final Future<void> Function() saveOnboarding;

  @override
  State<ArtisanQuoteApp> createState() => _ArtisanQuoteAppState();
}

class _ArtisanQuoteAppState extends State<ArtisanQuoteApp> {
  _RouteStage _stage = _RouteStage.splash;
  int _story = 0;

  @override
  void initState() {
    super.initState();
    if (widget.onboarded) {
      Future<void>.delayed(const Duration(milliseconds: 1100), () {
        if (mounted) setState(() => _stage = _RouteStage.home);
      });
    }
  }

  Future<void> _finishStory() async {
    await widget.saveOnboarding();
    if (mounted) setState(() => _stage = _RouteStage.home);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorObservers: [captureRouteObserver],
    title: 'Artisan Quote',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    home: switch (_stage) {
      _RouteStage.splash => SplashScreen(
        onStart: () => setState(
          () =>
              _stage = widget.onboarded ? _RouteStage.home : _RouteStage.story,
        ),
      ),
      _RouteStage.story => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          setState(() {
            if (_story > 0) {
              _story--;
            } else {
              _stage = _RouteStage.splash;
            }
          });
        },
        child: StoryScreen(
          index: _story,
          onSkip: _finishStory,
          onNext: () {
            if (_story == 2) {
              _finishStory();
            } else {
              setState(() => _story++);
            }
          },
        ),
      ),
      _RouteStage.home => const HomeScreen(),
    },
  );
}
