import 'package:firebase_core/firebase_core.dart';
import 'package:buildtrack_mobile/firebase_options.dart';
import 'package:buildtrack_mobile/common/themes/app_theme.dart';
import 'package:buildtrack_mobile/controller/nav_controller.dart';
import 'package:buildtrack_mobile/controller/project_provider.dart';
import 'package:buildtrack_mobile/controller/role_manager.dart';
import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:buildtrack_mobile/controller/inventory_provider.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/add_entry.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/add_equipment.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/add_labour.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/add_material.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/execution_context_screen.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/choose_entry_mode_screen.dart';
import 'package:buildtrack_mobile/screen/admin/assign_roles_screen.dart';
import 'package:buildtrack_mobile/screen/admin/admin_overview_screen.dart';
import 'package:buildtrack_mobile/screen/assign_task_screen.dart';
import 'package:buildtrack_mobile/pages/create_workspace.dart';
import 'package:buildtrack_mobile/screen/profile/edit_profile.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/entry_details.dart';
import 'package:buildtrack_mobile/screen/profile/forget_password.dart';
import 'package:buildtrack_mobile/screen/dashboard/homescreen.dart';
import 'package:buildtrack_mobile/screen/inventory/inventory.dart';
import 'package:buildtrack_mobile/pages/login.dart';
import 'package:buildtrack_mobile/screen/inventory/material_history.dart';
import 'package:buildtrack_mobile/screen/dashboard/notification.dart';
import 'package:buildtrack_mobile/screen/inbox/inbox_screen.dart';
import 'package:buildtrack_mobile/screen/project_insights/insights_hub_screen.dart';
import 'package:buildtrack_mobile/screen/profile/profile.dart';
import 'package:buildtrack_mobile/screen/projects/project_detail.dart';
import 'package:buildtrack_mobile/screen/projects/projectscreen.dart';
import 'package:buildtrack_mobile/screen/inventory/receipt_viewer.dart';
import 'package:buildtrack_mobile/screen/reports/report.dart';
import 'package:buildtrack_mobile/screen/reports/report_insights_screen.dart';
import 'package:buildtrack_mobile/screen/reports/ai_chat_report_screen.dart';
import 'package:buildtrack_mobile/screen/inventory/project_report_screen.dart';
import 'package:buildtrack_mobile/screen/inventory/ai_voice_entry_screen.dart';
import 'package:buildtrack_mobile/screen/profile/subscription_screen.dart';
import 'package:buildtrack_mobile/screen/inventory/transaction_log.dart';
import 'package:buildtrack_mobile/screen/manual_voice_entry/updated_progress.dart';
import 'dart:async';
import 'package:buildtrack_mobile/services/api_service.dart';
import 'package:buildtrack_mobile/screen/esign/signature_page.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:buildtrack_mobile/design/design.dart';
import 'package:provider/provider.dart';
import 'package:buildtrack_mobile/controller/theme_provider.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/screen/profile/payment_webview_screen.dart';
import 'package:buildtrack_mobile/screen/profile/privacy_policy_screen.dart';
import 'package:buildtrack_mobile/screen/approvals/approvals_screen.dart';
import 'package:buildtrack_mobile/screen/inventory/fulfillment_payment_screen.dart';
import 'package:buildtrack_mobile/services/push_notification_service.dart';
import 'package:buildtrack_mobile/common/help_assistant/help_assistant_provider.dart';
import 'package:buildtrack_mobile/screen/help/help_screen.dart';

import 'package:buildtrack_mobile/services/auth_service.dart';
import 'package:buildtrack_mobile/config/navigator_key.dart';
import 'package:buildtrack_mobile/common/widgets/subscription_notice_dialog.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:buildtrack_mobile/bug_report/breadcrumbs.dart';
import 'package:buildtrack_mobile/bug_report/bug_report_host.dart';
import 'package:buildtrack_mobile/bug_report/my_reports_screen.dart';
import 'package:buildtrack_mobile/bug_report/screen_tracker.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  _silenceReleaseLogs();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  debugPrint("Handling a background message: ${message.messageId}");
}

/// [BT-SEC-VAPT WBC-9] debugPrint writes to logcat even in release builds. In release it becomes a
/// no-op so API responses / session metadata logged by any of the ~640 debugPrint call sites never
/// reach `adb logcat`. Debug and profile builds are unchanged.
void _silenceReleaseLogs() {
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
}

