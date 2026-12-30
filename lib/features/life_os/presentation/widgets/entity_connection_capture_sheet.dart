import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';

/// A selectable connection type in [EntityConnectionCaptureSheet]: either a
/// standard [RelationType] or a property/collection defined on the parent's nature.
class ConnectionTypeOption {
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final RelationType relationType;
  final PropertyTemplate? propertyTemplate;

  const ConnectionTypeOption({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.relationType,
    this.propertyTemplate,
  });

  bool get isList => propertyTemplate?.isList ?? false;
  SemanticRole? get targetRole => propertyTemplate?.targetRole;

  Map<String, dynamic> get metadata {
    final prop = propertyTemplate;
    if (prop == null) return const {};
    return {
      'property_key': prop.key,
      'property_label': prop.label,
      'is_collection': prop.isList,
      if (prop.targetRole != null) 'target_role': prop.targetRole!.name,
    };
  }

  static List<ConnectionTypeOption> buildOptions({
    required SemanticRole parentRole,
    required List<PropertyTemplate> roleTemplates,
  }) {
    final options = <ConnectionTypeOption>[
      for (final t in roleTemplates)
        ConnectionTypeOption(
          id: 'prop:${t.key}',
          label: t.label,
          subtitle: t.isList
              ? 'Lista${t.targetRole != null ? " di ${LifeOsRoleStyle.roleLabel(t.targetRole!)}" : ""}'
              : 'Proprietà di ${LifeOsRoleStyle.roleLabel(parentRole)}',
          icon: t.targetRole != null
              ? LifeOsRoleStyle.roleIcon(t.targetRole!)
              : (t.isList ? Icons.collections_bookmark_rounded : Icons.label_outline_rounded),
          color: t.targetRole != null
              ? LifeOsRoleStyle.roleColor(t.targetRole!)
              : AppTheme.primary,
          relationType: RelationType.relatesTo,
          propertyTemplate: t,
        ),
      const ConnectionTypeOption(
        id: 'rel:relatesTo',
        label: 'Collegato a',
        subtitle: 'Connessione bilaterale generica',
        icon: Icons.link_rounded,
        color: AppTheme.primary,
        relationType: RelationType.relatesTo,
      ),
      const ConnectionTypeOption(
        id: 'rel:partOf',
        label: 'Figlio / Parte di',
        subtitle: 'Appartiene alla gerarchia di questo nodo',
        icon: Icons.subdirectory_arrow_right_rounded,
        color: Color(0xFF10B981),
        relationType: RelationType.partOf,
      ),
      const ConnectionTypeOption(
        id: 'rel:requires',
        label: 'Richiede',
        subtitle: 'Dipendenza necessaria',
        icon: Icons.lock_outline_rounded,
        color: Color(0xFFF59E0B),
        relationType: RelationType.requires,
      ),
      const ConnectionTypeOption(
        id: 'rel:influences',
        label: 'Influenza',
        subtitle: 'Impatta o orienta questo elemento',
        icon: Icons.bolt_rounded,
        color: Color(0xFF3B82F6),
        relationType: RelationType.influences,
      ),
      const ConnectionTypeOption(
        id: 'rel:contextFor',
        label: 'Contesto per',
        subtitle: 'Fornisce sfondo o contesto',
        icon: Icons.layers_outlined,
        color: Color(0xFF8B5CF6),
        relationType: RelationType.contextFor,
      ),
      const ConnectionTypeOption(
        id: 'rel:fundedBy',
        label: 'Finanziato da',
        subtitle: 'Legame economico o risorse',
        icon: Icons.account_balance_wallet_outlined,
        color: Color(0xFFEC4899),
        relationType: RelationType.fundedBy,
      ),
    ];
    return options;
  }
}

/// Result returned when the user picks an existing entity or creates a new one.
class ConnectionCaptureResult {
  final LifeEntity? existingEntity;
  final String? newTitle;

  /// The same text with its names and its identity.
  final SeedSubmission? submission;
  final SemanticRole newRole;
  final ConnectionTypeOption option;

  const ConnectionCaptureResult.existing({
    required LifeEntity entity,
    required this.option,
  })  : existingEntity = entity,
        newTitle = null,
        submission = null,
        newRole = SemanticRole.seed;

  const ConnectionCaptureResult.create({
    required String title,
    required this.newRole,
    required this.option,
    this.submission,
  })  : existingEntity = null,
        newTitle = title;
}

/// Seed-inbox-style modal sheet for adding a connection from [parentEntity],
/// with a clickable connection-type pill (supporting both standard relations
/// and nature-specific property/collection links).
class EntityConnectionCaptureSheet extends StatefulWidget {
  final LifeEntity parentEntity;
  final List<LifeEntity> candidateEntities;
  final List<PropertyTemplate> roleTemplates;
  final String? initialOptionId;
  final SymbolSource? source;

