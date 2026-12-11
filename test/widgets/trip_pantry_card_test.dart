import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/widgets/trip_pantry_card.dart';
import 'package:solducci/models/space_items.dart';

void main() {
  final now = DateTime(2026, 12, 12);
  PantryItem item(String id, String name) =>
      PantryItem(id: id, documentId: 'pantry-1', name: name, createdAt: now, updatedAt: now);

  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('without a pantry shows only the activate button', (tester) async {
    var opened = 0;
    await tester.pumpWidget(wrap(TripPantryCard(
      pantryDocumentId: null,
      isBusy: false,
      onOpenOrCreate: () => opened++,
    )));

    expect(find.byKey(const Key('ghost_pantry_open_btn')), findsNothing);
    expect(find.byKey(const Key('pantry_quick_add_field')), findsNothing);
    await tester.tap(find.byKey(const Key('ghost_pantry_action_btn')));
    expect(opened, 1);
  });

  testWidgets('previews items, opens from header and quick-adds', (tester) async {
    final controller = StreamController<List<PantryItem>>();
    final added = <String>[];
    var opened = 0;

    await tester.pumpWidget(wrap(TripPantryCard(
      pantryDocumentId: 'pantry-1',
      isBusy: false,
      onOpenOrCreate: () => opened++,
      watchItems: (_) => controller.stream,
      addItem: (docId, name) async => added.add('$docId:$name'),
    )));

    controller.add([
      for (var i = 0; i < 7; i++) item('i$i', 'Elemento $i'),
    ]);
    await tester.pump();

    expect(find.byKey(const Key('pantry_preview_i0')), findsOneWidget);
    expect(find.byKey(const Key('pantry_preview_i5')), findsNothing);
    expect(find.text('+2 altri elementi'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ghost_pantry_open_btn')));
    expect(opened, 1);

    await tester.enterText(find.byKey(const Key('pantry_quick_add_field')), '  Crema solare ');
    await tester.tap(find.byKey(const Key('pantry_quick_add_btn')));
    await tester.pump();

    expect(added, ['pantry-1:Crema solare']);
    expect(find.text('Crema solare'), findsNothing); // field cleared

    await controller.close();
  });
}
