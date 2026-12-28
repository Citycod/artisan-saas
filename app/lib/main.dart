import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import 'data/capture_device.dart';
import 'data/app_version.dart';
import 'data/auth_api.dart';
import 'data/session_profile_model.dart';
import 'data/draft_api.dart';
import 'data/shared_input.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screens.dart';
import 'navigation/capture_route_observer.dart';
import 'screens/onboarding_screen.dart';
import 'screens/type_snap_screens.dart';
import 'theme/app_theme.dart';
import 'theme/app_colors.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = SharedPreferencesAsync();
  final onboarded = await preferences.getBool('onboarding_complete') ?? false;
  await AuthSessionStore.instance.load();
  runApp(
    ArtisanQuoteApp(
      onboarded: onboarded,
      saveOnboarding: () => preferences.setBool('onboarding_complete', true),
      requireAuth: true,
    ),
  );
}

enum _RouteStage { splash, story, auth, connection, home }

class ArtisanQuoteApp extends StatefulWidget {
  const ArtisanQuoteApp({
    super.key,
    required this.onboarded,
    required this.saveOnboarding,
    this.shareInbox,
    this.requireAuth = false,
    this.authGateway,
    this.versionGateway,
  });

  final bool onboarded;
  final Future<void> Function() saveOnboarding;
  final ShareInbox? shareInbox;
  final bool requireAuth;
  final AuthGateway? authGateway;
  final AppVersionGateway? versionGateway;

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
  late final AuthGateway _auth = widget.authGateway ?? HttpAuthGateway();
  late final AppVersionGateway _version =
      widget.versionGateway ?? HttpAppVersionGateway();
  late final SessionProfileModel _sessionProfile = SessionProfileModel(_auth);
  AuthStep _authStep = AuthStep.phone;
  bool _entering = false;

  @override
  void initState() {
    super.initState();
    _sharedSubscription = _inbox.events.listen(_acceptShared);
    unawaited(_inbox.start());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.requireAuth || widget.versionGateway != null)) {
        unawaited(_checkForUpdate());
      }
    });
    if (widget.onboarded) {
      Future<void>.delayed(const Duration(milliseconds: 1100), () {
        if (mounted && _stage == _RouteStage.splash) {
          unawaited(_enterAfterSplash());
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
    if (widget.authGateway == null && _auth is HttpAuthGateway) {
      _auth.dispose();
    }
    if (widget.versionGateway == null) _version.dispose();
    _sessionProfile.dispose();
    super.dispose();
  }

  void _acceptShared(SharedInput input) {
    _pendingShared = input;
    _deliverShared();
  }

  Future<void> _checkForUpdate() async {
    final notice = await _version.check();
    if (!mounted || notice == null) return;
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    await showDialog<void>(
      context: navigator.context,
      barrierDismissible: !notice.required,
      builder: (dialogContext) => PopScope(
        canPop: !notice.required,
        child: AlertDialog(
          backgroundColor: AppColors.paper,
          title: Text(
            'Update Artisan Quote',
            style: AppTheme.text(
              21,
              color: AppColors.ink,
              weight: FontWeight.w800,
            ),
          ),
          content: Text(
            notice.required
                ? 'Update to version ${notice.latestVersion} to continue.'
                : 'Version ${notice.latestVersion} is ready.',
            style: AppTheme.text(15, color: AppColors.ink),
          ),
          actions: [
            if (!notice.required)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Later'),
              ),
            FilledButton(
              onPressed: () async {
                try {
                  final opened = await _version.open(notice.apkUrl);
                  if (!opened && dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open update link'),
                      ),
                    );
                  } else if (opened &&
                      !notice.required &&
                      dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                } catch (_) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open update link'),
                      ),
                    );
                  }
                }
              },
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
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
              businessName:
                  _sessionProfile.profile?['business_name'] as String?,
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
      await _enterAfterSplash();
    }
  }

  Future<void> _enterAfterSplash() async {
    if (_entering) return;
    _entering = true;
    try {
      if (!widget.requireAuth) {
        setState(() => _stage = _RouteStage.home);
        _deliverShared();
        return;
      }
      if (AuthSessionStore.instance.token != null) {
        try {
          final profile = await _auth.profile();
          _sessionProfile.profile = profile;
          _sessionProfile.signedInNow();
          if (!mounted) return;
          if (profile['email_verified'] == true &&
              profile['has_password'] == false) {
            _authStep = AuthStep.passwordSetup;
            setState(() => _stage = _RouteStage.auth);
            return;
          }
          if (profile['business_name'] != null &&
              profile['trade'] != null &&
              profile['consented'] == true) {
            setState(() => _stage = _RouteStage.home);
            _deliverShared();
            return;
          }
          _authStep =
              profile['business_name'] != null && profile['trade'] != null
              ? AuthStep.privacy
              : AuthStep.business;
        } on AuthFailure catch (failure) {
          if (failure.requiresSignIn) {
            await AuthSessionStore.instance.clear();
          } else {
            if (mounted) setState(() => _stage = _RouteStage.connection);
            return;
          }
        } catch (_) {
          if (mounted) setState(() => _stage = _RouteStage.connection);
          return;
        }
      }
      if (mounted) setState(() => _stage = _RouteStage.auth);
    } finally {
      _entering = false;
    }
  }

  Future<void> _logout() async {
    try {
      await _auth.logout();
    } catch (_) {
      await AuthSessionStore.instance.clear();
    }
    await _sessionProfile.signedOut();
    if (mounted) {
      setState(() {
        _authStep = AuthStep.phone;
        _stage = _RouteStage.auth;
      });
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => ChangeNotifierProvider<SessionProfileModel>.value(
    value: _sessionProfile,
    child: MaterialApp(
      navigatorKey: _navigator,
      navigatorObservers: [captureRouteObserver],
      title: 'Artisan Quote',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: switch (_stage) {
        _RouteStage.splash => SplashScreen(
          onStart: () {
            if (widget.onboarded) {
              unawaited(_enterAfterSplash());
            } else {
              setState(() => _stage = _RouteStage.story);
            }
          },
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
        _RouteStage.auth => AuthScreens(
          gateway: _auth,
          sessionProfile: _sessionProfile,
          initialStep: _authStep,
          onComplete: () {
            setState(() => _stage = _RouteStage.home);
            _deliverShared();
          },
        ),
        _RouteStage.connection => Scaffold(
          backgroundColor: AppColors.deep,
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not connect',
                      style: AppTheme.text(28, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Your sign-in is saved. Check your connection and try again.',
                      textAlign: TextAlign.center,
                      style: AppTheme.text(16, color: AppColors.mutedOnDeep),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => unawaited(_enterAfterSplash()),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.paper,
                      ),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _RouteStage.home => ListenableBuilder(
          listenable: _sessionProfile,
          builder: (context, _) => HomeScreen(
            businessName: _sessionProfile.profile?['business_name'] as String?,
            onProfile: widget.requireAuth
                ? () {
                    _navigator.currentState?.push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ProfileScreen(gateway: _auth, onLogout: _logout),
                      ),
                    );
                  }
                : null,
            onLogout: widget.requireAuth ? _logout : null,
          ),
        ),
      },
    ),
  );
}
