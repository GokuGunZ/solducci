import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/external_capture/feedback_form.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// What users have sent. Only for the accounts the database lets read it.
class FeedbackBoardView extends StatefulWidget {
  final FeedbackBoard board;
  const FeedbackBoardView({super.key, required this.board});

  @override
  State<FeedbackBoardView> createState() => _FeedbackBoardViewState();
}

class _FeedbackBoardViewState extends State<FeedbackBoardView> {
  static const _limit = 200;

  bool _resolved = false;

  /// Null while loading.
  List<ReceivedFeedback>? _items;
  String? _failure;
  final Set<String> _working = {};
  int _loading = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loading = ++_loading;
    List<ReceivedFeedback>? items;
    String? failure;
    try {
      if (await widget.board.canRead()) {
        items = await widget.board.list(resolved: _resolved, limit: _limit);
      } else {
        failure = 'Questa pagina è riservata.';
      }
    } catch (e) {
      debugPrint('Feedback not loaded: $e');
      failure = 'Non riesco a caricare le segnalazioni.';
    }
    if (!mounted || loading != _loading) return;
    setState(() {
      _items = items;
      _failure = failure;
    });
  }

  void _show(bool resolved) {
    if (resolved == _resolved) return;
    setState(() {
      _resolved = resolved;
      _items = null;
      _failure = null;
    });
    _load();
  }

  Future<void> _move(ReceivedFeedback item) async {
    final messenger = ScaffoldMessenger.of(context);
    final to = !_resolved;
    setState(() => _working.add(item.id));
    try {
      await widget.board.setResolved(item.id, to);
      _items = _items?.where((i) => i.id != item.id).toList();
    } catch (e) {
      debugPrint('Feedback not changed: $e');
      messenger.showSnackBar(const SnackBar(content: Text('Non salvato. Riprova.')));
    }
    if (mounted) setState(() => _working.remove(item.id));
  }

  Future<void> _copy(ReceivedFeedback item) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(
      text: [
        '${item.kind.label} · ${_date(item)} · ${item.sender}',
        '',
        item.message,
        '',
        for (final (label, value) in feedbackDetails(item.context)) '$label: $value',
      ].join('\n'),
    ));
    messenger.showSnackBar(const SnackBar(content: Text('Copiata')));
  }

  static String _date(ReceivedFeedback item) =>
      DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const SolducciAppBar(titleText: 'Segnalazioni', showContextSwitcher: false),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Da vedere')),
                ButtonSegment(value: true, label: Text('Risolte')),
              ],
              selected: {_resolved},
              onSelectionChanged: (chosen) => _show(chosen.single),
            ),
          ),
          Expanded(child: RefreshIndicator(onRefresh: _load, child: _buildList())),
        ],
      ),
    );
  }

  Widget _buildList() {
    final items = _items;
    final message = _failure ??
        (items != null && items.isEmpty
            ? (_resolved ? 'Nessuna segnalazione risolta.' : 'Nessuna segnalazione da vedere.')
            : null);
    if (message == null && items == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      // Can be pulled down even when almost empty
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        if (message != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        if (message == null) ...[
          for (final item in items!) _buildItem(item),
          if (items.length == _limit)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Sono mostrate solo le ultime $_limit.', textAlign: TextAlign.center),
            ),
        ],
      ],
    );
  }

  Widget _buildItem(ReceivedFeedback item) {
    return Card(
      key: ValueKey(item.id),
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(item.kind.icon, color: item.kind.color, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.kind.label,
                    style: TextStyle(color: item.kind.color, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(_date(item), style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(item.message),
            const SizedBox(height: 8),
            Text(item.sender, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ExpansionTile(
              title: const Text('Dettagli', style: TextStyle(fontSize: 13)),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [FeedbackDetails(item.context)],
            ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => _copy(item), child: const Text('Copia')),
                TextButton(
                  onPressed: _working.contains(item.id) ? null : () => _move(item),
                  child: Text(_resolved ? 'Riapri' : 'Segna come risolta'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
