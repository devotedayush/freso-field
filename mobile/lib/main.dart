import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_screen.dart';
import 'journal.dart';
import 'journal_screen.dart';
import 'sale_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FresoApp());
}

class FresoApp extends StatefulWidget {
  const FresoApp({super.key});
  @override
  State<FresoApp> createState() => _FresoAppState();
}

class _FresoAppState extends State<FresoApp> {
  late Future<FarmJournal> journal = load();
  bool hindi = false;

  Future<FarmJournal> load() async {
    final prefs = await SharedPreferences.getInstance();
    final preferred = prefs.getBool('freso.hindi') ?? false;
    if (mounted && preferred != hindi) setState(() => hindi = preferred);
    return FarmJournal.open();
  }

  Future<void> language() async {
    setState(() => hindi = !hindi);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('freso.hindi', hindi);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Freso Field',
    debugShowCheckedModeBanner: false,
    locale: Locale(hindi ? 'hi' : 'en', 'IN'),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en', 'IN'), Locale('hi', 'IN')],
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff225539)),
      scaffoldBackgroundColor: const Color(0xfffafaf4),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfff4f5eb),
        foregroundColor: Color(0xff183f2c),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: FutureBuilder<FarmJournal>(
      future: journal,
      builder: (context, data) {
        if (data.hasError) {
          return Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => setState(() => journal = load()),
                child: const Text('Retry opening farm log · फिर कोशिश करें'),
              ),
            ),
          );
        }
        if (!data.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return _FieldHome(
          journal: data.requireData,
          hindi: hindi,
          toggleLanguage: language,
        );
      },
    ),
  );
}

class _FieldHome extends StatefulWidget {
  final FarmJournal journal;
  final bool hindi;
  final VoidCallback toggleLanguage;
  const _FieldHome({
    required this.journal,
    required this.hindi,
    required this.toggleLanguage,
  });
  @override
  State<_FieldHome> createState() => _FieldHomeState();
}

class _FieldHomeState extends State<_FieldHome> {
  int page = 0, revision = 0;
  String? appliedCrop, plotId;
  double? appliedKg;
  DateTime? pickup;
  Map<String, dynamic>? current;
  String t(String en, String hi) => widget.hindi ? hi : en;

  void applyLot(String crop, double kg, {FarmPlot? plot, DateTime? date}) {
    setState(() {
      appliedCrop = crop;
      appliedKg = kg;
      pickup = date;
      plotId = plot?.id;
      revision++;
      page = 0;
    });
  }

  Future<bool> savePlan(Map<String, dynamic> plan) async {
    final crop = plan['crop'] as String;
    const translations = {'Potato': 'आलू', 'Tomato': 'टमाटर', 'Onion': 'प्याज'};
    final choices = widget.journal.plots
        .where(
          (p) =>
              p.crop.toLowerCase() == crop.toLowerCase() ||
              p.crop == translations[crop],
        )
        .toList();
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(
          t('Save sale plan to a plot', 'बिक्री योजना किस खेत में सहेजें?'),
        ),
        children: [
          for (final p in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p.id),
              child: Row(
                children: [
                  Icon(p.id == plotId ? Icons.check_circle : Icons.grass),
                  const SizedBox(width: 12),
                  Flexible(child: Text(p.name)),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'new'),
            child: Text(
              t('Add a plot for this crop', 'इस फसल के लिए खेत जोड़ें'),
            ),
          ),
        ],
      ),
    );
    if (!mounted || picked == null) return false;
    var id = picked;
    if (picked == 'new') {
      String name = '';
      final value = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('Name your plot', 'खेत का नाम लिखें')),
          content: TextField(
            autofocus: true,
            maxLength: 80,
            onChanged: (s) => name = s,
            decoration: InputDecoration(
              labelText: t('Plot name', 'खेत का नाम'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Cancel', 'रद्द करें')),
            ),
            FilledButton(
              onPressed: () {
                if (name.trim().isNotEmpty) Navigator.pop(ctx, name.trim());
              },
              child: Text(t('Save', 'सहेजें')),
            ),
          ],
        ),
      );
      if (value == null) return false;
      id = (await widget.journal.addPlot(name: value, crop: crop)).id;
    }
    await widget.journal.savePlan(plotId: id, snapshot: plan);
    plotId = id;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      t('Sale planner', 'बिक्री योजना'),
      t('Farm log', 'खेत डायरी'),
      t('Assistant', 'सहायक'),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.eco),
            SizedBox(width: 8),
            Text('Freso Field', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: widget.toggleLanguage,
            icon: const Icon(Icons.translate),
            label: Text(widget.hindi ? 'English' : 'हिन्दी'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: IndexedStack(
          index: page,
          children: [
            SaleScreen(
              hindi: widget.hindi,
              appliedCrop: appliedCrop,
              appliedKg: appliedKg,
              appliedPickupDate: pickup,
              applyRevision: revision,
              onSave: savePlan,
              onPlanChanged: (plan) {
                if (mounted) setState(() => current = plan);
              },
            ),
            JournalScreen(
              journal: widget.journal,
              hindi: widget.hindi,
              onPlanHarvest: (plot, entry) =>
                  applyLot(plot.crop, entry.kg!, plot: plot, date: entry.date),
            ),
            AssistantScreen(
              hindi: widget.hindi,
              crop: current?['crop'] as String? ?? '',
              kg: (current?['kg'] as num?)?.toDouble() ?? 0,
              buyer: current?['farmgatePrice']?.toString() ?? '',
              market: current?['market'] as String? ?? '',
              onApply: (crop, kg) => applyLot(crop, kg),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: (newPage) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => page = newPage);
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.storefront_outlined),
            label: labels[0],
          ),
          NavigationDestination(
            icon: const Icon(Icons.menu_book_outlined),
            label: labels[1],
          ),
          NavigationDestination(
            icon: const Icon(Icons.chat_bubble_outline),
            label: labels[2],
          ),
        ],
      ),
    );
  }
}
