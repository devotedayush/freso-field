import 'digits.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'journal.dart';

class JournalScreen extends StatefulWidget {
  const JournalScreen({
    super.key,
    required this.journal,
    required this.hindi,
    required this.onPlanHarvest,
  });

  final FarmJournal journal;
  final bool hindi;
  final FutureOr<void> Function(FarmPlot plot, JournalEntry entry)
  onPlanHarvest;

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  String? _selected;
  String t(String en, String hi) => widget.hindi ? hi : en;

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit({FarmPlot? plot, EntryType? type}) async {
    final added = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _JournalEditor(
        journal: widget.journal,
        hindi: widget.hindi,
        plot: plot,
        type: type,
      ),
    );
    if (!mounted || added == null) return;
    setState(() => _selected = added);
    _message(
      type == null
          ? t('Plot saved.', 'खेत सहेजा गया।')
          : t('Entry saved.', 'प्रविष्टि सहेजी गई।'),
    );
  }

  Future<void> _toggle(JournalEntry entry) async {
    try {
      await widget.journal.setTaskDone(entry.id, !entry.done);
    } catch (_) {
      _message(
        t(
          'Could not save the change. Try again.',
          'बदलाव सहेजा नहीं गया। फिर कोशिश करें।',
        ),
      );
    }
  }

  Future<void> _plan(FarmPlot plot, JournalEntry entry) async {
    try {
      await widget.onPlanHarvest(plot, entry);
    } catch (_) {
      _message(
        t(
          'Could not open this harvest in the planner.',
          'बिक्री योजना में यह कटाई नहीं खुल सकी।',
        ),
      );
    }
  }

  String _kind(EntryType type) => switch (type) {
    EntryType.harvest => t('Harvest', 'कटाई'),
    EntryType.task => t('Task', 'काम'),
    EntryType.note => t('Note', 'नोट'),
  };

  IconData _icon(EntryType type) => switch (type) {
    EntryType.harvest => Icons.agriculture_outlined,
    EntryType.task => Icons.checklist_outlined,
    EntryType.note => Icons.edit_note_outlined,
  };

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget _entry(FarmPlot plot, JournalEntry entry) {
    final date = MaterialLocalizations.of(context).formatMediumDate(entry.date);
    final weight = entry.kg == null
        ? ''
        : ' · ${_number(entry.kg!)} ${t('kg', 'किलो')}';
    final status = entry.type == EntryType.task
        ? ' · ${entry.done ? t('Done', 'पूरा') : t('Open', 'बाकी')}'
        : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_icon(entry.type), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_kind(entry.type)}$weight$status',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(date, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (entry.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(entry.text),
              ),
            if (entry.type == EntryType.task)
              TextButton.icon(
                icon: Icon(entry.done ? Icons.undo : Icons.check),
                label: Text(
                  entry.done
                      ? t('Reopen task', 'काम फिर खोलें')
                      : t('Mark done', 'काम पूरा करें'),
                ),
                onPressed: () => _toggle(entry),
              ),
            if (entry.type == EntryType.harvest)
              TextButton.icon(
                icon: const Icon(Icons.sell_outlined),
                label: Text(
                  t(
                    'Plan this harvest sale',
                    'इस उपज की बिक्री की योजना बनाएँ',
                  ),
                ),
                onPressed: () => _plan(plot, entry),
              ),
          ],
        ),
      ),
    );
  }

  Widget _savedPlan(SavedSalePlan plan, FarmPlot plot) {
    final snapshot = plan.snapshot;
    final best = snapshot['best'];
    final bestMap = best is Map ? best : const {};
    final route = bestMap['label']?.toString();
    final name = (route == 'Farmgate buyer' || route == 'Farm-gate buyer')
        ? t('Farmgate buyer', 'खेत पर खरीदार')
        : route;
    final kg = snapshot['harvestKg'];
    final net = bestMap['net'];
    final pickup = DateTime.tryParse(snapshot['pickupDate']?.toString() ?? '');
    final fmt = MaterialLocalizations.of(context);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.receipt_long_outlined),
        title: Text(name ?? plot.name),
        subtitle: Text(
          [
            [
              snapshot['crop'] ?? plot.crop,
              if (kg is num) '${_number(kg)} ${t('kg', 'किलो')}',
            ].join(' · '),
            if (pickup != null)
              '${t('Pickup', 'उठान')} · ${fmt.formatMediumDate(pickup)}',
            if (net is num)
              '${t('Estimated net', 'अनुमानित शुद्ध प्राप्ति')} · ₹${_number(net)}',
          ].join('\n'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.journal,
    builder: (context, _) {
      final plots = widget.journal.plots;
      final plot = plots.isEmpty
          ? null
          : plots.firstWhere(
              (p) => p.id == _selected,
              orElse: () => plots.first,
            );
      final entries = widget.journal.entries
          .where((e) => e.plotId == plot?.id)
          .toList()
          .reversed
          .toList();
      // Group by day without losing insertion order within the day.
      final days = <DateTime, List<JournalEntry>>{};
      for (final entry in entries) {
        (days[entry.date] ??= []).add(entry);
      }
      final sortedDays = days.keys.toList()..sort((a, b) => b.compareTo(a));
      final plans = widget.journal.plans.reversed.where(
        (p) => p.plotId == plot?.id,
      );
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Semantics(
            header: true,
            child: Text(
              t('Farm log', 'खेत की डायरी'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            t(
              'Your plots, harvests and sale plans on this phone.',
              'इस फ़ोन पर आपके खेत, कटाई और बिक्री की योजनाएँ।',
            ),
          ),
          const SizedBox(height: 20),
          if (plot == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.yard_outlined, size: 36),
                    const SizedBox(height: 12),
                    Text(
                      t('Add your first plot', 'अपना पहला खेत जोड़ें'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      t(
                        'Give it a name and record what you grow there.',
                        'खेत का नाम और उसमें उगाई जाने वाली फसल दर्ज करें।',
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _edit(),
                      icon: const Icon(Icons.add),
                      label: Text(t('Add plot', 'खेत जोड़ें')),
                    ),
                  ],
                ),
              ),
            ),
          if (plot != null) ...[
            DropdownButtonFormField<String>(
              key: ValueKey(plot.id),
              initialValue: plot.id,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: t('Selected plot', 'चुना हुआ खेत'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final p in plots)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(
                      '${p.name} · ${p.crop}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _selected = id),
            ),
            if (plot.area.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${t('Area', 'क्षेत्रफल')} · ${plot.area}'),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add_location_alt_outlined),
                label: Text(t('Add plot', 'खेत जोड़ें')),
              ),
            ),
            _heading(t('Add an entry', 'प्रविष्टि जोड़ें')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final type in [
                  EntryType.harvest,
                  EntryType.task,
                  EntryType.note,
                ])
                  OutlinedButton.icon(
                    icon: Icon(_icon(type)),
                    label: Text(_kind(type)),
                    onPressed: () => _edit(plot: plot, type: type),
                  ),
              ],
            ),
            _heading(t('Plot journal', 'खेत का ब्योरा')),
            if (entries.isEmpty)
              Text(
                t(
                  'No entries for this plot yet.',
                  'इस खेत की कोई प्रविष्टि अभी नहीं है।',
                ),
              ),
            for (final day in sortedDays)
              for (final entry in days[day]!) _entry(plot, entry),
            _heading(t('Saved sale plans', 'सहेजी गई बिक्री योजनाएँ')),
            if (plans.isEmpty)
              Text(
                t(
                  'Save a sale plan for this plot from the planner.',
                  'बिक्री योजना में इस खेत के लिए योजना सहेजें।',
                ),
              ),
            for (final plan in plans) _savedPlan(plan, plot),
          ],
        ],
      );
    },
  );
}

