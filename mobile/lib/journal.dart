import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum EntryType { note, task, harvest }

class FarmPlot {
  const FarmPlot({
    required this.id,
    required this.name,
    required this.crop,
    required this.area,
  });

  final String id;
  final String name;
  final String crop;
  final String area;

  factory FarmPlot._read(Map<String, dynamic> data) => FarmPlot(
    id: data['id'] as String,
    name: data['name'] as String,
    crop: data['crop'] as String,
    area: data['area'] as String? ?? '',
  );

  Map<String, dynamic> _json() => {
    'id': id,
    'name': name,
    'crop': crop,
    'area': area,
  };
}

class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.plotId,
    required this.type,
    required this.date,
    required this.text,
    required this.kg,
    required this.done,
  });

  final String id;
  final String plotId;
  final EntryType type;
  final DateTime date;
  final String text;
  final double? kg;
  final bool done;

  factory JournalEntry._read(Map<String, dynamic> data) => JournalEntry(
    id: data['id'] as String,
    plotId: data['plotId'] as String,
    type: EntryType.values.byName(data['type'] as String),
    date: DateTime.parse(data['date'] as String),
    text: data['text'] as String,
    kg: (data['kg'] as num?)?.toDouble(),
    done: data['done'] as bool,
  );

  Map<String, dynamic> _json() => {
    'id': id,
    'plotId': plotId,
    'type': type.name,
    'date': date.toIso8601String().split('T').first,
    'text': text,
    'kg': kg,
    'done': done,
  };
}

class SavedSalePlan {
  SavedSalePlan._(this.id, this.plotId, this.savedAt, this._encodedSnapshot);

  final String id;
  final String plotId;
  final DateTime savedAt;
  final String _encodedSnapshot;

  // Each caller gets its own copy, including the nested route and cost data.
  Map<String, dynamic> get snapshot =>
      jsonDecode(_encodedSnapshot) as Map<String, dynamic>;

  factory SavedSalePlan._read(Map<String, dynamic> data) => SavedSalePlan._(
    data['id'] as String,
    data['plotId'] as String,
    DateTime.parse(data['savedAt'] as String),
    jsonEncode(data['snapshot'] as Map<String, dynamic>),
  );

  Map<String, dynamic> _json() => {
    'id': id,
    'plotId': plotId,
    'savedAt': savedAt.toIso8601String(),
    'snapshot': snapshot,
  };
}

class FarmJournal extends ChangeNotifier {
  FarmJournal._(this._prefs, this._plots, this._entries, this._plans);

  static const _key = 'freso.field.journal.v1';
  static final _random = Random.secure();
  final SharedPreferences _prefs;
  List<FarmPlot> _plots;
  List<JournalEntry> _entries;
  List<SavedSalePlan> _plans;
  Future<void> _pending = Future.value();

  List<FarmPlot> get plots => List.unmodifiable(_plots);
  List<JournalEntry> get entries => List.unmodifiable(_entries);
  List<SavedSalePlan> get plans => List.unmodifiable(_plans);

  static Future<FarmJournal> open() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return FarmJournal._(prefs, [], [], []);
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return FarmJournal._(
      prefs,
      (data['plots'] as List)
          .cast<Map<String, dynamic>>()
          .map(FarmPlot._read)
          .toList(),
      (data['entries'] as List)
          .cast<Map<String, dynamic>>()
          .map(JournalEntry._read)
          .toList(),
      (data['plans'] as List)
          .cast<Map<String, dynamic>>()
          .map(SavedSalePlan._read)
          .toList(),
    );
  }

  static String _id() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<T> _queue<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _commit({
    List<FarmPlot>? plots,
    List<JournalEntry>? entries,
    List<SavedSalePlan>? plans,
  }) async {
    final json = jsonEncode({
      'plots': (plots ?? _plots).map((e) => e._json()).toList(),
      'entries': (entries ?? _entries).map((e) => e._json()).toList(),
      'plans': (plans ?? _plans).map((e) => e._json()).toList(),
    });
    if (!await _prefs.setString(_key, json)) {
      throw StateError('Could not save the farm log.');
    }
    _plots = plots ?? _plots;
    _entries = entries ?? _entries;
    _plans = plans ?? _plans;
    notifyListeners();
  }

  void _requirePlot(String id) {
    if (!_plots.any((plot) => plot.id == id)) {
      throw ArgumentError('Choose a saved plot.');
    }
  }

  Future<FarmPlot> addPlot({
    required String name,
    required String crop,
    String area = '',
  }) => _queue(() async {
    if (name.trim().isEmpty || crop.trim().isEmpty) {
      throw ArgumentError('Enter a plot name and crop.');
    }
    final plot = FarmPlot(
      id: _id(),
      name: name.trim(),
      crop: crop.trim(),
      area: area.trim(),
    );
    await _commit(plots: [..._plots, plot]);
    return plot;
  });

  Future<JournalEntry> addEntry({
    required String plotId,
    required EntryType type,
    required DateTime date,
    String text = '',
    double? kg,
  }) => _queue(() async {
    _requirePlot(plotId);
    if (type == EntryType.harvest) {
      if (kg == null || !kg.isFinite || kg <= 0) {
        throw ArgumentError('Enter a positive harvest weight.');
      }
    } else if (kg != null || text.trim().isEmpty) {
      throw ArgumentError('Enter a note or task description.');
    }
    final entry = JournalEntry(
      id: _id(),
      plotId: plotId,
      type: type,
      date: DateTime(date.year, date.month, date.day),
      text: text.trim(),
      kg: kg,
      done: false,
    );
    await _commit(entries: [..._entries, entry]);
    return entry;
  });

  Future<void> setTaskDone(String id, bool done) => _queue(() async {
    final index = _entries.indexWhere(
      (e) => e.id == id && e.type == EntryType.task,
    );
    if (index < 0) throw ArgumentError('Choose a saved task.');
    final entries = [..._entries];
    entries[index] = JournalEntry._read({
      ...entries[index]._json(),
      'done': done,
    });
    await _commit(entries: entries);
  });

  Future<SavedSalePlan> savePlan({
    required String plotId,
    required Map<String, dynamic> snapshot,
  }) async {
    final encoded = jsonEncode(snapshot);
    if (snapshot.isEmpty) throw ArgumentError('Choose a sale plan.');
    return _queue(() async {
      _requirePlot(plotId);
      final plan = SavedSalePlan._(
        _id(),
        plotId,
        DateTime.now().toUtc(),
        encoded,
      );
      await _commit(plans: [..._plans, plan]);
      return plan;
    });
  }
}
