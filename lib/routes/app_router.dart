import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_board_view.dart';
import 'package:solducci/views/expense_list.dart';
import 'package:solducci/views/splash_screen.dart';
import 'package:solducci/views/login_page.dart';
import 'package:solducci/views/signup_page.dart';
import 'package:solducci/routes/auth_redirect.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/views/change_email_page.dart';
import 'package:solducci/views/change_password_page.dart';
import 'package:solducci/views/delete_account_page.dart';
import 'package:solducci/views/confirm_email_page.dart';
import 'package:solducci/views/forgot_password_page.dart';
import 'package:solducci/views/reset_password_page.dart';
import 'package:solducci/views/profile_page.dart';
import 'package:solducci/views/shell_with_nav.dart';
import 'package:solducci/views/monthly_view.dart';
import 'package:solducci/views/category_view.dart';
import 'package:solducci/views/timeline_view.dart';
import 'package:solducci/views/bento_dashboard_page.dart';
import 'package:solducci/views/economy/recurring_hub_view.dart';
import 'package:solducci/views/economy/expense_detail_view.dart';
import 'package:solducci/views/economy/group_debt_detail_view.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/views/placeholders/personal_expenses_page.dart';
import 'package:solducci/features/space/views/space_home_view.dart';
import 'package:solducci/features/space/views/note_detail_view.dart';
import 'package:solducci/features/space/views/asterisk_detail_view.dart';
import 'package:solducci/features/space/views/resource_detail_view.dart';
import 'package:solducci/features/space/views/pantry_detail_view.dart';
import 'package:solducci/features/space/views/shopping_list_detail_view.dart';
import 'package:solducci/features/space/views/shopping_hub_view.dart';
import 'package:solducci/features/space/views/notes_hub_view.dart';
import 'package:solducci/features/space/views/asterisks_hub_view.dart';
import 'package:solducci/features/space/views/resources_hub_view.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/views/parallel_space_world_view.dart';
import 'package:solducci/features/space/views/pantry_hub_view.dart';
import 'package:solducci/views/documents/documents_home_view.dart';
import 'package:solducci/features/time_management/views/time_management_hub.dart';
import 'package:solducci/features/time_management/views/alarm_hub_view.dart';
import 'package:solducci/features/time_management/views/alarm_settings_view.dart';
import 'package:solducci/features/time_management/views/calendar_sync_view.dart';
import 'package:solducci/features/time_management/views/routine_detail_view.dart';
import 'package:solducci/features/time_management/views/create_scenario_view.dart';
import 'package:solducci/features/time_management/views/create_trip_view.dart';
import 'package:solducci/features/time_management/views/create_event_view.dart';
import 'package:solducci/features/time_management/views/create_outing_view.dart';
import 'package:solducci/features/time_management/views/create_availability_view.dart';
import 'package:solducci/features/time_management/views/trip_detail_view.dart';
import 'package:solducci/features/time_management/views/event_detail_view.dart';
import 'package:solducci/features/time_management/views/outing_detail_view.dart';
import 'package:solducci/views/groups/create_group_page.dart';
import 'package:solducci/views/groups/group_detail_page.dart';
import 'package:solducci/views/groups/invite_member_page.dart';
import 'package:solducci/views/groups/pending_invites_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:solducci/views/hubs/important_hub_view.dart';
import 'package:solducci/views/hubs/economy_charts_hub_view.dart';
import 'package:solducci/features/time_management/views/focus_hub_view.dart';
import 'package:solducci/features/time_management/views/habit_hub_view.dart';
import 'package:solducci/views/groups/group_management_hub_view.dart';
import 'package:solducci/views/mosaico_view.dart';
import 'package:solducci/features/space/views/infinite_canvas_view.dart';
import 'package:solducci/views/standalone_markdown_page.dart';
import 'package:solducci/features/investments/views/investments_hub_view.dart';
import 'package:solducci/views/hubs/economy_hub_view.dart';
import 'package:solducci/features/wallets/views/wallets_management_view.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_center_view.dart';
import 'package:solducci/features/life_os/presentation/views/entity_vitrine_view.dart';
import 'package:solducci/features/life_os/presentation/views/meta_entity_view.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/external_capture/capture_bubble_view.dart';
import 'package:solducci/features/life_os/presentation/views/customize_life_os_view.dart';
import 'package:solducci/features/life_os/presentation/views/life_os_explorer_view.dart';

/// Global router configuration for the app
/// Handles authentication state and navigation
class AppRouter {
  static bool get _isSignedIn {
    final session = Supabase.instance.client.auth.currentSession;
    return session != null && !DeviceDataService.isForeign(session.user.id);
  }

