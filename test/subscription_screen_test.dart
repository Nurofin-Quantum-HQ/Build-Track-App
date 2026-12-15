import 'package:buildtrack_mobile/common/themes/app_theme.dart';
import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/screen/profile/subscription_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSubscriptionProvider extends SubscriptionProvider {
  @override
  Future<void> refreshFromNetwork() async {}

  @override
  Future<void> restore() async {}
}

void main() {
  testWidgets('SubscriptionScreen renders read-only plans and web portal info without purchase CTA',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await UserSession.skipTour();
    final provider = _FakeSubscriptionProvider();

    await tester.pumpWidget(
      ChangeNotifierProvider<SubscriptionProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SubscriptionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Plans & limits'), findsOneWidget);
    expect(find.text('Manage plan on Web Portal'), findsOneWidget);
    expect(find.text('Admins can change plans at buildtrack.nurofin.com. Changes sync here automatically.'), findsOneWidget);
    expect(find.text('Refresh Plan Status'), findsOneWidget);

    // No in-app purchase / AutoPay / Restore Purchases UI
    expect(find.textContaining('Upgrade to Pro'), findsNothing);
    expect(find.text('Monthly AutoPay (Recurring)'), findsNothing);
    expect(find.text('Restore Purchases'), findsNothing);

    // Tap Pro card to expand its features
    await tester.ensureVisible(find.text('Pro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pro'));
    await tester.pumpAndSettle();
    expect(find.text('Everything you need for growing teams.'), findsOneWidget);
  });
}
