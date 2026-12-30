import 'package:flutter/material.dart';

/// What the capture bar can create, in the order of the grid. Each one has its
/// own way of reading the text and its own chips; [seed] is the free thought of
/// always.
enum CaptureKind {
  seed(label: 'Seme', icon: Icons.eco_outlined, color: Color(0xFF8B5CF6)),
  task(
    label: 'Task',
    icon: Icons.task_alt_rounded,
    color: Color(0xFF06B6D4),
    list: CaptureListType(documentType: 'todo', itemTable: 'tasks', newTitle: 'Task'),
    canOpen: true,
  ),
  event(
    label: 'Evento',
    icon: Icons.event_rounded,
    color: Color(0xFFEC4899),
    list: CaptureListType(documentType: 'time_scenario', itemTable: 'time_scenarios'),
    canOpen: true,
  ),
  product(
    label: 'Prodotto',
    icon: Icons.shopping_cart_outlined,
    color: Color(0xFF10B981),
    list: CaptureListType(
      documentType: 'shopping_list',
      itemTable: 'shopping_list_items',
      newTitle: 'Spesa',
    ),
  ),
  expense(
    label: 'Spesa',
    icon: Icons.payments_outlined,
    color: Color(0xFF6366F1),
    canOpen: true,
  ),
  income(
    label: 'Entrata',
    icon: Icons.savings_outlined,
    color: Color(0xFF84CC16),
  ),
  note(
    label: 'Nota',
    icon: Icons.note_add_rounded,
    color: Color(0xFFF59E0B),
    list: CaptureListType(documentType: 'note', itemTable: 'note_items'),
    canOpen: true,
  ),
  resource(
    label: 'Link',
    icon: Icons.link_rounded,
    color: Color(0xFF3B82F6),
    list: CaptureListType(
      documentType: 'resource_list',
      itemTable: 'resource_items',
      newTitle: 'Risorse',
    ),
    canOpen: true,
  ),
  asterisk(
    label: 'Asterisco',
    icon: Icons.star_outline_rounded,
    color: Color(0xFFEAB308),
    list: CaptureListType(
      documentType: 'asterisk',
      itemTable: 'asterisk_items',
      newTitle: 'Asterischi',
    ),
  );

  const CaptureKind({
    required this.label,
    required this.icon,
    required this.color,
    this.list,
    this.canOpen = false,
  });

  /// Shown to the user; the stored one is the name of the value.
  final String label;
  final IconData icon;
  final Color color;

  /// Where its items go; null for what does not live in a list.
  final CaptureListType? list;

  /// Whether what was stored is worth opening right after.
  final bool canOpen;

  /// Whether each one is a document by itself, kept in a folder instead of a list.
  bool get hasFolder => this == note;

  /// Whether each one is a document by itself, with a single thing in it.
  bool get isDocument => this == note || this == event;

  /// Money coming in or going out: it lives in no list.
  bool get isMovement => this == expense || this == income;

  /// Where its rows are written.
  String get table => switch (this) {
        expense => 'expenses',
        income => 'incomes',
        _ => list!.itemTable,
      };

  /// A kind written by another version of the app is read as a seed, which
  /// keeps the text.
  static CaptureKind parse(Object? name) => values.asNameMap()[name] ?? seed;
}

/// The documents holding the items of a kind, and the tables they are in.
class CaptureListType {
  final String documentType;
  final String itemTable;

  /// Title of the list created when there is none; null where a new document
  /// is created every time.
  final String? newTitle;

  const CaptureListType({
    required this.documentType,
    required this.itemTable,
    this.newTitle,
  });
}