  static final GoRouter router = GoRouter(
    initialLocation: '/',
    debugLogDiagnostics: true,
    refreshListenable: GoRouterRefreshStream(
      Supabase.instance.client.auth.onAuthStateChange,
    ),
    redirect: (context, state) {
      final uriStr = state.uri.toString();
      if (uriStr.startsWith('content://') || uriStr.startsWith('file://')) {
        // Native code handles these via MethodChannel, so fallback to a safe route to avoid GoException
        return _isSignedIn ? '/home' : '/';
      }

      return authRedirect(
        isAuthenticated: _isSignedIn,
        location: state.matchedLocation,
      );
    },
    routes: [
      // Splash Screen (initial route)
      GoRoute(path: '/', builder: (context, state) => const SplashScreen()),

      // Auth Routes (no shell)
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(path: '/signup', builder: (context, state) => const SignupPage()),
      GoRoute(path: '/forgot_password', builder: (context, state) => const ForgotPasswordPage()),
      GoRoute(
        path: '/confirm_email',
        redirect: (context, state) => state.extra is ConfirmEmailArgs ? null : '/login',
        builder: (context, state) =>
            ConfirmEmailPage(args: state.extra! as ConfirmEmailArgs),
      ),
      GoRoute(
        path: '/reset_password',
        redirect: (context, state) => state.extra is String ? null : '/forgot_password',
        builder: (context, state) => ResetPasswordPage(email: state.extra! as String),
      ),
      GoRoute(
        path: '/change_password',
        builder: (context, state) => const ChangePasswordPage(),
      ),
      GoRoute(
        path: '/change_email',
        builder: (context, state) => const ChangeEmailPage(),
      ),
      GoRoute(
        path: '/delete_account',
        builder: (context, state) => const DeleteAccountPage(),
      ),

      // Main App Shell with Bottom Navigation (single route with IndexedStack)
      GoRoute(path: '/home', builder: (context, state) => const ShellWithNav()),

      GoRoute(
        path: '/expenses_dashboard',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return EconomyChartsHubView(heroTag: extra?['heroTag'] as String?);
        }
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfilePage(),
      ),
      GoRoute(
        path: '/feedback',
        builder: (context, state) =>
            FeedbackBoardView(board: SupabaseFeedbackBoard(Supabase.instance.client)),
      ),
      GoRoute(
        path: '/bento_dashboard',
        builder: (context, state) => const BentoDashboardPage(),
      ),
      GoRoute(
        path: '/expense_list',
        builder: (context, state) => const ExpenseList(),
      ),
      GoRoute(
        path: '/mosaico',
        builder: (context, state) => const MosaicoView(),
      ),
      GoRoute(
        path: '/markdown-viewer',
        builder: (context, state) {
          final filePath = state.extra as String;
          return StandaloneMarkdownPage(filePath: filePath);
        },
      ),

      // Dashboard Detail Routes (full screen with back button)
      GoRoute(
        path: '/dashboard/monthly',
        builder: (context, state) => const MonthlyView(),
      ),
      GoRoute(
        path: '/dashboard/category',
        builder: (context, state) => const CategoryView(),
      ),
      GoRoute(
        path: '/dashboard/timeline',
        builder: (context, state) => const TimelineView(),
      ),

      // Recurring & Fixed Transactions
      GoRoute(
        path: '/recurring-expenses',
        builder: (context, state) => const RecurringHubView(),
      ),
      GoRoute(
        path: '/economy/recurring',
        builder: (context, state) => const RecurringHubView(),
      ),
      GoRoute(
        path: '/economy/debts',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return GroupDebtDetailView(groupId: extra?['groupId'] as String?);
        },
      ),
      GoRoute(
        path: '/economy',
        builder: (context, state) => const EconomyHubView(),
      ),
      GoRoute(
        path: '/wallets',
        builder: (context, state) => const WalletsManagementView(),
      ),
      GoRoute(
        path: '/economy/wallets',
        builder: (context, state) => const WalletsManagementView(),
      ),
      GoRoute(
        path: '/personal-expenses',
        builder: (context, state) => const PersonalExpensesPage(),
      ),
      GoRoute(
        path: '/expense/:id',
        builder: (context, state) {
          final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
          final extraExpense = state.extra as Expense?;
          return ExpenseDetailView(expenseId: id, initialExpense: extraExpense);
        },
      ),
      GoRoute(
        path: '/expenses/:id',
        builder: (context, state) {
          final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
          final extraExpense = state.extra as Expense?;
          return ExpenseDetailView(expenseId: id, initialExpense: extraExpense);
        },
      ),
      


      // Space Feature Routes
      GoRoute(path: '/space', builder: (context, state) => const SpaceHomeView()),
      
