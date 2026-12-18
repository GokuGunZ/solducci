import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/views/expense_list.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) {
    return tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  }

  testWidgets('full error offers a retry that calls back', (tester) async {
    var retries = 0;
    await pump(
      tester,
      ExpenseLoadError(onRetry: () => retries++, accentColor: Colors.green),
    );

    expect(find.text('Impossibile caricare le spese'), findsOneWidget);
    expect(find.textContaining('Nessuna spesa'), findsNothing);

    await tester.tap(find.text('Riprova'));
    expect(retries, 1);
  });

  testWidgets('compact banner says when cached data may be stale', (tester) async {
    await pump(
      tester,
      ExpenseLoadError(
        onRetry: () {},
        accentColor: Colors.green,
        compact: true,
        showingCachedData: true,
      ),
    );
    expect(find.textContaining('potrebbero non essere aggiornate'), findsOneWidget);
    expect(find.text('Riprova'), findsOneWidget);
  });

  testWidgets('compact banner without cache says nothing could be loaded', (tester) async {
    await pump(
      tester,
      ExpenseLoadError(onRetry: () {}, accentColor: Colors.green, compact: true),
    );
    expect(find.text('Impossibile caricare le spese'), findsOneWidget);
  });
}
