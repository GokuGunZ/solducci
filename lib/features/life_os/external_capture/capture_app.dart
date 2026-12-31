import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/core/config/supabase_config.dart';
import 'package:solducci/core/input/touch_cursor_fix.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/data/repositories/repositories.dart';
import 'package:solducci/features/life_os/data/repositories/supabase_captured_tasks.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/external_capture/bubble_capture_view.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/capture_week.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Starts the capture window. Only what it needs: no Hive, no router, no
/// `ContextManager`, and no `Supabase.initialize`, which would refresh the
/// session on its own.
Future<void> runCaptureApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  installTouchCursorFix();
  await initializeDateFormatting('it_IT', null);
  final config = await SupabaseConfig.load();
  final session = CaptureSession(config: config);
  final client = SupabaseClient(config.url, config.anonKey, accessToken: session.accessToken);
  final controller = CaptureController(
    session: session,
    store: CaptureStore(),
    destinationRepository: CaptureDestinationRepository(client),
    entityRepository: SupabaseLifeEntityRepository(supabase: client),
    relationRepository: SupabaseEntityRelationRepository(supabase: client),
    week: SupabaseCaptureWeek(client),
    gateway: EntityCaptureGateway(client),
    taskStore: SupabaseCapturedTasks(client),
    feedbackSender: SupabaseFeedbackSender(client),
    feedbackOrigin: const BubbleFeedbackOrigin(),
  );
  runApp(CaptureApp(controller: controller));
  await controller.start();
}

class CaptureApp extends StatelessWidget {
  final CaptureController controller;
  const CaptureApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Solducci',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      color: Colors.transparent,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('it', 'IT'), Locale('en', 'US')],
      locale: const Locale('it', 'IT'),
      builder: (context, child) => KeyboardDock(child: child!),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        // Keeps confirmations above the keyboard, which is almost always open here
        resizeToAvoidBottomInset: true,
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => switch (controller.phase) {
            CapturePhase.hidden => const SizedBox.expand(),
            CapturePhase.signedOut => _SignInPrompt(controller: controller),
            CapturePhase.ready => _buildBar(context),
          },
        ),
      ),
    );
  }

  Widget _buildBar(BuildContext context) {
    // Without an icon to grow from only the seed has a bar of its own
    final anchor = controller.anchor ??
        (controller.kind == CaptureKind.seed
            ? null
            : const BubbleAnchor(onRight: true, height: 0.5));
    if (anchor != null) {
      return BubbleCaptureView(
        key: ValueKey(controller.windowId),
        controller: controller,
        anchor: anchor,
        movable: controller.anchor != null,
        destination: CaptureDestinationChip(controller: controller),
        notice: captureNotice(controller),
      );
    }
    return SeedCaptureFlow(
      key: ValueKey(controller.barId),
      initialText: '',
      initialDraft: controller.draft,
      anchorTop: 120,
      availableEntities: controller.entities,
      collections: controller.collections,
      mentionStatus: controller.mentionStatus,
      entityRepository: controller.entityRepository,
      relationRepository: controller.relationRepository,
      targetUserId: controller.userId,
      targetGroupId: controller.groupId,
      host: controller,
      onTextSyncedBack: (_) {},
      onOpenEntity: controller.openEntity,
      onOpenApp: controller.openApp,
      onClose: (_) => controller.close(),
      destination: CaptureDestinationChip(controller: controller),
      notice: captureNotice(controller),
    );
  }
}

/// What the bar has to say: a change it made, or earlier flows not stored.
Widget? captureNotice(CaptureController controller) {
  final failed = controller.failedCount;
  final text = controller.notice ??
      (failed == 0
          ? null
          : failed == 1
              ? 'Una modifica a un flusso precedente non è salvata.'
              : '$failed modifiche a flussi precedenti non sono salvate.');
  if (text == null) return null;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFF27272A),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ),
        if (controller.notice == null)
          TextButton(
            onPressed: controller.retryFailed,
            child: const Text('Riprova', style: TextStyle(fontSize: 12)),
          ),
      ],
    ),
  );
}

/// Where the seed goes; a tap chooses another destination.
class CaptureDestinationChip extends StatelessWidget {
  final CaptureController controller;
  const CaptureDestinationChip({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final personal = controller.groupId == null;
    return Semantics(
      button: true,
      label: 'Destinazione: ${controller.destinationName}. Tocca per cambiare.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _choose(context),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white24),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                personal ? Icons.person_outline_rounded : Icons.group_outlined,
                color: Colors.white70,
                size: 14,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  controller.destinationName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ),
              const Icon(Icons.arrow_drop_down_rounded, color: Colors.white70, size: 16),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context) async {
    // A record, to tell "personal" from closing without a choice
    final choice = await showModalBottomSheet<({String? groupId})>(
      context: context,
      backgroundColor: const Color(0xFF18181B),
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              _option(context, 'Personale', null),
              for (final destination in controller.destinations)
                _option(context, destination.name, destination.groupId),
              if (controller.destinationsStatus == LoadStatus.loading)
                const ListTile(
                  title: Text('Carico i gruppi…', style: TextStyle(color: Colors.white54)),
                ),
              if (controller.destinationsStatus == LoadStatus.failed)
                ListTile(
                  title: const Text(
                    'Gruppi non disponibili',
                    style: TextStyle(color: Colors.white54),
                  ),
                  trailing: TextButton(
                    onPressed: controller.reloadDestinations,
                    child: const Text('Riprova'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) await controller.moveTo(choice.groupId);
  }

  Widget _option(BuildContext context, String name, String? groupId) {
    return ListTile(
      leading: Icon(
        groupId == null ? Icons.person_outline_rounded : Icons.group_outlined,
        color: Colors.white70,
      ),
      title: Text(name, style: const TextStyle(color: Colors.white)),
      trailing: controller.groupId == groupId
          ? const Icon(Icons.check_rounded, color: AppTheme.primary)
          : null,
      onTap: () => Navigator.of(context).pop((groupId: groupId)),
    );
  }
}

class _SignInPrompt extends StatelessWidget {
  final CaptureController controller;
  const _SignInPrompt({required this.controller});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) controller.close();
      },
      child: GestureDetector(
        onTap: controller.close,
        behavior: HitTestBehavior.opaque,
        child: Container(
          color: const Color(0xCC09090B),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.all_inclusive_rounded, color: Color(0xFF8B5CF6), size: 36),
              const SizedBox(height: 12),
              const Text(
                'Per catturare un seme serve l\'accesso.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: controller.openApp,
                child: const Text('Accedi a Solducci'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