      GoRoute(
        path: '/space/infinite_canvas',
        builder: (context, state) => const InfiniteCanvasView(),
      ),
      GoRoute(
        path: '/space/markdown_inbox',
        builder: (context, state) => const InfiniteCanvasView(
          initialRootId: 'inbox_markdown_root',
          customTitle: 'Inbox File MD',
        ),
      ),
      
      // Tasks (Direct access to DocumentsHomeView)
      GoRoute(
        path: '/space/tasks', 
        builder: (context, state) => const DocumentsHomeView(),
      ),
      GoRoute(
        path: '/space/tasks/:id',
        builder: (context, state) => DocumentsHomeView(documentId: state.pathParameters['id']),
      ),

      // Notes (Unified Multi-List Hub)
      GoRoute(
        path: '/space/notes', 
        builder: (context, state) {
          final docId = state.uri.queryParameters['id'] ?? (state.extra as String?);
          return NotesHubView(initialDocumentId: docId);
        },
      ),
      GoRoute(
        path: '/space/notes/:id',
        builder: (context, state) => NotesHubView(
          initialDocumentId: state.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: '/space/notes/detail/:id',
        builder: (context, state) => NoteDetailView(documentId: state.pathParameters['id']!),
      ),

      // Asterisks (Unified Multi-List Hub)
      GoRoute(
        path: '/space/asterisks', 
        builder: (context, state) {
          final docId = state.uri.queryParameters['id'] ?? (state.extra as String?);
          return AsterisksHubView(initialDocumentId: docId);
        },
      ),
      GoRoute(
        path: '/space/asterisks/:id',
        builder: (context, state) => AsterisksHubView(initialDocumentId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/space/asterisks/detail/:id',
        builder: (context, state) => AsteriskDetailView(documentId: state.pathParameters['id']!),
      ),

      // Resources (Unified Multi-List Hub)
      GoRoute(
        path: '/space/resources', 
        builder: (context, state) {
          final docId = state.uri.queryParameters['id'] ?? (state.extra as String?);
          return ResourcesHubView(initialDocumentId: docId);
        },
      ),
      GoRoute(
        path: '/space/resources/:id',
        builder: (context, state) => ResourcesHubView(initialDocumentId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/space/resources/detail/:id',
        builder: (context, state) => ResourceDetailView(documentId: state.pathParameters['id']!),
      ),

      // Shopping (Unified Multi-List Hub)
      GoRoute(
        path: '/space/shopping', 
        builder: (context, state) {
          final docId = state.uri.queryParameters['id'] ?? (state.extra as String?);
          return ShoppingHubView(initialDocumentId: docId);
        },
      ),
      GoRoute(
        path: '/space/shopping/:id',
        builder: (context, state) => ShoppingHubView(initialDocumentId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/space/shopping/detail/:id',
        builder: (context, state) => ShoppingListDetailView(documentId: state.pathParameters['id']!),
      ),

      // Pantry (Unified Multi-List Hub)
      GoRoute(
        path: '/space/pantry', 
        builder: (context, state) {
          final docId = state.uri.queryParameters['id'] ?? (state.extra as String?);
          return PantryHubView(initialDocumentId: docId);
        },
      ),
      GoRoute(
        path: '/space/pantry/:id',
        builder: (context, state) => PantryHubView(initialDocumentId: state.pathParameters['id']),
      ),
      GoRoute(
        path: '/space/pantry/detail/:id',
        builder: (context, state) => PantryDetailView(documentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/space/pantry/:pantryId/shopping/:id',
        builder: (context, state) => ShoppingListDetailView(documentId: state.pathParameters['id']!),
      ),

      GoRoute(
        path: '/space/parallel/:docType',
        builder: (context, state) {
          final docType = state.pathParameters['docType'] ?? 'note';
          final space = SolducciSpaceType.fromDocumentType(docType) ??
              SolducciSpaceType.notes;
          return ParallelSpaceWorldView(spaceType: space);
        },
      ),

      // Time Management
      GoRoute(
        path: '/space/time_management',
        builder: (context, state) => const TimeManagementHub(),
      ),
      GoRoute(
        path: '/space/time_management/routines',
        builder: (context, state) => const AlarmHubView(),
      ),
      GoRoute(
        path: '/space/time_management/alarm_settings',
        builder: (context, state) => const AlarmSettingsView(),
      ),
      GoRoute(
        path: '/space/time_management/calendar_sync',
        builder: (context, state) => const CalendarSyncView(),
      ),
      GoRoute(
        path: '/space/time_management/routines/:id',
        builder: (context, state) => RoutineDetailView(
          routineId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/space/time_management/create',
        builder: (context, state) => const CreateScenarioView(),
      ),
      GoRoute(
        path: '/space/time_management/create/trip',
        builder: (context, state) => CreateTripView(
          initialDate: DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/space/time_management/create/event',
        builder: (context, state) => CreateEventView(
          initialDate: DateTime.tryParse(state.uri.queryParameters['date'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/space/time_management/create/outing',
        builder: (context, state) => const CreateOutingView(),
      ),
      GoRoute(
        path: '/space/time_management/create/availability',
        builder: (context, state) => const CreateAvailabilityView(),
      ),
      GoRoute(
        path: '/space/time_management/scenario/trip/:id',
        builder: (context, state) => TripDetailView(scenarioId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/space/time_management/scenario/event/:id',
        builder: (context, state) => EventDetailView(scenarioId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/space/time_management/scenario/outing/:id',
        builder: (context, state) => OutingDetailView(scenarioId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/space/time_management/create_routine',
        builder: (context, state) => const RoutineDetailView(),
      ),

      // Group Management Routes
      GoRoute(
        path: '/groups/management',
        builder: (context, state) => const GroupManagementHubView(),
      ),
      GoRoute(
        path: '/groups/create',
        builder: (context, state) => const CreateGroupPage(),
      ),
      GoRoute(
        path: '/important',
        builder: (context, state) => const ImportantHubView(),
      ),
      GoRoute(
        path: '/economy/charts',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return EconomyChartsHubView(heroTag: extra?['heroTag'] as String?);
        }
      ),
      GoRoute(
        path: '/investments',
        builder: (context, state) => const InvestmentsHubView(),
      ),
      GoRoute(
        path: '/focus',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return FocusHubView(heroTag: extra?['heroTag'] as String?);
        }
      ),
      GoRoute(
        path: '/habits',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return HabitHubView(heroTag: extra?['heroTag'] as String?);
        }
      ),

      // Group detail
      GoRoute(
        path: '/groups/:id',
        builder: (context, state) {
          final groupId = state.pathParameters['id']!;
          return GroupDetailPage(groupId: groupId);
        },
      ),

      // Invite member to group
      GoRoute(
        path: '/groups/:id/invite',
        builder: (context, state) {
          final groupId = state.pathParameters['id']!;
          final groupName = state.uri.queryParameters['name'] ?? 'Gruppo';
          return InviteMemberPage(groupId: groupId, groupName: groupName);
        },
      ),

      // Pending invites
      GoRoute(
        path: '/invites/pending',
        builder: (context, state) => const PendingInvitesPage(),
      ),

      // LifeOS Routes (Living Core Step 2 & 3.2)
      GoRoute(
        path: '/life_os',
        builder: (context, state) => const LifeOsCenterView(),
      ),
      GoRoute(
        path: '/life_os/explore',
        builder: (context, state) {
          final roleParam = state.uri.queryParameters['role'];
          SemanticRole? initialRole;
          if (roleParam != null) {
            for (final r in SemanticRole.values) {
              if (r.name == roleParam) {
                initialRole = r;
                break;
              }
            }
          }
          return LifeOsExplorerView(initialRole: initialRole);
        },
      ),
      GoRoute(
        path: '/life_os/customize',
        builder: (context, state) => const CustomizeLifeOsView(),
      ),
      GoRoute(
        path: '/life_os/capture_bubble',
        builder: (context, state) => const CaptureBubbleView(),
      ),
      GoRoute(
        path: '/life_os/entity/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final initial = state.extra as LifeEntity?;
          return EntityVitrineView(entityId: id, initialEntity: initial);
        },
      ),
      // One MetaEntità of an entity, on the item given by `item`
      GoRoute(
        path: '/life_os/entity/:id/meta/:kind',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final kind = MetaEntityKind.values.asNameMap()[state.pathParameters['kind']];
          if (kind == null) return EntityVitrineView(entityId: id);
          return BlocProvider(
            create: (_) => EntityVitrineView.createCubit(id, initialEntity: state.extra as LifeEntity?),
            child: MetaEntityView(
              kind: kind,
              highlightId: state.uri.queryParameters['item'],
              onOpenEntity: () => context.push('/life_os/entity/$id'),
            ),
          );
        },
      ),
    ],
  );
}

/// Refresh notifier that listens to Supabase auth state changes
/// Only notifies GoRouter when the authenticated status actually flips
/// (avoids spurious route refreshes on background tokenRefreshed events).
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<AuthState> stream) {
    _wasAuthenticated = Supabase.instance.client.auth.currentSession != null;
    _subscription = stream.asBroadcastStream().listen((authState) {
      final isAuthenticated = authState.session != null;
      if (isAuthenticated != _wasAuthenticated) {
        _wasAuthenticated = isAuthenticated;
        notifyListeners();
      }
    });
  }

  late bool _wasAuthenticated;
  late final StreamSubscription<AuthState> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
