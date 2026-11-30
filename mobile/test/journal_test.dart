import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freso_field/journal.dart';
import 'package:freso_field/journal_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'plots, entries, completed tasks and independent snapshots survive reopening',
    () async {
      final journal = await FarmJournal.open();
      final plots = await Future.wait([
        journal.addPlot(name: '  North  ', crop: 'Onion', area: '2 acres'),
        journal.addPlot(name: 'South', crop: 'Potato'),
      ]);
      final north = plots.first;
      final day = DateTime(2026, 11, 24, 20);
      final entries = await Future.wait([
        journal.addEntry(
          plotId: north.id,
          type: EntryType.harvest,
          date: day,
          kg: 32.5,
        ),
        journal.addEntry(
          plotId: north.id,
          type: EntryType.task,
          date: day,
          text: 'Pack bags',
        ),
        journal.addEntry(
          plotId: plots.last.id,
          type: EntryType.note,
          date: day,
          text: 'Irrigated',
        ),
      ]);
      await journal.setTaskDone(entries[1].id, true);
      final best = <String, dynamic>{'label': 'Market', 'net': 540};
      final save = journal.savePlan(plotId: north.id, snapshot: {'best': best});
      best['net'] = 0;
      final plan = await save;
      plan.snapshot['best']['net'] = 0;
      final restored = await FarmJournal.open();
      expect(restored.plots.map((p) => p.name), ['North', 'South']);
      expect(restored.plots.first.area, '2 acres');
      expect(restored.entries.first.date, DateTime(2026, 11, 24));
      expect(restored.entries.first.kg, 32.5);
      expect(restored.entries[1].done, true);
      expect(restored.entries[2].plotId, plots.last.id);
      expect(restored.plans.single.plotId, north.id);
      expect(restored.plans.single.snapshot['best']['net'], 540);
      await restored.setTaskDone(entries[1].id, false);
      expect((await FarmJournal.open()).entries[1].done, false);
    },
  );

  test(
    'an invalid entry leaves existing records intact and later edits work',
    () async {
      final journal = await FarmJournal.open();
      final plot = await journal.addPlot(name: 'East', crop: 'Onion');
      final today = DateTime(2026, 11, 24);
      for (final weight in [null, -1.0, 0.0, double.infinity, double.nan]) {
        await expectLater(
          journal.addEntry(
            plotId: plot.id,
            type: EntryType.harvest,
            date: today,
            kg: weight,
          ),
          throwsArgumentError,
        );
      }
      await expectLater(
        journal.addEntry(
          plotId: 'missing',
          type: EntryType.task,
          date: today,
          text: 'Water',
        ),
        throwsArgumentError,
      );
      await expectLater(
        journal.addEntry(
          plotId: plot.id,
          type: EntryType.note,
          date: today,
          text: ' ',
        ),
        throwsArgumentError,
      );
      await expectLater(
        journal.setTaskDone('missing', true),
        throwsArgumentError,
      );
      expect(journal.entries, isEmpty);
      await journal.addEntry(
        plotId: plot.id,
        type: EntryType.harvest,
        date: today,
        kg: 3.5,
      );
      expect((await FarmJournal.open()).entries.single.kg, 3.5);
    },
  );

  testWidgets(
    'record a plot and harvest on a phone, then pass that harvest to the planner',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final journal = await FarmJournal.open();
      FarmPlot? selectedPlot;
      JournalEntry? harvest;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: JournalScreen(
              journal: journal,
              hindi: false,
              onPlanHarvest: (plot, entry) {
                selectedPlot = plot;
                harvest = entry;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add plot'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Plot name'),
        'East',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Crop'),
        'Onion',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save plot'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Harvest'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Harvest weight (kg)'),
        '२५.५',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save entry'));
      await tester.pumpAndSettle();
      final action = find.text('Plan this harvest sale');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(selectedPlot?.crop, 'Onion');
      expect(harvest?.kg, 25.5);
      expect(harvest?.plotId, selectedPlot?.id);
      expect(harvest?.date, DateUtils.dateOnly(DateTime.now()));
    },
  );
}
