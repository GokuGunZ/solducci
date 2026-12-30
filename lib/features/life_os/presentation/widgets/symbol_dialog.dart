import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';

/// A dialog with one field that has the capture symbols. It closes only when
/// what was written is stored, otherwise the text stays there.
class SymbolDialog extends StatefulWidget {
  final String title;

  /// Makes the input of the field, which the dialog disposes of.
  final SymbolInput Function() input;
  final Future<bool> Function(SeedSubmission submission) store;
  final String hint;
  final String saveLabel;

  /// The entity changed; null when one is created.
  final String? targetName;
  final Key? fieldKey;
  final Key? saveKey;

  const SymbolDialog({
    super.key,
    required this.title,
    required this.input,
    required this.store,
    required this.hint,
    this.saveLabel = 'Salva',
    this.targetName,
    this.fieldKey,
    this.saveKey,
  });

  @override
  State<SymbolDialog> createState() => _SymbolDialogState();
}

class _SymbolDialogState extends State<SymbolDialog> {
  late final SymbolInput _input = widget.input();
  bool _failed = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_input.isBusy) return;
    if (!_input.isEdit && _input.isEmpty) return;
    setState(() => _failed = false);
    final stored = _input.isUnchanged || await _input.send(widget.store);
    if (!mounted) return;
    if (stored) {
      Navigator.pop(context, true);
    } else {
      setState(() => _failed = !_input.mustChoose);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF18181B),
      title: Text(widget.title, style: const TextStyle(color: Colors.white, fontSize: 16)),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SymbolField(
                input: _input,
                targetName: widget.targetName,
                fieldKey: widget.fieldKey,
                autofocus: true,
                minLines: 1,
                maxLines: 6,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: const TextStyle(color: Colors.white38),
                ),
              ),
              if (_failed)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Non salvato del tutto. Il testo è ancora qui: riprova.',
                    style: TextStyle(color: Colors.redAccent, fontSize: 12.5),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        TextButton(key: widget.saveKey, onPressed: _save, child: Text(widget.saveLabel)),
      ],
    );
  }
}
