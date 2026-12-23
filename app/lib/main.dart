import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/capture_device.dart';
import 'data/draft_api.dart';
import 'data/shared_input.dart';
import 'screens/home_screen.dart';
import 'navigation/capture_route_observer.dart';
import 'screens/onboarding_screen.dart';
import 'screens/type_snap_screens.dart';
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
    this.shareInbox,
  });

  final bool onboarded;
  final Future<void> Function() saveOnboarding;
  final ShareInbox? shareInbox;

  @override
  State<ArtisanQuoteApp> createState() => _ArtisanQuoteAppState();
}

class _ArtisanQuoteAppState extends State<ArtisanQuoteApp> {
  _RouteStage _stage = _RouteStage.splash;
  int _story = 0;
  final _navigator = GlobalKey<NavigatorState>();
  late final ShareInbox _inbox = widget.shareInbox ?? ShareInbox();
  StreamSubscription<SharedInput>? _sharedSubscription;
  SharedInput? _pendingShared;
  HttpDraftGateway? _sharedGateway;
  PhoneCaptureDevice? _sharedDevice;

  @override
  void initState() {
    super.initState();
    _sharedSubscription = _inbox.events.listen(_acceptShared);
    unawaited(_inbox.start());
    if (widget.onboarded) {
      Future<void>.delayed(const Duration(milliseconds: 1100), () {
        if (mounted) {
          setState(() => _stage = _RouteStage.home);
          _deliverShared();
        }
      });
    }
  }

  @override
  void dispose() {
    _sharedSubscription?.cancel();
    if (widget.shareInbox == null) unawaited(_inbox.dispose());
    _sharedGateway?.dispose();
    _sharedDevice?.dispose();
    super.dispose();
  }

  void _acceptShared(SharedInput input) {
    _pendingShared = input;
    _deliverShared();
  }

  void _deliverShared() {
    if (_stage != _RouteStage.home || _pendingShared == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _stage != _RouteStage.home) return;
      final input = _pendingShared;
      if (input == null) return;
      _pendingShared = null;
      final navigator = _navigator.currentState;
      if (navigator == null) {
        _pendingShared = input;
        return;
      }
      if (input.error != null) {
        ScaffoldMessenger.of(navigator.context)
            .showSnackBar(SnackBar(content: Text(input.error!)));
        return;
      }
      final path = input.path!;
      final gateway = _sharedGateway ??= HttpDraftGateway();
      final device = _sharedDevice ??= PhoneCaptureDevice();
      final screen = input.kind == SharedKind.image
          ? SnapScreen(initialPath: path, gateway: gateway, device: device)
          : HomeScreen(
              initialState: HomeVisualState.recorded,
              initialRecordingPath: path,
              gateway: gateway,
              device: device,
            );
      navigator.push(MaterialPageRoute<void>(builder: (_) => screen)).then((_) {
        unawaited(
          File(path).delete().then<void>((_) {}, onError: (Object _) {}),
        );
      });
    });
  }

  Future<void> _finishStory() async {
    await widget.saveOnboarding();
    if (mounted) {
      setState(() => _stage = _RouteStage.home);
      _deliverShared();
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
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
