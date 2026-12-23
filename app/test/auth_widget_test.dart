import 'package:artisan_quote/data/auth_api.dart';
import 'package:artisan_quote/screens/auth_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeAuth implements AuthGateway {
  final sent = <String>[];
  int verifies = 0;
  String? name;
  String? trade;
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
  Future<void> logout() async {}
}

void main() {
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
    }
  });
}