void main() {
  _silenceReleaseLogs();
  runZonedGuarded(
    () async {
      debugPrint('App Started');
      WidgetsFlutterBinding.ensureInitialized();
      debugPrint('Flutter Initialized');

      // Problem reports: note uncaught framework errors as a breadcrumb, then
      // hand over to whatever handler was already installed (chained, not replaced).
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        Breadcrumbs.error(details.exception, 'Screen error');
        if (previousOnError != null) {
          previousOnError(details);
        } else {
          FlutterError.presentError(details);
        }
      };

      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        ).timeout(const Duration(seconds: 10));
        FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
        debugPrint('Firebase Initialized');
      } catch (e) {
        debugPrint('Failed to initialize Firebase: $e');
      }

      // Local only (no network): cached session, then drop anything older
      // builds queued that must never be replayed (auth, approvals, PUTs…).
      await UserSession.loadFromPrefs();
      await ApiService.purgeOfflineQueue();
      final hasToken = await AuthService.isLoggedIn();
      final projectProvider = ProjectProvider();
      final subscriptionProvider = SubscriptionProvider();
      ApiService.onReadOnlyBlocked = (entitlement) {
        subscriptionProvider.applyReadOnlyEntitlement(entitlement);
        final ctx = globalNavigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          SubscriptionNoticeCoordinator.maybeShow(
            ctx,
            subscriptionProvider,
            forceShow: true,
          );
        }
      };
      debugPrint('API Initialized: Endpoint is ${ApiService.baseUrl}');
      // Draw the app right away; the network checks run behind the splash
      // (_StartupGate) instead of before runApp (that could take ~2 minutes).
      runApp(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<UserSession>.value(value: UserSession()),
            ChangeNotifierProvider(create: (_) => NavController()),
            ChangeNotifierProvider.value(value: projectProvider),
            ChangeNotifierProvider.value(value: subscriptionProvider),
            ChangeNotifierProvider(create: (_) => InventoryProvider()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => HelpAssistantProvider()),
          ],
          child: MyApp(isLoggedIn: hasToken),
        ),
      );
    },
    (error, stack) {
      Breadcrumbs.error(error, 'Uncaught error');
      debugPrint('[Uncaught Exception] Error: $error\n$stack');
    },
  );
}

