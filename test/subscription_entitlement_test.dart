import 'package:buildtrack_mobile/common/widgets/subscription_notice_dialog.dart';
import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SubscriptionNoticeCoordinator.resetSession();
  });

  test('SubscriptionProvider parses and resets read-only entitlement payload', () {
    final provider = SubscriptionProvider();

    provider.applyReadOnlyEntitlement({
      'currentPlan': 'free',
      'recommendedPlan': 'growth',
      'recommendedPlanPrice': 2499,
      'projectCount': 3,
      'userCount': 4,
      'overLimit': true,
      'isReadOnly': true,
      'lockReason': 'OVER_LIMIT_GRACE_EXPIRED',
      'popupMode': 'over_limit_read_only',
      'expiringSoon': false,
      'isRecurring': false,
    });

    expect(provider.entitlementLoaded, isTrue);
    expect(provider.overLimit, isTrue);
    expect(provider.isReadOnly, isTrue);
    expect(provider.recommendedPlan, SubscriptionPlan.growth);
    expect(provider.recommendedPlanPrice, 2499);
    expect(provider.projectCount, 3);
    expect(provider.userCount, 4);
    expect(provider.popupMode, 'over_limit_read_only');

    provider.clear();
    expect(provider.entitlementLoaded, isFalse);
    expect(provider.isReadOnly, isFalse);
    expect(provider.popupMode, 'none');
    expect(provider.recommendedPlan, isNull);
  });

  testWidgets('Admin gets upgrade CTA to /subscription when workspace is read-only', (tester) async {
    await UserSession.fromLoginResponse({'id': 'adm-1', 'role': 'Admin'});
    final sub = SubscriptionProvider()
      ..applyReadOnlyEntitlement({
        'currentPlan': 'free',
        'recommendedPlan': 'starter',
        'recommendedPlanPrice': 999,
        'projectCount': 2,
        'userCount': 3,
        'overLimit': true,
        'isReadOnly': true,
        'lockReason': 'OVER_LIMIT_GRACE_EXPIRED',
        'popupMode': 'over_limit_read_only',
      });

    String? navigatedRoute;
    await tester.pumpWidget(
      ChangeNotifierProvider<SubscriptionProvider>.value(
        value: sub,
        child: MaterialApp(
          routes: {
            '/subscription': (_) => const Scaffold(body: Text('SUBSCRIPTION_PAGE')),
          },
          onGenerateRoute: (settings) {
            navigatedRoute = settings.name;
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('SUBSCRIPTION_PAGE')),
            );
          },
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const SubscriptionStatusBanner(),
                  ElevatedButton(
                    onPressed: () => SubscriptionNoticeCoordinator.maybeShow(context, sub),
                    child: const Text('Trigger'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('View-only mode: Subscribe to Starter'), findsOneWidget);
    expect(find.text('Upgrade to Starter'), findsOneWidget);

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('View-Only Mode Active'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Upgrade to Starter'));
    await tester.pumpAndSettle();

    expect(find.text('SUBSCRIPTION_PAGE'), findsOneWidget);
    expect(navigatedRoute == null || navigatedRoute == '/subscription', isTrue);
  });

  testWidgets('Non-admin sees View-Only guidance without upgrade CTA', (tester) async {
    await UserSession.fromLoginResponse({'id': 'mas-1', 'role': 'Mason'});
    final sub = SubscriptionProvider()
      ..applyReadOnlyEntitlement({
        'currentPlan': 'free',
        'recommendedPlan': 'starter',
        'recommendedPlanPrice': 999,
        'projectCount': 2,
        'userCount': 3,
        'overLimit': true,
        'isReadOnly': true,
        'lockReason': 'SUBSCRIPTION_EXPIRED_OVER_LIMIT',
        'popupMode': 'expired_read_only',
        'expiredPlan': 'starter',
      });

    await tester.pumpWidget(
      ChangeNotifierProvider<SubscriptionProvider>.value(
        value: sub,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const SubscriptionStatusBanner(),
                  ElevatedButton(
                    onPressed: () => SubscriptionNoticeCoordinator.maybeShow(context, sub),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Renew Starter'), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Continue (View Only)'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });
}
