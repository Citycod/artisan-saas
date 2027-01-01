import 'package:artisan_quote/data/auth_api.dart';
import 'package:artisan_quote/data/app_version.dart';
import 'package:artisan_quote/main.dart';
import 'package:artisan_quote/screens/auth_screens.dart';
import 'package:artisan_quote/theme/app_colors.dart';
import 'package:artisan_quote/theme/app_theme.dart';
import 'package:artisan_quote/widgets/app_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

class FakeAuth extends AuthGateway {
  final sent = <String>[];
  int verifies = 0;
  String? name;
  String? trade;
  String? email;
  String? bank;
  bool emailLoginVerified = false;
  String? password;
  String? loginCredential;
  String? resetRequested;
  @override
  Future<void> sendCode(String phone) async => sent.add(phone);
  @override
  Future<bool> verify(String phone, String code) async {
    verifies++;
    if (code != '123456') throw const AuthFailure('Wrong code');
    return false;
  }

  @override
  Future<Map<String, dynamic>> profile() async => {};
  @override
  Future<void> saveProfile(String name, String trade) async {
    this.name = name;
    this.trade = trade;
  }

  @override
  Future<void> uploadLogo(String path) async {}
  @override
  Future<void> savePrivacy({required bool keepMedia}) async {}
  @override
  Future<void> logout() async {}
  @override
  Future<void> requestEmailCode(String email) async => this.email = email;
  @override
  Future<void> sendEmailLoginCode(String email) async => this.email = email;
  @override
  Future<bool> verifyEmailLogin(String email, String code) async {
    if (code != '123456') throw const AuthFailure('Wrong email code');
    emailLoginVerified = true;
    return false;
  }

  @override
  Future<bool> loginWithPassword(String email, String password) async {
    loginCredential = password;
    if (password != '0123' && password != 'long password 123456') {
      throw const AuthFailure('Email or PIN is incorrect.');
    }
    return true;
  }

  @override
  Future<void> setPassword(String password) async => this.password = password;

  @override
  Future<void> requestPasswordReset(String email) async =>
      resetRequested = email;

  @override
  Future<void> verifyEmailCode(String email, String code) async {
    if (code != '654321') throw const AuthFailure('Wrong email code');
  }

  @override
  Future<void> saveBank(
    String name,
    String trade,
    String bank,
    String holder,
    String number,
  ) async {
    this.bank = bank;
  }
}

class EmailOnlyAuth extends FakeAuth {
  @override
  Future<Map<String, bool>> availableMethods() async => {
    'email': true,
    'phone': false,
  };
}

class _NamedAuth extends FakeAuth {
  @override
  Future<Map<String, dynamic>> profile() async => {
    'business_name': 'Uplix Tech Solutions',
    'trade': 'Electrician',
    'consented': true,
  };
}

class _LegacyEmailAuth extends FakeAuth {
  @override
  Future<Map<String, dynamic>> profile() async => {
    'business_name': 'Old Shop',
    'trade': 'Tailor',
    'consented': true,
    'email_verified': true,
    'has_pin': false,
  };
}

class _FlakyProfileAuth extends _NamedAuth {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> profile() async {
    calls++;
    if (calls == 1) {
      throw const AuthFailure('Could not connect. Please try again.');
    }
    return super.profile();
  }
}

class _BusinessSavedAuth extends FakeAuth {
  @override
  Future<Map<String, dynamic>> saveProfileAndReturn(
    String name,
    String trade,
  ) async {
    await saveProfile(name, trade);
    return {'business_name': name, 'trade': trade, 'consented': false};
  }

  @override
  Future<Map<String, dynamic>> profile() async =>
      throw const AuthFailure('A second profile request failed');
}

class _NoUpdate implements AppVersionGateway {
  @override
  Future<AppUpdateNotice?> check() async => null;
  @override
  Future<bool> open(Uri url) async => false;
  @override
  void dispose() {}
}