/// First screen while a stored session is checked: validates the token
/// (short timeout; offline / 5xx keep the user signed in, a rejected token
/// goes to Login), loads plan + projects, starts push, then opens Home.
class _StartupGate extends StatefulWidget {
  const _StartupGate();
  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final valid = await AuthService.validateSession();
    if (!mounted) return;
    if (!valid) {
      // Rejected/expired token: clear everything and show Login (logout
      // navigates there itself and says the session expired).
      await AuthService.logout(sessionExpired: true);
      return;
    }
    final projects = context.read<ProjectProvider>();
    final subscription = context.read<SubscriptionProvider>();
    final theme = context.read<ThemeProvider>();
    unawaited(theme.reload()); // account themePreference refreshed by /auth/me
    unawaited(subscription.fetchStatus()); // paid plan after restart (cached, then server)
    unawaited(PushNotificationService.init().catchError((Object e) {
      debugPrint('Failed to initialize push notifications: $e');
    }));
    unawaited(ApiService.syncOfflineEntries());
    // Give the project list a moment so Home doesn't flash empty; it keeps
    // loading in the background if slow.
    try {
      await projects.load().timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('[startup] projects still loading: $e');
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/home');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Bt.noir,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(6),
              child: Image.asset(
                'assets/images/buildtrack-logo.png',
                width: 44,
                height: 44,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const SizedBox(width: 44, height: 44),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('BuildTrack', style: BtText.d3(context, color: Bt.bone)),
          const SizedBox(height: 24),
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Bt.bone)),
        ]),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.isLoggedIn});
  final bool isLoggedIn;
  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
      navigatorKey: globalNavigatorKey,
      title: 'BuildTrack',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(themeProvider.btTheme),
      // Motion setting (Profile -> Motion) is read by every animation helper.
      builder: (context, child) => BugReportHost(
        child: BtMotionScope(notifier: BtMotion.instance, child: child ?? const SizedBox.shrink()),
      ),
      navigatorObservers: [ScreenTracker.instance],
      initialRoute: isLoggedIn ? '/home' : '/',
      onGenerateInitialRoutes: (initialRouteName) {
        debugPrint('Navigation Started');
        return [
          MaterialPageRoute(
            settings: RouteSettings(name: initialRouteName),
            builder: (context) {
              if (initialRouteName == '/home') {
                return const _StartupGate();
              }
              return const LoginScreen();
            },
          ),
        ];
      },
      routes: {
        '/': (_) => const LoginScreen(),
        '/login': (_) => const LoginScreen(),
        '/privacy': (_) => const PrivacyPolicyScreen(),
        '/privacy-policy': (_) => const PrivacyPolicyScreen(),
        '/forgot-password': (_) => const ForgotPasswordScreen(),
        '/profile': (_) => const ProfileScreen(),
        '/edit-profile': (_) => const EditProfileScreen(),
        '/subscription': (_) => const SubscriptionScreen(),
        '/my-reports': (_) => const MyReportsScreen(),
        '/payment-webview': (context) =>
            PaymentWebViewScreen(paymentParams: const {}),
        '/home': (_) => HomeScreen(),
        '/projects': (_) => ProjectsScreen(),
        '/add-entry': (_) => AddEntryScreen(),
        '/execution-context': (_) => const ExecutionContextScreen(),
        '/choose-entry-mode': (_) => const ChooseEntryModeScreen(),
        '/inventory': (_) => InventoryScreen(),
        '/assign-task': (_) => const AssignTaskScreen(),
        '/project-detail': (_) => const ProjectDetailScreen(),
        '/notifications': (_) => const NotificationsScreen(),
        '/inbox': (_) => const InboxScreen(),
        '/insights': (_) => const InsightsHubScreen(),
        '/approvals': (_) => const ApprovalsScreen(),
        '/admin-overview': (_) => const AdminOverviewScreen(),
        '/entry-detail': (_) => const EntryDetailScreen(),
        '/update-progress': (_) => const UpdateProgressScreen(),
        '/report-insights': (_) => const ReportInsightsScreen(),
        '/ai-chat': (_) => const AiChatReportScreen(),
        '/project-report': (_) => const ProjectReportScreen(),
        '/cement-history': (_) => const CementHistoryScreen(),
        '/receipt-viewer': (_) => const ReceiptViewerScreen(),
        '/review-material': (_) => const AiVoiceEntryScreen(),
        '/review-labour': (_) => const AiVoiceEntryScreen(),
        '/review-equipment': (_) => const AiVoiceEntryScreen(),
        '/add-material': (_) => const AddMaterialScreen(),
        '/add-labour': (_) => const AddLabourScreen(),
        '/add-equipment': (_) => const AddEquipmentScreen(),
        '/fulfillment-payment': (_) => const FulfillmentPaymentScreen(),
        '/help': (_) => const HelpScreen(),
      },
      onGenerateRoute: (settings) {
        final name = settings.name ?? '';
        if (name.startsWith('/sign-receipt')) {
          final uri = Uri.parse(name);
          final token = uri.queryParameters['token'] ?? '';
          return MaterialPageRoute(
            builder: (context) => SignaturePage(token: token),
          );
        }
        // Permission-guarded screens live here, not in `routes:` (a `routes:`
        // entry is resolved before onGenerateRoute, so the guard below never ran).
        final guarded = <String, WidgetBuilder>{
          '/create-workspace': (_) => const CreateWorkspaceScreen(),
          '/reports': (_) => ReportsScreen(),
          '/assign-role': (_) => const AssignRolesScreen(),
          '/logs': (_) => const TransactionLogsScreen(),
        };
        if (!RoleManager.canNavigate(name)) {
          return MaterialPageRoute(
            builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text(
                      'You do not have permission to access this feature.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    backgroundColor: Colors.red.shade600,
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: const EdgeInsets.all(16),
                    duration: const Duration(seconds: 2),
                  ),
                );
                Navigator.pop(context);
              });
              return const Scaffold(body: SizedBox.shrink());
            },
          );
        }
        final builder = guarded[name];
        if (builder != null) {
          return MaterialPageRoute(settings: settings, builder: builder);
        }
        return null;
      },
    );
      },
    );
  }
}
