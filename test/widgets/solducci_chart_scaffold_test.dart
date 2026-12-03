import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/widgets/charts/solducci_chart_scaffold.dart';

void main() {
  group('SolducciChartScaffold v2 Widget Tests', () {
    testWidgets('Renders viewport pan bar when totalPointCount > pointCount and pans on drag',
        (tester) async {
      int currentWindowStart = 10;
      int selectedIndex = 5;
      bool zeroCrossedCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: StatefulBuilder(
              builder: (context, setState) {
                return SolducciChartScaffold(
                  pointCount: 20,
                  totalPointCount: 50,
                  windowStart: currentWindowStart,
                  selectedIndex: selectedIndex,
                  zoomLabels: const ['Mesi', 'Settimane', 'Giorni'],
                  zoomIndex: 2,
                  onWindowStartChanged: (next) {
                    setState(() => currentWindowStart = next);
                  },
                  isZeroCrossing: (prev, curr) {
                    zeroCrossedCalled = true;
                    return prev != curr;
                  },
                  onSelectedIndexChanged: (idx) {
                    setState(() => selectedIndex = idx);
                  },
                  onZoomIndexChanged: (_) {},
                  canvasBuilder: (context, width, morph) =>
                      SizedBox(width: width, height: 300),
                );
              },
            ),
          ),
        ),
      );

      // Scrubbing on the canvas triggers isZeroCrossing & updates selectedIndex
      await tester.drag(find.byType(SolducciChartScaffold), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(zeroCrossedCalled, isTrue);

      // Pan bar is positioned at bottom-left; dragging right increases or moves windowStart
      final panBarFinder = find.byWidgetPredicate(
        (w) => w is Container && w.constraints?.maxHeight == 18,
      );
      expect(panBarFinder, findsOneWidget);
      await tester.drag(panBarFinder, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(currentWindowStart, isNot(equals(10)));
    });
  });
}
