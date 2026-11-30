import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freso_field/planner.dart';
import 'package:freso_field/sale_screen.dart';

void main() {
  final day = DateTime.utc(2026, 11, 30);
  Map<String, dynamic> row(String market, double rate) => {
    'state': 'Uttar Pradesh',
    'district': 'Lucknow',
    'market': market,
    'crop': 'Tomato',
    'variety': 'Other',
    'grade': 'FAQ',
    'date': '2026-11-28',
    'unit': 'INR/quintal',
    'modal': rate,
  };
  test(
    'market groups omit future, conflicting, zero, and incomparable quotes',
    () {
      final rows = [
        row('Near', 2400),
        row('Far', 2600),
        row('Ambiguous', 500),
        row('Ambiguous', 501),
        row('Ambiguous', 500),
        {...row('Wrong date', 2000), 'date': '2026-12-01'},
        {...row('Wrong date', 2000), 'date': '2026-02-30'},
        {...row('Wrong unit', 2000), 'unit': 'INR/kg'},
        row('No price', 0),
        {...row('Wrong grade', 2000), 'grade': 'X'},
      ];
      final group = comparableGroups(rows, today: day).single;
      expect(group.markets.map((q) => q.market), ['Far', 'Near']);
      expect(group.ageDays(day), 2);
    },
  );
  test(
    'net comparison reproduces rupee figures and optional buyer, loss and tied routes',
    () {
      final markets = comparableGroups([
        row('Near', 2400),
        row('Far', 2600),
      ], today: day).single.markets;
      final near = RouteCost(markets.last, 350, 2, 0),
          far = RouteCost(markets.first, 1000, 6, 2);
      final result = compareSale(500, [near, far]);
      expect(result.options.map((r) => r.net), [11410, 10975.6]);
      expect(result.options.last.fee, 244.4);
      expect(result.advantage, 434.4);
      expect(result.breakEven, 2694.32);
      expect(
        compareSale(500, [near, far], farmgate: 24.5).options.first.net,
        12250,
      );
      expect(
        compareSale(500, [
          near,
          RouteCost(markets.first, 1000, 100, 5),
        ]).breakEven,
        isNull,
      );
      final tie = compareSale(10, [
        RouteCost(markets.last, 5, 100, 0),
        RouteCost(markets.first, 5, 100, 0),
      ]);
      expect(tie.winners.length, 2);
      expect(tie.options.first.net, -5);
      expect(() => compareSale(10, [near, near]), throwsFormatException);
      expect(() => compareSale(0, [near, far]), throwsFormatException);
      expect(
        () => compareSale(10, [near, RouteCost(markets.first, 0, 101, 0)]),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'loads asset, applies harvested crop and weight, saves and opens editable buyer card',
    (tester) async {
      final data =
          jsonDecode(await rootBundle.loadString('assets/markets.json')) as Map;
      expect(data['rows'], isNotEmpty);
      Map<String, dynamic>? saved;
      final scroll = ScrollController();
      Widget app(String crop, double kg, int revision) => MaterialApp(
        home: Scaffold(
          body: PrimaryScrollController(
            controller: scroll,
            child: SaleScreen(
              hindi: false,
              onSave: (snapshot) async {
                saved = snapshot;
                return true;
              },
              appliedCrop: crop,
              appliedKg: kg,
              appliedPickupDate: DateTime(2026, 12, revision, 0, 15),
              applyRevision: revision,
            ),
          ),
        ),
      );
      await tester.pumpWidget(app('Potato', 120, 1));
      await tester.pumpAndSettle();
      expect(find.text('120'), findsOneWidget);
      expect(find.textContaining('Potato ·'), findsOneWidget);
      await tester.pumpWidget(app('Onion', 210, 2));
      await tester.pumpAndSettle();
      expect(find.text('210'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '210'), '२१०');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save plan'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save plan'));
      await tester.pumpAndSettle();
      expect(saved?['crop'], 'Onion');
      expect(saved?['kg'], 210);
      expect(saved?['pickupDate'], '2026-12-02');
      expect(saved?['offers'], hasLength(2));
      await tester.tap(find.text('Buyer lot card'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Available for pickup: २१० kg of Onion.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Pickup village (optional)'),
        'Bharwara',
      );
      await tester.pump();
      expect(find.textContaining('Pickup village: Bharwara'), findsOneWidget);
    },
  );
}
