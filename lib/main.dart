import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/features/life_os/external_capture/captured_route.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:solducci/features/time_management/views/alarm_ringing_screen.dart';
import 'package:solducci/routes/app_router.dart';
import 'package:solducci/service/account_deletion_service.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/income_service.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/core/config/supabase_config.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/core/input/touch_cursor_fix.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/main_session_host.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/core/cache/cache_manager.dart';
import 'package:solducci/core/cache/persistent/hive_adapters.dart';
import 'package:solducci/service/expense_service_cached.dart';
import 'package:solducci/service/group_service_cached.dart';
import 'package:solducci/service/profile_service_cached.dart';
import 'package:solducci/service/investment_portfolio_service.dart';
import 'package:solducci/service/investment_asset_service.dart';
import 'package:solducci/service/wallet_service.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Initialize caching framework with persistent cache support
/// - Registers Hive type adapters for persistent storage
/// - Initializes persistent cache boxes for each service
/// - Registers cached services in CacheManager
/// - Sets up cross-service invalidation rules
/// - Preloads critical data for faster app startup
Future<void> _initializeCaching() async {
  // 1. Register Hive adapters (must be done first)
  await registerHiveAdapters();

  // 2. Services auto-register on first access (singletons)
  final expenseService = ExpenseServiceCached();
  final groupService = GroupServiceCached();
  final profileService = ProfileServiceCached();

  // 3. Initialize persistent caches
  await Future.wait([
    expenseService.initPersistentCache(),
    groupService.initPersistentCache(),
    profileService.initPersistentCache(),
    InvestmentPortfolioService().init(),
    InvestmentAssetService().init(),
  ]);

  // 4. Setup cross-service invalidation rules
  // When expenses change, invalidate groups cache (might affect group balances)
  CacheManager.instance.registerInvalidationRule(
    'expenses',
    ['groups'],
  );

  // 5. Preload critical data in parallel (will load from persistent cache if available)
  await Future.wait([
    expenseService.ensureInitialized(),
    groupService.ensureInitialized(),
    profileService.ensureInitialized(),
  ]);

  // Debug diagnostics (only in debug mode)
  if (const bool.fromEnvironment('dart.vm.product') == false) {
    debugPrint('✅ Persistent caching framework initialized');
    CacheManager.instance.printGlobalDiagnostics();
  }
}

/// Entrypoint of the native `AlarmActivity`: the page shown while ringing.
@pragma('vm:entry-point')
Future<void> alarmMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT', null);
  runApp(const AlarmRingingApp());
}

/// Entrypoint of the native `CaptureActivity`: the seed bar shown over other apps.
@pragma('vm:entry-point')
Future<void> captureMain() => runCaptureApp();

Future<void> _syncNativeAlarmAuth(String url, String anonKey, Session? session) async {
  try {
    const platform = AlarmPlatform();
    if (session == null) {
      await platform.clearSyncConfig();
    } else {
      await platform.setSyncConfig(
        url: url,
        anonKey: anonKey,
        accessToken: session.accessToken,
      );
    }
  } catch (e) {
    debugPrint('Native alarm sync config warning: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installTouchCursorFix();

  // Initialize date formatting for Italian locale
  await initializeDateFormatting('it_IT', null);

  // Initialize native routine notifications/alarms (non-blocking)
  await RoutineAlarmScheduler().initialize();

  try {
    final config = await SupabaseConfig.load();

    // The capture window may be refreshing the same session in another engine
    final sessionHost = MainSessionHost();
    await sessionHost.initializeSession(
      () => Supabase.initialize(url: config.url, anonKey: config.anonKey),
    );
    // Before anything reads what a deleted account left on this device
    await AccountDeletionService().finishInterrupted();
    await DeviceDataService().settle();
    sessionHost.watchAuth();
    ExternalSeedChanges.expenses.addListener(() async {
      await ExpenseServiceCached().refreshAfterOutsideChanges();
      await IncomeService().fetchIncomes();
      final wallets = WalletService();
      // Their amounts are worked out from the expenses. Not shown yet: nothing to do
      if (wallets.currentWallets.isNotEmpty) await wallets.fetchWallets(forceRefresh: true);
    });
    ExternalSeedChanges.events
        .addListener(() => TimeManagementService().refreshAfterOutsideChanges());
    unawaited(sessionHost.resumePendingCaptures());

    // Initialize caching framework
    await _initializeCaching();

    // Setup dependency injection
    await setupServiceLocator();

    // Initialize TaskService with repository
    TaskService().initialize();

    // Initialize ContextManager if user is already logged in
    final session = Supabase.instance.client.auth.currentSession;
    await _syncNativeAlarmAuth(config.url, config.anonKey, session);
    if (session != null && !DeviceDataService.isForeign(session.user.id)) {
      await ContextManager().initialize();
      // Fire-and-forget: re-register routine alarms on this device.
      unawaited(TimeManagementService().resyncAllRoutineAlarms());
    }

    // Listen to auth state changes
    Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      // About to restart: until then the data here is of another user
      if (DeviceDataService.isForeign(session?.user.id)) return;
      await _syncNativeAlarmAuth(config.url, config.anonKey, session);
      if (session != null) {
        // User logged in or token refreshed
        await ContextManager().initialize();
        // passwordRecovery: signed in with the code of a password reset
        if (data.event == AuthChangeEvent.signedIn ||
            data.event == AuthChangeEvent.passwordRecovery) {
          unawaited(TimeManagementService().resyncAllRoutineAlarms());
        }
      } else {
        // Session dropped on its own: keep scheduled alarms on the device so
        // the user is not left without an alarm; intentional sign-out clears
        // them in AuthService.signOut().
        ContextManager().clear();
      }
    });
  } catch (e, stackTrace) {
    // Log error for debugging
    debugPrint('❌ INITIALIZATION ERROR: $e');
    debugPrint('Stack trace: $stackTrace');

    // Show user-friendly error screen instead of crashing
    runApp(ErrorApp(error: e.toString()));
    return;
  }

  runApp(const SolducciApp());
}

