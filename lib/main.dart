import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:solducci/features/time_management/views/alarm_ringing_screen.dart';
import 'package:solducci/routes/app_router.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/core/cache/cache_manager.dart';
import 'package:solducci/core/cache/persistent/hive_adapters.dart';
import 'package:solducci/service/expense_service_cached.dart';
import 'package:solducci/service/group_service_cached.dart';
import 'package:solducci/service/profile_service_cached.dart';
import 'package:solducci/service/investment_portfolio_service.dart';
import 'package:solducci/service/investment_asset_service.dart';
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
        refreshToken: session.refreshToken ?? '',
      );
    }
  } catch (e) {
    debugPrint('Native alarm sync config warning: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize date formatting for Italian locale
  await initializeDateFormatting('it_IT', null);

  // Initialize native routine notifications/alarms (non-blocking)
  await RoutineAlarmScheduler().initialize();

  try {
    // Try loading from dart-define first (production builds)
    const supabaseUrlFromDefine = String.fromEnvironment('SUPABASE_URL');
    const supabaseKeyFromDefine = String.fromEnvironment('SUPABASE_ANON_KEY');

    String? supabaseUrl = supabaseUrlFromDefine.isNotEmpty
        ? supabaseUrlFromDefine
        : null;
    String? supabaseKey = supabaseKeyFromDefine.isNotEmpty
        ? supabaseKeyFromDefine
        : null;

    // Fallback to .env file for local development (flutter run)
    if (supabaseUrl == null || supabaseKey == null) {
      try {
        await dotenv.load(fileName: "assets/dev/.env");
        supabaseUrl = dotenv.env['SUPABASE_URL'];
        supabaseKey = dotenv.env['SUPABASE_ANON_KEY'];
      } catch (e) {
        // .env file not found or can't be loaded - will check credentials below
      }
    }

    // Validate that we have the required credentials
    if (supabaseUrl == null ||
        supabaseKey == null ||
        supabaseUrl.isEmpty ||
        supabaseKey.isEmpty) {
      throw Exception(
        'Missing Supabase credentials.\n\n'
        'For local development: Create assets/dev/.env with SUPABASE_URL and SUPABASE_ANON_KEY\n'
        'For production builds: Use --dart-define to pass credentials',
      );
    }

    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);

    // Initialize caching framework
    await _initializeCaching();

    // Setup dependency injection
    await setupServiceLocator();

    // Initialize TaskService with repository
    TaskService().initialize();

    // Initialize ContextManager if user is already logged in
    final session = Supabase.instance.client.auth.currentSession;
    await _syncNativeAlarmAuth(supabaseUrl, supabaseKey, session);
    if (session != null) {
      await ContextManager().initialize();
      // Fire-and-forget: re-register routine alarms on this device.
      unawaited(TimeManagementService().resyncAllRoutineAlarms());
    }

    // Listen to auth state changes
    Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      await _syncNativeAlarmAuth(supabaseUrl!, supabaseKey!, session);
      if (session != null) {
        // User logged in or token refreshed
        await ContextManager().initialize();
        if (data.event == AuthChangeEvent.signedIn) {
          unawaited(TimeManagementService().resyncAllRoutineAlarms());
        }
      } else {
        // User logged out: clear context and device alarms so stale alarms never ring.
        ContextManager().clear();
        unawaited(RoutineAlarmScheduler().replaceAll(const []));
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _handleInitialIntent();
    platform.setMethodCallHandler(_handleMethodCall);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
    if (Supabase.instance.client.auth.currentSession != null) {
      unawaited(TimeManagementService().resyncAllRoutineAlarms());
    }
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
    );
  }
}
