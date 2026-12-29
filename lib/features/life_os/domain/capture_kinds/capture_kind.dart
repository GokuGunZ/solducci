import 'package:flutter/material.dart';

/// What the capture bar can create. Each one has its own way of reading the
/// text and its own chips; [seed] is the free thought of always.
enum CaptureKind {
  seed(label: 'Seme', icon: Icons.eco_outlined, color: Color(0xFF8B5CF6)),
  resource(
    label: 'Link',
    icon: Icons.link_rounded,
    color: Color(0xFF3B82F6),
    list: CaptureListType(
      documentType: 'resource_list',
      itemTable: 'resource_items',
      newTitle: 'Risorse',
    ),
  );

  const CaptureKind({required this.label, required this.icon, required this.color, this.list});

  /// Shown to the user; the stored one is the name of the value.
  final String label;
  final IconData icon;
  final Color color;

  /// Where its items go; null for what does not live in a list.
  final CaptureListType? list;

  /// A kind written by another version of the app is read as a seed, which
  /// keeps the text.
  static CaptureKind parse(Object? name) => values.asNameMap()[name] ?? seed;
}

/// The lists holding the items of a kind, and the tables they are in.
class CaptureListType {
  final String documentType;
  final String itemTable;

  /// Title of the list created when there is none.
  final String newTitle;

  const CaptureListType({
    required this.documentType,
    required this.itemTable,
    required this.newTitle,
  });
}
