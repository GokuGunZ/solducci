import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:solducci/features/investments/widgets/allocation_drift_dual_ring.dart';
import 'package:solducci/features/investments/widgets/asset_price_timeline_chart.dart';
import 'package:solducci/features/investments/widgets/portfolio_performance_banner_chart.dart';
import 'package:solducci/models/asset_class.dart';
import 'package:solducci/models/asset_price_snapshot.dart';
import 'package:solducci/models/investment_asset.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
  });

  group('Milestone 2 Investment Charts Widget Tests', () {
    final sampleAssets = [
      InvestmentAsset(
        id: 'a1',
        portfolioId: 'p1',
        name: 'VWCE',
        assetClass: AssetClass.etf,
        totalQuantity: 10,
        investedCapital: 1000.0,
        currentPrice: 120.0,
        createdAt: DateTime.now().subtract(const Duration(days: 40)),
      ),
      InvestmentAsset(
        id: 'a2',
        portfolioId: 'p1',
        name: 'BTC',
        assetClass: AssetClass.crypto,
        totalQuantity: 0.05,
        investedCapital: 500.0,
        currentPrice: 12000.0,
        createdAt: DateTime.now().subtract(const Duration(days: 10)),
      ),
    ];

    testWidgets('PortfolioPerformanceBannerChart renders values and opens timeframe wheel',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: PortfolioPerformanceBannerChart(
              assets: sampleAssets,
              totalValue: 1800.0,
              investedCapital: 1500.0,
              totalDividends: 25.0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('€ 1800.00'), findsOneWidget);
      expect(find.text('P&L: +€ 300.00'), findsOneWidget);
      expect(find.text('MAX'), findsOneWidget);

      await tester.tap(find.text('MAX'));
      await tester.pumpAndSettle();
      expect(find.text('1A'), findsOneWidget);
      expect(find.text('YTD'), findsOneWidget);
    });

    testWidgets('AllocationDriftDualRing renders interactive legend and drift',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: AllocationDriftDualRing(
              allocationMap: const {
                AssetClass.etf: 1200.0,
                AssetClass.crypto: 600.0,
              },
              targetAllocation: const {
                AssetClass.etf: 70.0,
                AssetClass.crypto: 30.0,
              },
              totalValue: 1800.0,
              onEditTargets: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ASSET ALLOCATION & TARGET DRIFT'), findsOneWidget);
      expect(find.text('ETF'), findsOneWidget);
      expect(find.text('Criptovalute'), findsOneWidget);
    });

    testWidgets('AssetPriceTimelineChart renders PMC pill and price',
        (tester) async {
      final history = [
        AssetPriceSnapshot(
          id: 's1',
          assetId: 'a1',
          price: 95.0,
          source: 'purchase',
          timestamp: DateTime.now().subtract(const Duration(days: 20)),
        ),
        AssetPriceSnapshot(
          id: 's2',
          assetId: 'a1',
          price: 120.0,
          source: 'manual',
          timestamp: DateTime.now(),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF09090B),
            body: AssetPriceTimelineChart(
              asset: sampleAssets.first,
              history: history,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('€ 120.00'), findsOneWidget);
      expect(find.text('PMC € 100.00'), findsOneWidget);
    });
  });
}