void main() {
  testWidgets('existing email account is asked to create a PIN once', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'test-access',
      'refresh_token': 'test-refresh',
      'expires_in': 900,
    });
    addTearDown(store.clear);
    final gateway = _LegacyEmailAuth();
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        requireAuth: true,
        authGateway: gateway,
        versionGateway: _NoUpdate(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();
    expect(find.text('Create a 4-digit PIN'), findsOneWidget);
  });
  testWidgets('temporary profile failure offers retry without losing sign-in', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'test-access',
      'refresh_token': 'test-refresh',
      'expires_in': 900,
    });
    addTearDown(store.clear);
    final gateway = _FlakyProfileAuth();
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        requireAuth: true,
        authGateway: gateway,
        versionGateway: _NoUpdate(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();
    expect(find.text('Could not connect'), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);
    expect(store.refreshToken, 'test-refresh');
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Uplix Tech Solutions'), findsOneWidget);
    expect(gateway.calls, 2);
  });

  testWidgets(
    'saved business proceeds even if a later profile GET would fail',
    (tester) async {
      final gateway = _BusinessSavedAuth();
      await tester.pumpWidget(
        MaterialApp(
          home: AuthScreens(
            gateway: gateway,
            initialStep: AuthStep.business,
            onComplete: () {},
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'Ada Works');
      await tester.tap(find.text('Tailor'));
      await tester.tap(find.text('Finish'));
      await tester.pump();
      expect(gateway.name, 'Ada Works');
      expect(find.text('Your information'), findsOneWidget);
    },
  );

  testWidgets('signed-in Home uses the saved business name', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AuthSessionStore.instance;
    await store.clear();
    await store.saveTokens({
      'access_token': 'test-access',
      'refresh_token': 'test-refresh',
      'expires_in': 900,
    });
    addTearDown(store.clear);
    await tester.pumpWidget(
      ArtisanQuoteApp(
        onboarded: true,
        saveOnboarding: () async {},
        requireAuth: true,
        authGateway: _NamedAuth(),
        versionGateway: _NoUpdate(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump();
    expect(find.text('Uplix Tech Solutions'), findsOneWidget);
    expect(find.text('Artisan'), findsNothing);
  });

  testWidgets('work choices cover more trades and save the selected trade', (
    tester,
  ) async {
    final gateway = FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AuthScreens(
          gateway: gateway,
          initialStep: AuthStep.business,
          onComplete: () {},
        ),
      ),
    );
    await tester.pump();
    for (final work in [
      'Electrician',
      'Tiler',
      'Solar Installer',
      'AC Technician',
      'Mechanic',
      'Phone Repairer',
      'Hairdresser',
      'Caterer',
    ]) {
      expect(find.text(work), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField).first, 'Ada Services');
    await tester.ensureVisible(find.text('Electrician'));
    await tester.tap(find.text('Electrician'));
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(gateway.trade, 'Electrician');
  });

  testWidgets('another work requires and saves the actual profession', (
    tester,
  ) async {
    final gateway = FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AuthScreens(
          gateway: gateway,
          initialStep: AuthStep.business,
          onComplete: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Ada Services');
    await tester.ensureVisible(find.text('Another work'));
    await tester.tap(find.text('Another work'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Write your work'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(gateway.trade, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Write your work'),
      'Sign maker',
    );
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(gateway.trade, 'Sign maker');
  });

  testWidgets('green action buttons use white text and icons', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AppButton(label: 'Send am', icon: Icons.send, onPressed: () {}),
        ),
      ),
    );
    expect(
      tester.widget<Text>(find.text('Send am')).style?.color,
      AppColors.paper,
    );
    expect(tester.widget<Icon>(find.byIcon(Icons.send)).color, AppColors.paper);
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.text('Send am'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      AppColors.primary,
    );
  });

  testWidgets('privacy action and retention chips stay readable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AuthScreens(
          gateway: FakeAuth(),
          initialStep: AuthStep.privacy,
          onComplete: () {},
        ),
      ),
    );
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Agree and continue'),
    );
    expect(button.style?.backgroundColor?.resolve({}), AppColors.primary);
    expect(button.style?.foregroundColor?.resolve({}), AppColors.paper);
    for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) {
      expect(chip.labelStyle?.color, AppColors.paper);
      expect(chip.selectedColor, AppColors.primary);
    }
  });

  testWidgets('profile actions are readable on dark background', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: ProfileScreen(gateway: FakeAuth(), onLogout: () async {}),
      ),
    );
    await tester.pump();
    for (final label in ['Verify email', 'Log out']) {
      final button = tester.widget<TextButton>(
        find.widgetWithText(TextButton, label),
      );
      expect(button.style?.foregroundColor?.resolve({}), AppColors.paper);
    }
    final logo = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Add logo'),
    );
    expect(logo.style?.foregroundColor?.resolve({}), AppColors.paper);
  });

  testWidgets('white sign-in and business inputs use readable ink text', (
    tester,
  ) async {
    final gateway = FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AuthScreens(gateway: gateway, onComplete: () {}),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).style?.color,
      AppColors.ink,
    );

    await tester.ensureVisible(find.text('Use phone instead'));
    await tester.pump();
    await tester.tap(find.text('Use phone instead'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).style?.color,
      AppColors.ink,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: AuthScreens(
          key: const ValueKey('business'),
          gateway: gateway,
          onComplete: () {},
          initialStep: AuthStep.business,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Your business'), findsOneWidget);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.style?.color, AppColors.ink);
    }
  });

  testWidgets('phone code and business flow keeps incorrect code on screen', (
    tester,
  ) async {
    final gateway = FakeAuth();
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: gateway, onComplete: () => completed = true),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Use phone instead'));
    await tester.pump();
    await tester.tap(find.text('Use phone instead'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '08031234567');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(gateway.sent, ['2348031234567']);
    expect(find.text('Enter the code'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '000000');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Wrong code'), findsOneWidget);
    expect(find.text('Enter the code'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Your business'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Musa Wood Works');
    await tester.tap(find.text('Carpenter'));
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(gateway.name, 'Musa Wood Works');
    expect(gateway.trade, 'Carpenter');
    expect(find.text('Your information'), findsOneWidget);
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    expect(completed, isFalse);
    await tester.tap(
      find.text('I agree to this use of my inputs and customer details.'),
    );
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets('auth screens fit 360x640 with 1.3 text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    for (final step in AuthStep.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: AuthScreens(
              key: ValueKey(step),
              gateway: FakeAuth(),
              initialStep: step,
              onComplete: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '$step overflowed');
      if (step == AuthStep.business) {
        await tester.ensureVisible(find.text('Another work'));
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Expanded work choices overflowed',
        );
      }
    }
  });

  testWidgets('optional email at sign-up requires its verification code', (
    tester,
  ) async {
    final gateway = FakeAuth();
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(
          gateway: gateway,
          initialStep: AuthStep.business,
          onComplete: () => completed = true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'Musa Wood Works');
    await tester.tap(find.text('Carpenter'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Email (optional)'),
      'musa@example.com',
    );
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(gateway.email, 'musa@example.com');
    expect(completed, isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Code'), '654321');
    await tester.tap(find.text('Verify'));
    await tester.pump();
    expect(find.text('Your information'), findsOneWidget);
    tester.testTextInput.hide();
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets('email OTP signs up without requiring a phone code', (
    tester,
  ) async {
    final gateway = FakeAuth();
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: gateway, onComplete: () => completed = true),
      ),
    );
    await tester.tap(find.text('New here? Create account'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'musa@example.com');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(gateway.email, 'musa@example.com');
    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(gateway.emailLoginVerified, isTrue);
    expect(find.text('Create a 4-digit PIN'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '0123');
    await tester.enterText(find.byType(TextField).last, '0123');
    await tester.tap(find.text('Save PIN'));
    await tester.pump();
    expect(gateway.password, '0123');
    expect(find.text('Your business'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Musa Wood Works');
    await tester.tap(find.text('Carpenter'));
    await tester.tap(find.text('Finish'));
    await tester.pump();
    expect(find.text('Your information'), findsOneWidget);
    tester.testTextInput.hide();
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    expect(completed, isTrue);
  });

  testWidgets('email sign-in fits 360x640 with 1.3x text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: AuthScreens(gateway: FakeAuth(), onComplete: () {}),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('New here? Create account'), findsOneWidget);
    expect(find.text('Create your account'), findsNothing);
  });

  testWidgets('returning user signs in with PIN without requesting code', (
    tester,
  ) async {
    final gateway = FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: gateway, onComplete: () {}),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'musa@example.com');
    await tester.enterText(find.byType(TextField).last, '0123');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(gateway.email, isNull);
    expect(gateway.loginCredential, '0123');
    expect(find.text('Your information'), findsOneWidget);
  });

  testWidgets('existing password signs in once and moves to PIN setup', (
    tester,
  ) async {
    final gateway = _LegacyEmailAuth();
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: gateway, onComplete: () {}),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'musa@example.com');
    await tester.tap(find.text('Use existing password'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'long password 123456');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(gateway.loginCredential, 'long password 123456');
    expect(find.text('Create a 4-digit PIN'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '123');
    await tester.enterText(find.byType(TextField).last, '123');
    await tester.tap(find.text('Save PIN'));
    await tester.pump();
    expect(find.text('Use exactly four numbers for your PIN.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '4567');
    await tester.enterText(find.byType(TextField).last, '4567');
    await tester.tap(find.text('Save PIN'));
    await tester.pump();
    expect(gateway.password, '4567');
  });

  testWidgets('forgot PIN requests a link without a code', (tester) async {
    final gateway = FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: gateway, onComplete: () {}),
      ),
    );
    await tester.tap(find.text('Forgot PIN?'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'musa@example.com');
    await tester.tap(find.text('Send reset link'));
    await tester.pump();
    expect(gateway.resetRequested, 'musa@example.com');
    expect(gateway.email, isNull);
  });

  testWidgets('email-only service hides unavailable phone sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreens(gateway: EmailOnlyAuth(), onComplete: () {}),
      ),
    );
    await tester.pump();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Use phone instead'), findsNothing);
  });
}