/// Error screen shown when app initialization fails
class ErrorApp extends StatelessWidget {
  final String error;
  const ErrorApp({super.key, required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Solducci - Error',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.red[50],
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 80, color: Colors.red[700]),
                  const SizedBox(height: 24),
                  Text(
                    'Errore di Inizializzazione',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.red[900],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red[300]!),
                    ),
                    child: Text(
                      error,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey[800],
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Controlla la configurazione e riavvia l\'app',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                      fontStyle: FontStyle.italic,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Main app widget with GoRouter configuration
class SolducciApp extends StatefulWidget {
  const SolducciApp({super.key});

  @override
  State<SolducciApp> createState() => _SolducciAppState();
}

class _SolducciAppState extends State<SolducciApp> with WidgetsBindingObserver {
  static const platform = MethodChannel('com.gokugunz.solducci/intent');
  DateTime? _lastAlarmResync;

  StreamSubscription<AuthState>? _signInSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _handleInitialIntent();
    _handleInitialEntity();
    platform.setMethodCallHandler(_handleMethodCall);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _signInSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final now = DateTime.now();
    if (_lastAlarmResync != null && now.difference(_lastAlarmResync!) < const Duration(seconds: 30)) {
      return;
    }
    _lastAlarmResync = now;
    final session = Supabase.instance.client.auth.currentSession;
    if (session != null && !DeviceDataService.isForeign(session.user.id)) {
      unawaited(TimeManagementService().resyncAllRoutineAlarms());
    }
  }

  /// Something to open, asked from the capture window while the app was closed.
  Future<void> _handleInitialEntity() async {
    try {
      final entity = await platform.invokeMethod<Object>('getInitialEntity');
      final route = entity == null
          ? capturedRouteOf(await platform.invokeMethod<Object>('getInitialCaptured'))
          : entityRouteOf(entity);
      if (route == null) return;
      // Lets the first route settle, as for files
      await Future<void>.delayed(const Duration(milliseconds: 500));
      _openWhenSignedIn(route);
    } on MissingPluginException {
      // Only Android has it
    }
  }

  /// Opens the page now, or right after the user signs in.
  void _openWhenSignedIn(String route) {
    if (!mounted) return;
    final auth = Supabase.instance.client.auth;
    _signInSubscription?.cancel();
    final session = auth.currentSession;
    if (session != null && !DeviceDataService.isForeign(session.user.id)) {
      AppRouter.router.push(route);
      return;
    }
    _signInSubscription = auth.onAuthStateChange.listen((data) {
      if (data.event != AuthChangeEvent.signedIn &&
          data.event != AuthChangeEvent.passwordRecovery) {
        return;
      }
      if (DeviceDataService.isForeign(data.session?.user.id)) return;
      _signInSubscription?.cancel();
      // After the router has left the login page
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) AppRouter.router.push(route);
      });
    });
  }

  Future<void> _handleInitialIntent() async {
    try {
      final String? initialFile = await platform.invokeMethod('getInitialFile');
      if (initialFile != null) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) AppRouter.router.push('/markdown-viewer', extra: initialFile);
        });
      }
    } catch (e) {
      debugPrint("Failed to get initial intent: $e");
    }
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == "onNewFile") {
      final String filePath = call.arguments;
      if (mounted) AppRouter.router.push('/markdown-viewer', extra: filePath);
    } else if (call.method == 'openEntity') {
      final route = entityRouteOf(call.arguments);
      if (route != null) _openWhenSignedIn(route);
    } else if (call.method == 'openCaptured') {
      final route = capturedRouteOf(call.arguments);
      if (route != null) _openWhenSignedIn(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Solducci',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('it', 'IT'), Locale('en', 'US')],
      locale: const Locale('it', 'IT'),
      routerConfig: AppRouter.router,
      // The bar fixed at the bottom, under every page
      builder: (context, child) => KeyboardDock(
        child: FixedInfinityFrame(
        navigatorKey: AppRouter.router.routerDelegate.navigatorKey,
        routeChanges: AppRouter.router.routerDelegate,
        currentPath: () => AppRouter.router.routerDelegate.currentConfiguration.uri.path,
        currentPlace: () =>
            AppRouter.router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation ?? '',
        controller: FixedInfinity.controller,
        bridge: FixedInfinity.bridge,
        openEntity: (id) => AppRouter.router.push(entityRoute(id)),
        openItem: (id, item) => AppRouter.router.push(entityRoute(id, item)),
        openList: (kind, id) {
          final route = capturedRoute(kind, id);
          if (route != null) AppRouter.router.push(route);
        },
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