  /// Creates the entity before the sheet closes; on false it stays open with
  /// the text. Without it, whoever opened the sheet creates it.
  final Future<bool> Function(ConnectionCaptureResult result)? onCreate;

  const EntityConnectionCaptureSheet({
    super.key,
    required this.parentEntity,
    required this.candidateEntities,
    required this.roleTemplates,
    this.initialOptionId,
    this.source,
    this.onCreate,
  });

  static Future<ConnectionCaptureResult?> show(
    BuildContext context, {
    required LifeEntity parentEntity,
    required List<LifeEntity> candidateEntities,
    required List<PropertyTemplate> roleTemplates,
    String? initialOptionId,
    SymbolSource? source,
    Future<bool> Function(ConnectionCaptureResult result)? onCreate,
  }) {
    return showModalBottomSheet<ConnectionCaptureResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EntityConnectionCaptureSheet(
        parentEntity: parentEntity,
        candidateEntities: candidateEntities,
        roleTemplates: roleTemplates,
        initialOptionId: initialOptionId,
        source: source,
        onCreate: onCreate,
      ),
    );
  }

  @override
  State<EntityConnectionCaptureSheet> createState() =>
      _EntityConnectionCaptureSheetState();
}

class _EntityConnectionCaptureSheetState
    extends State<EntityConnectionCaptureSheet> {
  late final _input = SymbolInput.create(widget.source);
  bool _failed = false;
  late final List<ConnectionTypeOption> _options;
  late ConnectionTypeOption _selectedOption;
  late SemanticRole _newEntityRole;
  bool _showTypePicker = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _input.text.addListener(_onText);
    _options = ConnectionTypeOption.buildOptions(
      parentRole: widget.parentEntity.semanticRole,
      roleTemplates: widget.roleTemplates,
    );
    _selectedOption = _options.firstWhere(
      (o) => o.id == widget.initialOptionId,
      orElse: () => _options.firstWhere(
        (o) => o.id == 'rel:relatesTo',
        orElse: () => _options.first,
      ),
    );
    _newEntityRole = _selectedOption.targetRole ?? SemanticRole.seed;
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _onText() {
    if (_input.text.text != _query) setState(() => _query = _input.text.text);
  }

  Future<void> _create() async {
    ConnectionCaptureResult? result;
    final created = await _input.send((submission) async {
      final wanted = result = ConnectionCaptureResult.create(
        title: submission.text,
        submission: submission,
        newRole: _newEntityRole,
        option: _selectedOption,
      );
      return await widget.onCreate?.call(wanted) ?? true;
    });
    if (!mounted) return;
    if (created) {
      Navigator.of(context).pop(result);
    } else {
      setState(() => _failed = !_input.mustChoose);
    }
  }

  void _selectOption(ConnectionTypeOption option) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedOption = option;
      _showTypePicker = false;
      if (option.targetRole != null) {
        _newEntityRole = option.targetRole!;
      }
    });
  }

  List<LifeEntity> get _filteredCandidates {
    final q = _query.trim().toLowerCase();
    final targetRole = _selectedOption.targetRole;
    final list = widget.candidateEntities.where((e) {
      if (e.id == widget.parentEntity.id) return false;
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q);
    }).toList();

    if (targetRole != null) {
      list.sort((a, b) {
        final aMatch = a.semanticRole == targetRole ? 0 : 1;
        final bMatch = b.semanticRole == targetRole ? 0 : 1;
        return aMatch.compareTo(bMatch);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final candidates = _filteredCandidates;
    final trimmed = _query.trim();
    _input.role = _newEntityRole;

    return Container(
      margin: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF141418),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Header + Tappable Connection Type Pill
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Collega a "${widget.parentEntity.title}"',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const Key('connection_type_pill'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showTypePicker = !_showTypePicker);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _selectedOption.color.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: _selectedOption.color.withOpacity(0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_selectedOption.icon,
                              size: 14, color: _selectedOption.color),
                          const SizedBox(width: 6),
                          Text(
                            _selectedOption.label,
                            style: TextStyle(
                              color: _selectedOption.color,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _showTypePicker
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: _selectedOption.color,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              if (_showTypePicker) ...[
                const SizedBox(height: 10),
                _buildTypePicker(),
              ],

              const SizedBox(height: 12),

              // Seed-inbox style input
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C22),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _selectedOption.color.withOpacity(0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: 18, color: _selectedOption.color),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SymbolField(
                        fieldKey: const Key('connection_capture_input'),
                        input: _input,
                        minLines: 1,
                        maxLines: 4,
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.send,
                        autofocus: true,
                        style: const TextStyle(color: Colors.white, fontSize: 15),
                        decoration: InputDecoration(
                          hintText: _selectedOption.targetRole != null
                              ? 'Nuova ${LifeOsRoleStyle.roleLabel(_selectedOption.targetRole!)} o cerca esistente...'
                              : 'Scrivi un seme/entità o cerca...',
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
                          border: InputBorder.none,
                        ),
                        onSubmitted: (_) => _create(),
                      ),
                    ),
                    if (trimmed.isNotEmpty)
                      IconButton(
                        key: const Key('connection_capture_submit'),
                        icon: Icon(Icons.arrow_upward_rounded,
                            color: _selectedOption.color),
                        onPressed: _create,
                      ),
                  ],
                ),
              ),

              if (_failed)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Non salvato del tutto. Il testo è ancora qui: riprova.',
                    style: TextStyle(color: AppTheme.error, fontSize: 12.5),
                  ),
                ),

              // Create new entity quick action + Nature selector
              if (trimmed.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _selectedOption.color.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _selectedOption.color.withOpacity(0.28),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        key: const Key('create_and_connect_btn'),
                        onTap: _create,
                        child: Row(
                          children: [
                            Icon(Icons.add_circle_outline_rounded,
                                size: 18, color: _selectedOption.color),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Crea "$trimmed" e collega (${_selectedOption.label})',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: SemanticRole.values.map((role) {
                            final selected = role == _newEntityRole;
                            final roleColor = LifeOsRoleStyle.roleColor(role);
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(LifeOsRoleStyle.roleLabel(role)),
                                selected: selected,
                                onSelected: (_) =>
                                    setState(() => _newEntityRole = role),
                                selectedColor: roleColor.withOpacity(0.28),
                                backgroundColor: const Color(0xFF18181D),
                                labelStyle: TextStyle(
                                  color: selected ? roleColor : Colors.white60,
                                  fontSize: 11,
                                  fontWeight: selected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(
                                  color: selected
                                      ? roleColor.withOpacity(0.6)
                                      : Colors.white12,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Existing entities list
              if (candidates.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  trimmed.isEmpty ? 'ENTITÀ ESISTENTI' : 'CORRISPONDENZE',
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: candidates.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (context, index) {
                      final target = candidates[index];
                      final roleColor =
                          LifeOsRoleStyle.roleColor(target.semanticRole);
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        tileColor: const Color(0xFF1B1B21),
                        leading: Icon(
                          LifeOsRoleStyle.roleIcon(target.semanticRole),
                          color: roleColor,
                          size: 18,
                        ),
                        title: Text(
                          target.title,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          LifeOsRoleStyle.roleLabel(target.semanticRole),
                          style: TextStyle(
                              color: roleColor.withOpacity(0.85), fontSize: 11),
                        ),
                        trailing: Icon(Icons.add_link_rounded,
                            color: _selectedOption.color, size: 18),
                        onTap: () => Navigator.of(context).pop(
                          ConnectionCaptureResult.existing(
                            entity: target,
                            option: _selectedOption,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypePicker() {
    final propertyOptions =
        _options.where((o) => o.propertyTemplate != null).toList();
    final relationOptions =
        _options.where((o) => o.propertyTemplate == null).toList();

    return Container(
      constraints: const BoxConstraints(maxHeight: 240),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A20),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          if (propertyOptions.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 6),
              child: Text(
                'PROPRIETÀ & COLLEZIONI (${LifeOsRoleStyle.roleLabel(widget.parentEntity.semanticRole).toUpperCase()})',
                style: const TextStyle(
                  color: Colors.white38,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            for (final opt in propertyOptions) _buildOptionTile(opt),
            const SizedBox(height: 8),
          ],
          const Padding(
            padding: EdgeInsets.only(left: 6, bottom: 6),
            child: Text(
              'TIPOLOGIE DI COLLEGAMENTO',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.9,
              ),
            ),
          ),
          for (final opt in relationOptions) _buildOptionTile(opt),
        ],
      ),
    );
  }

  Widget _buildOptionTile(ConnectionTypeOption opt) {
    final selected = opt.id == _selectedOption.id;
    return InkWell(
      key: Key('connection_option_${opt.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => _selectOption(opt),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? opt.color.withOpacity(0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(opt.icon, size: 17, color: opt.color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    opt.label,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                  Text(
                    opt.subtitle,
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded, size: 16, color: opt.color),
          ],
        ),
      ),
    );
  }
}
