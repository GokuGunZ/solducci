import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';

/// Chooses the list something goes in, or names a new one. For notes, the folder.
class CaptureListSheet extends StatefulWidget {
  final CaptureController controller;
  const CaptureListSheet._(this.controller);

  /// Null when closed without choosing.
  static Future<CaptureList?> show(BuildContext context, CaptureController controller) =>
      showModalBottomSheet<CaptureList>(
        context: context,
        backgroundColor: const Color(0xFF18181B),
        isScrollControlled: true,
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        builder: (context) => CaptureListSheet._(controller),
      );

  @override
  State<CaptureListSheet> createState() => _CaptureListSheetState();
}

class _CaptureListSheetState extends State<CaptureListSheet> {
  final _name = TextEditingController();
  bool _naming = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    final title = _name.text.trim();
    if (title.isNotEmpty) Navigator.of(context).pop(CaptureList(title: title));
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final folders = controller.kind.hasFolder;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final list in [if (folders) CaptureList.noFolder, ...controller.lists])
              ListTile(
                leading: Icon(folders ? Icons.folder_outlined : controller.kind.icon,
                    color: controller.kind.color),
                title: Text(list.title, style: const TextStyle(color: Colors.white)),
                trailing: list.id == controller.captureList?.id
                    ? Icon(Icons.check_rounded, color: controller.kind.color)
                    : null,
                onTap: () => Navigator.of(context).pop(list),
              ),
            if (controller.listsStatus == LoadStatus.loading)
              ListTile(
                title: Text(folders ? 'Carico le cartelle…' : 'Carico le liste…',
                    style: const TextStyle(color: Colors.white54)),
              ),
            if (controller.listsStatus == LoadStatus.failed)
              ListTile(
                title: Text(folders ? 'Cartelle non disponibili' : 'Liste non disponibili',
                    style: const TextStyle(color: Colors.white54)),
                trailing: TextButton(
                  onPressed: controller.reloadLists,
                  child: const Text('Riprova'),
                ),
              ),
            if (_naming)
              ListTile(
                leading: const Icon(Icons.add_rounded, color: Colors.white70),
                title: TextField(
                  key: const Key('new_capture_list'),
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _create(),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: folders ? 'Nome della cartella' : 'Nome della lista',
                    hintStyle: const TextStyle(color: Colors.white38),
                  ),
                ),
                trailing: TextButton(onPressed: _create, child: const Text('Usa')),
              )
            else
              ListTile(
                leading: const Icon(Icons.add_rounded, color: Colors.white70),
                title: Text(folders ? 'Nuova cartella' : 'Nuova lista',
                    style: const TextStyle(color: Colors.white)),
                onTap: () => setState(() => _naming = true),
              ),
          ],
        ),
      ),
    );
  }
}
