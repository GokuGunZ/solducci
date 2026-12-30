import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';

final _accent = LifeOsSymbol.collection.color;

/// The schema of a collection: its type, the fields it expects of its
/// members, and the fields its members already share (to adopt with a tap).
class CollectionSchemaPanel extends StatelessWidget {
  final CollectionSchema schema;
  final List<SchemaField> suggestions;
  final ValueChanged<CollectionSchema> onChanged;

  const CollectionSchemaPanel({
    super.key,
    required this.schema,
    required this.onChanged,
    this.suggestions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return _Frame(
      key: const Key('collection_schema_panel'),
      title: 'SCHEMA',
      action: '+ Campo',
      actionKey: const Key('schema_add_field'),
      onAction: () async {
        final field = await _askField(context);
        if (field != null) onChanged(schema.withField(field));
      },
      children: [
        GestureDetector(
          key: const Key('schema_type'),
          onTap: () async {
            final name = await _askText(
              context,
              title: 'Tipo di collezione',
              hint: 'Es. User persona, Modulo (vuoto = solo cartella)',
              initial: schema.typeName ?? '',
              allowEmpty: true,
            );
            if (name != null) onChanged(schema.withType(name));
          },
          child: Text(
            schema.typeName == null ? 'Solo cartella · tocca per dare un tipo' : 'Tipo: ${schema.typeName}',
            style: TextStyle(color: schema.typeName == null ? Colors.white38 : Colors.white, fontSize: 12.5),
          ),
        ),
        const SizedBox(height: 8),
        if (schema.fields.isEmpty)
          const Text(
            'Nessun campo: i membri non hanno proprietà attese.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in schema.fields)
                _FieldChip(
                  key: Key('schema_field_${f.key}'),
                  label: f.label,
                  icon: _typeIcon(f.type),
                  onLongPress: () async {
                    final ok = await _confirm(context, 'Togliere "${f.label}" dallo schema?',
                        'Le proprietà già scritte nei membri restano.');
                    if (ok) onChanged(schema.withoutField(f.key));
                  },
                ),
            ],
          ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('In comune tra i membri:', style: TextStyle(color: Colors.white54, fontSize: 11.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in suggestions)
                _FieldChip(
                  key: Key('schema_suggestion_${f.key}'),
                  label: '+ ${f.label}',
                  icon: _typeIcon(f.type),
                  faded: true,
                  onTap: () => onChanged(schema.withField(f)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<SchemaField?> _askField(BuildContext context) async {
    final controller = TextEditingController();
    var type = PropertyType.text;
    return showDialog<SchemaField>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          backgroundColor: const Color(0xFF18181B),
          title: const Text('Nuovo campo', style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('schema_field_label'),
                controller: controller,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Nome, es. Stato o Città natale',
                  hintStyle: TextStyle(color: Colors.white38),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                children: [
                  for (final t in const [PropertyType.text, PropertyType.number, PropertyType.date, PropertyType.url])
                    ChoiceChip(
                      label: Text(_typeLabel(t)),
                      selected: type == t,
                      onSelected: (_) => setState(() => type = t),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
            TextButton(
              key: const Key('schema_field_save'),
              onPressed: () {
                final label = controller.text.trim();
                if (label.isEmpty) return;
                Navigator.pop(ctx, SchemaField.named(label, type: type));
              },
              child: const Text('Aggiungi'),
            ),
          ],
        ),
      ),
    );
  }
}

/// On a member: the fields of its home collection's schema it has no value
/// for yet. Tapping one asks for the value.
class SchemaFieldsToFill extends StatelessWidget {
  final LifeEntity collection;
  final List<SchemaField> missing;
  final Future<bool> Function(SchemaField field, String value) onFill;

  const SchemaFieldsToFill({
    super.key,
    required this.collection,
    required this.missing,
    required this.onFill,
  });

  @override
  Widget build(BuildContext context) {
    if (missing.isEmpty) return const SizedBox.shrink();
    final type = CollectionSchema.of(collection).typeName;
    return _Frame(
      key: const Key('schema_fields_to_fill'),
      title: 'DA COMPLETARE',
      subtitle: type == null ? collection.title : '$type · ${collection.title}',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in missing)
              _FieldChip(
                key: Key('fill_${f.key}'),
                label: f.label,
                icon: _typeIcon(f.type),
                faded: true,
                onTap: () async {
                  final value = await _askText(
                    context,
                    title: f.label,
                    hint: f.type == PropertyType.date ? 'AAAA-MM-GG' : 'Valore',
                    keyboard: f.type == PropertyType.number ? TextInputType.number : TextInputType.text,
                  );
                  if (value != null) await onFill(f, value);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _Frame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? action;
  final Key? actionKey;
  final VoidCallback? onAction;
  final List<Widget> children;

  const _Frame({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.action,
    this.actionKey,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _accent.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schema_outlined, size: 15, color: _accent),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    subtitle!,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _accent, fontSize: 11.5),
                  ),
                ),
              ] else
                const Spacer(),
              if (action != null)
                GestureDetector(
                  key: actionKey,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onAction?.call();
                  },
                  child: Text(
                    action!,
                    style: TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _FieldChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool faded;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _FieldChip({
    super.key,
    required this.label,
    required this.icon,
    this.faded = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: faded ? 0.04 : 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _accent.withValues(alpha: faded ? 0.25 : 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: _accent),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: faded ? Colors.white70 : Colors.white, fontSize: 12.5)),
          ],
        ),
      ),
    );
  }
}

IconData _typeIcon(PropertyType type) => switch (type) {
      PropertyType.number => Icons.numbers_rounded,
      PropertyType.date => Icons.event_rounded,
      PropertyType.url => Icons.link_rounded,
      PropertyType.list => Icons.list_rounded,
      PropertyType.text => Icons.short_text_rounded,
    };

String _typeLabel(PropertyType type) => switch (type) {
      PropertyType.number => 'Numero',
      PropertyType.date => 'Data',
      PropertyType.url => 'Link',
      PropertyType.list => 'Lista',
      PropertyType.text => 'Testo',
    };

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String hint,
  String initial = '',
  bool allowEmpty = false,
  TextInputType keyboard = TextInputType.text,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF18181B),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      content: TextField(
        key: const Key('schema_text_field'),
        controller: controller,
        autofocus: true,
        keyboardType: keyboard,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(hintText: hint, hintStyle: const TextStyle(color: Colors.white38)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
        TextButton(
          key: const Key('schema_text_save'),
          onPressed: () {
            final text = controller.text.trim();
            if (text.isEmpty && !allowEmpty) return;
            Navigator.pop(ctx, text);
          },
          child: const Text('Salva'),
        ),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String title, String body) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF18181B),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      content: Text(body, style: const TextStyle(color: Colors.white70)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Togli')),
      ],
    ),
  );
  return ok == true;
}