String _number(num number) => number == number.truncateToDouble()
    ? number.toStringAsFixed(0)
    : double.parse(number.toStringAsFixed(3)).toString();

class _JournalEditor extends StatefulWidget {
  const _JournalEditor({
    required this.journal,
    required this.hindi,
    required this.plot,
    required this.type,
  });
  final FarmJournal journal;
  final bool hindi;
  final FarmPlot? plot;
  final EntryType? type;

  @override
  State<_JournalEditor> createState() => _JournalEditorState();
}

class _JournalEditorState extends State<_JournalEditor> {
  final _form = GlobalKey<FormState>();
  String name = '', crop = '', area = '', description = '', kg = '';
  DateTime date = DateUtils.dateOnly(DateTime.now());
  bool saving = false;
  String? error;
  String t(String en, String hi) => widget.hindi ? hi : en;

  Future<void> _save() async {
    if (saving || !_form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      String plotId;
      if (widget.type == null) {
        final plot = await widget.journal.addPlot(
          name: name,
          crop: crop,
          area: area,
        );
        plotId = plot.id;
      } else {
        plotId = widget.plot!.id;
        await widget.journal.addEntry(
          plotId: plotId,
          type: widget.type!,
          date: date,
          text: description,
          kg: widget.type == EntryType.harvest ? _weight(kg) : null,
        );
      }
      if (mounted) Navigator.pop(context, plotId);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = t(
            'Could not save. Check your phone storage and try again.',
            'सहेजा नहीं गया। फ़ोन में जगह जाँचें और फिर कोशिश करें।',
          );
        });
      }
    }
  }

  double? _weight(String? raw) =>
      double.tryParse(decimalDigits(raw?.trim() ?? ''));

  Widget _field(
    String label,
    ValueChanged<String> onChanged, {
    bool required = true,
    bool numeric = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      enabled: !saving,
      onChanged: onChanged,
      minLines: lines,
      maxLines: lines,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : (lines > 1 ? TextInputType.multiline : TextInputType.text),
      textInputAction: lines > 1
          ? TextInputAction.newline
          : TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        if (numeric) {
          final weight = _weight(value);
          if (weight == null || !weight.isFinite || weight <= 0) {
            return t('Enter a weight above zero.', 'शून्य से अधिक वज़न भरें।');
          }
        }
        if (required && (value ?? '').trim().isEmpty) {
          return t('This field is required.', 'यह जानकारी भरें।');
        }
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final title = switch (type) {
      EntryType.harvest => t('Record harvest', 'कटाई दर्ज करें'),
      EntryType.task => t('Add task', 'काम जोड़ें'),
      EntryType.note => t('Add note', 'नोट जोड़ें'),
      null => t('Add plot', 'खेत जोड़ें'),
    };
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              if (widget.plot != null)
                Text('${widget.plot!.name} · ${widget.plot!.crop}'),
              const SizedBox(height: 18),
              if (type == null) ...[
                _field(t('Plot name', 'खेत का नाम'), (v) => name = v),
                _field(t('Crop', 'फसल'), (v) => crop = v),
                _field(
                  t('Area and unit (optional)', 'क्षेत्रफल और इकाई (वैकल्पिक)'),
                  (v) => area = v,
                  required: false,
                ),
              ] else ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    '${t('Date', 'तारीख')} · ${MaterialLocalizations.of(context).formatMediumDate(date)}',
                  ),
                  onPressed: saving
                      ? null
                      : () async {
                          final selection = await showDatePicker(
                            context: context,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2200),
                            initialDate: date,
                          );
                          if (selection != null && mounted) {
                            setState(() => date = selection);
                          }
                        },
                ),
                const SizedBox(height: 12),
                if (type == EntryType.harvest)
                  _field(
                    t('Harvest weight (kg)', 'कटाई का वज़न (किलो)'),
                    (v) => kg = v,
                    numeric: true,
                  ),
                _field(
                  type == EntryType.harvest
                      ? t('Harvest note (optional)', 'कटाई का नोट (वैकल्पिक)')
                      : type == EntryType.task
                      ? t('Task description', 'काम का विवरण')
                      : t('Note', 'नोट'),
                  (v) => description = v,
                  required: type != EntryType.harvest,
                  lines: 2,
                ),
              ],
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: saving ? null : _save,
                child: Text(
                  type == null
                      ? t('Save plot', 'खेत सहेजें')
                      : t('Save entry', 'प्रविष्टि सहेजें'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
