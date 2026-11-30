import 'digits.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'planner.dart';

const _cropHindi = {'Tomato': 'टमाटर', 'Potato': 'आलू', 'Onion': 'प्याज'};
String _number(double value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
String _rupees(double value) {
  final parts = _number(value.abs()).split('.');
  final digits = parts.first;
  var grouped = digits;
  if (digits.length > 3) {
    final prefix = digits
        .substring(0, digits.length - 3)
        .replaceAllMapped(RegExp(r'(\d)(?=(\d{2})+$)'), (m) => '${m[1]},');
    grouped = '$prefix,${digits.substring(digits.length - 3)}';
  }
  return '${value < 0 ? '−' : ''}₹$grouped${parts.length > 1 ? '.${parts.last}' : ''}';
}

class SaleScreen extends StatefulWidget {
  final bool hindi;
  final Future<bool> Function(Map<String, dynamic>) onSave;
  final String? appliedCrop;
  final double? appliedKg;
  final DateTime? appliedPickupDate;
  final int applyRevision;
  final ValueChanged<Map<String, dynamic>?>? onPlanChanged;
  const SaleScreen({
    super.key,
    required this.hindi,
    required this.onSave,
    this.appliedCrop,
    this.appliedKg,
    this.appliedPickupDate,
    this.applyRevision = 0,
    this.onPlanChanged,
  });
  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _RouteFields {
  MarketQuote quote;
  final TextEditingController transport,
      loss = TextEditingController(text: '3'),
      commission = TextEditingController(text: '0');
  _RouteFields(this.quote, String trip)
    : transport = TextEditingController(text: trip);
  void dispose() {
    transport.dispose();
    loss.dispose();
    commission.dispose();
  }
}

class _SaleScreenState extends State<SaleScreen> {
  final kg = TextEditingController(text: '500'),
      buyer = TextEditingController();
  List<QuoteGroup> groups = [];
  QuoteGroup? group;
  final routes = <_RouteFields>[];
  DateTime pickup = indiaDay();
  SaleResult? result;
  String? problem, loadError;
  late String sourceUrl;
  bool saving = false;
  String t(String en, String hi) => widget.hindi ? hi : en;
  String crop(String s) => widget.hindi ? (_cropHindi[s] ?? s) : s;
  String label(Receipts r) =>
      r.route == null ? t('Farm-gate buyer', 'खेत पर खरीदार') : r.label;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SaleScreen old) {
    super.didUpdateWidget(old);
    if (groups.isNotEmpty &&
        (old.applyRevision != widget.applyRevision ||
            old.appliedCrop != widget.appliedCrop ||
            old.appliedKg != widget.appliedKg ||
            old.appliedPickupDate != widget.appliedPickupDate)) {
      _apply();
    }
  }

  Future<void> _load() async {
    try {
      final data =
          jsonDecode(await rootBundle.loadString('assets/markets.json')) as Map;
      final available = comparableGroups(data['rows'] as List);
      if (available.isEmpty) throw const FormatException();
      if (!mounted) return;
      sourceUrl = data['sourceUrl'] as String;
      groups = available;
      _select(
        groups.firstWhere(
          (g) => g.first.crop == 'Tomato',
          orElse: () => groups.first,
        ),
      );
      _apply();
    } catch (_) {
      if (mounted) setState(() => loadError = 'dataset');
    }
  }

  void _select(QuoteGroup selected) {
    group = selected;
    final markets = selected.markets;
    final first = markets.firstWhere(
      (m) => m.market.contains('Barabanki'),
      orElse: () => markets.first,
    );
    final others = markets.where((m) => m != first);
    final second = others.firstWhere(
      (m) => m.market.contains('Lucknow'),
      orElse: () => others.firstWhere(
        (m) => m.market.contains('Safdarganj'),
        orElse: () => others.first,
      ),
    );
    if (routes.isEmpty) {
      routes.addAll([_RouteFields(first, '350'), _RouteFields(second, '650')]);
    } else {
      routes[0].quote = first;
      routes[1].quote = second;
    }
  }

  void _apply() {
    final requested = widget.appliedCrop?.trim();
    if (requested != null && requested.isNotEmpty) {
      final matching = groups.where(
        (g) =>
            g.first.crop.toLowerCase() == requested.toLowerCase() ||
            _cropHindi[g.first.crop] == requested,
      );
      if (matching.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _notify(
              t(
                'No comparable prices for $requested.',
                'इस फसल के तुलनीय भाव उपलब्ध नहीं हैं।',
              ),
            );
          }
        });
        _calculate();
        return;
      }
      if (group != matching.first) _select(matching.first);
    }
    if (widget.appliedKg case final double value
        when value.isFinite && value > 0) {
      kg.text = value.toString().replaceFirst(RegExp(r'\.0$'), '');
    }
    final date = widget.appliedPickupDate;
    if (date != null) pickup = DateTime(date.year, date.month, date.day);
    _calculate();
  }

  double _read(TextEditingController c, String field) {
    final raw = decimalDigits(c.text.trim());
    if (!RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(raw)) {
      throw FormatException(field);
    }
    return double.tryParse(raw) ?? (throw FormatException(field));
  }

  String lotText({
    String village = '',
    String quality = '',
    String asking = '',
  }) => [
    t(
      'Available for pickup: ${kg.text} kg of ${crop(group!.first.crop)}.',
      'उठान के लिए उपलब्ध: ${kg.text} किलो ${crop(group!.first.crop)}।',
    ),
    '${t('Pickup date', 'उठान की तारीख')}: ${dayStamp(pickup)}',
    if (village.trim().isNotEmpty)
      '${t('Pickup village', 'उठान का गाँव')}: ${village.trim()}',
    if (quality.trim().isNotEmpty)
      '${t('Packing / quality', 'पैकिंग / गुणवत्ता')}: ${quality.trim()}',
    if (asking.trim().isNotEmpty)
      '${t('Asking price', 'माँगा हुआ भाव')}: ₹${asking.trim()}/${t('kg', 'किलो')}',
    t(
      'Please confirm your price per kg, collection time and payment terms.',
      'कृपया प्रति किलो भाव, उठान का समय और भुगतान की शर्तें बताएं।',
    ),
  ].join('\n');
  Map<String, dynamic> _snapshot() {
    final winning = result!.winners.map((r) => r.label).join(' / ');
    final offers = result!.options.map((r) => r.toJson()).toList();
    return {
      'crop': group!.first.crop,
      'kg': _read(kg, 'kg'),
      'harvestKg': _read(kg, 'kg'),
      'market': winning,
      'net': result!.options.first.net,
      'date': group!.first.date,
      'sourceDate': group!.first.date,
      'sourceUrl': sourceUrl,
      'pickupDate': dayStamp(pickup),
      'state': group!.first.state,
      'grade': group!.first.grade,
      'variety': group!.first.variety,
      'card': lotText(),
      'options': offers,
      'offers': offers,
      'farmgatePrice': double.tryParse(decimalDigits(buyer.text.trim())),
      'best': {'label': winning, 'net': result!.options.first.net},
    };
  }

  void _calculate() {
    try {
      result = compareSale(
        _read(kg, 'kg'),
        routes
            .map(
              (r) => RouteCost(
                r.quote,
                _read(r.transport, 'transport'),
                _read(r.loss, 'loss'),
                r.commission.text.trim().isEmpty
                    ? 0
                    : _read(r.commission, 'commission'),
              ),
            )
            .toList(),
        farmgate: buyer.text.trim().isEmpty ? null : _read(buyer, 'buyer'),
      );
      problem = null;
    } on FormatException catch (e) {
      result = null;
      problem = e.message;
    }
    setState(() {});
    if (widget.onPlanChanged != null) {
      final snapshot = result == null ? null : _snapshot();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPlanChanged?.call(snapshot);
      });
    }
  }

  String errorLabel() => switch (problem) {
    'kg' => t(
      'Enter a harvest weight above zero.',
      'फसल का वज़न शून्य से अधिक भरें।',
    ),
    'loss' => t(
      'Enter unsold or lost produce from 0 to 100%.',
      'नुकसान 0 से 100 प्रतिशत के बीच भरें।',
    ),
    'commission' => t(
      'Enter commission from 0 to 100%.',
      'कमीशन 0 से 100 प्रतिशत के बीच भरें।',
    ),
    'buyer' => t(
      'Enter a buyer offer of ₹0/kg or more.',
      'खरीदार का भाव शून्य या अधिक भरें।',
    ),
    'transport' => t(
      'Enter transport for both routes, including ₹0 for a free trip.',
      'दोनों मंडियों का भाड़ा भरें। मुफ़्त यात्रा के लिए 0 भरें।',
    ),
    'routes' => t('Choose two different mandis.', 'दो अलग-अलग मंडियाँ चुनें।'),
    _ => t(
      'These amounts exceed the calculation range.',
      'ये मान गणना की सीमा से बाहर हैं।',
    ),
  };
  void _notify(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    kg.dispose();
    buyer.dispose();
    for (final r in routes) {
      r.dispose();
    }
    super.dispose();
  }

  Widget _field(
    String name,
    TextEditingController controller,
    String suffix, {
    String? keyName,
  }) => TextField(
    key: ValueKey(keyName ?? name),
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: name,
      suffixText: suffix,
      border: const OutlineInputBorder(),
    ),
    onChanged: (_) => _calculate(),
  );
  Widget _section(String name) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Semantics(
      header: true,
      child: Text(
        name,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
  );
  Widget _route(int i) {
    final r = routes[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<MarketQuote>(
              key: ValueKey('route-$i-${r.quote.groupKey}'),
              initialValue: r.quote,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: '${t('Mandi', 'मंडी')} ${i + 1}',
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final q in group!.markets)
                  DropdownMenuItem(
                    value: q,
                    child: Text(q.market, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (q) {
                if (q != null) {
                  r.quote = q;
                  _calculate();
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '${t('Reported modal price', 'दर्ज प्रचलित भाव')}  ${_rupees(r.quote.price)} / ${t('100 kg', '100 किलो')}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            _field(
              t('Transport', 'भाड़ा'),
              r.transport,
              '₹',
              keyName: 'transport-$i',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _field(
                    t('Unsold / loss', 'नुकसान'),
                    r.loss,
                    '%',
                    keyName: 'loss-$i',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(
                    t('Commission', 'कमीशन'),
                    r.commission,
                    '%',
                    keyName: 'commission-$i',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: pickup,
      firstDate: DateTime(2000),
      lastDate: DateTime(2200),
    );
    if (picked != null && mounted) {
      pickup = picked;
      _calculate();
    }
  }

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      final saved = await widget.onSave({
        ..._snapshot(),
        'savedAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (saved && mounted) {
        _notify(t('Saved to your farm log.', 'खेत डायरी में सहेजा गया।'));
      }
    } catch (_) {
      if (mounted) {
        _notify(
          t(
            'Could not save this plan. Try again.',
            'योजना सहेजी नहीं गई। फिर कोशिश करें।',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _lot() async {
    var village = '', quality = '', ask = '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) {
          final price = decimalDigits(ask.trim());
          final valid =
              price.isEmpty ||
              (RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(price) &&
                  double.tryParse(price)?.isFinite == true);
          final text = lotText(
            village: village,
            quality: quality,
            asking: valid ? ask : '',
          );
          return AlertDialog(
            title: Text(t('Buyer lot card', 'खरीदार के लिए लॉट कार्ड')),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  decoration: InputDecoration(
                    labelText: t(
                      'Pickup village (optional)',
                      'उठान का गाँव (वैकल्पिक)',
                    ),
                  ),
                  onChanged: (v) => update(() => village = v),
                ),
                TextField(
                  decoration: InputDecoration(
                    labelText: t(
                      'Packing / quality (optional)',
                      'पैकिंग / गुणवत्ता (वैकल्पिक)',
                    ),
                  ),
                  onChanged: (v) => update(() => quality = v),
                ),
                TextField(
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: t(
                      'Asking ₹/kg (optional)',
                      'माँगा भाव ₹/किलो (वैकल्पिक)',
                    ),
                    errorText: valid
                        ? null
                        : t('Enter ₹0 or more', 'शून्य या अधिक भरें'),
                  ),
                  onChanged: (v) => update(() => ask = v),
                ),
                const SizedBox(height: 16),
                SelectableText(text),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(t('Close', 'बंद करें')),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.copy),
                label: Text(t('Copy card', 'कार्ड कॉपी करें')),
                onPressed: valid
                    ? () async {
                        try {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) {
                            _notify(
                              t(
                                'Copied. Paste the card into a buyer message.',
                                'कॉपी हो गया। खरीदार को भेजने के लिए संदेश में पेस्ट करें।',
                              ),
                            );
                          }
                        } catch (_) {
                          if (mounted) {
                            _notify(
                              t(
                                'Select the card text to copy it.',
                                'कार्ड का पाठ चुनकर कॉपी करें।',
                              ),
                            );
                          }
                        }
                      }
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summary() {
    final scheme = Theme.of(context).colorScheme;
    final r = result;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('Highest estimated net receipts', 'सबसे अधिक अनुमानित शुद्ध रकम'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          if (r != null) ...[
            Text(
              _rupees(r.options.first.net),
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onPrimaryContainer,
              ),
            ),
            Text(r.winners.map(label).join(' / ')),
            const Divider(),
            Text(
              r.winners.length > 1
                  ? t(
                      'These options have equal net receipts.',
                      'इन विकल्पों की शुद्ध रकम बराबर है।',
                    )
                  : t(
                      '${_rupees(r.advantage)} above the next option',
                      'अगले विकल्प से ${_rupees(r.advantage)} अधिक',
                    ),
            ),
          ] else
            Semantics(liveRegion: true, child: Text(errorLabel())),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loadError != null) {
      return Center(
        child: Text(
          t(
            'No comparable market report is available.',
            'तुलनीय मंडी रिपोर्ट उपलब्ध नहीं है।',
          ),
        ),
      );
    }
    final g = group;
    if (g == null) return const Center(child: CircularProgressIndicator());
    final q = g.first;
    return ListView(
      key: const PageStorageKey('sale-planner-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Semantics(
          header: true,
          child: Text(
            t('Sale planner', 'बिक्री योजना'),
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          t(
            'Compare what you keep after each mandi trip.',
            'हर मंडी का खर्च काटकर मिलने वाली रकम देखें।',
          ),
        ),
        const SizedBox(height: 16),
        _summary(),
        _section(t('Your harvest', 'आपकी फसल')),
        DropdownButtonFormField<QuoteGroup>(
          key: ValueKey(q.groupKey),
          initialValue: g,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: t('Crop and report date', 'फसल और रिपोर्ट की तारीख'),
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final entry in groups)
              DropdownMenuItem(
                value: entry,
                child: Text(
                  '${crop(entry.first.crop)} · ${entry.first.date} · ${entry.first.grade}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) {
            if (v != null) {
              _select(v);
              _calculate();
            }
          },
        ),
        const SizedBox(height: 12),
        _field(
          t('Harvest weight', 'फसल का वज़न'),
          kg,
          t('kg', 'किलो'),
          keyName: 'harvest-kg',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text('${t('Pickup', 'उठान')} · ${dayStamp(pickup)}'),
          ),
        ),
        _section(t('Compare two mandis', 'दो मंडियों की तुलना')),
        _route(0),
        _route(1),
        const SizedBox(height: 4),
        _field(
          t(
            'Farm-gate buyer offer (optional)',
            'खेत पर खरीदार का भाव (वैकल्पिक)',
          ),
          buyer,
          '₹/${t('kg', 'किलो')}',
          keyName: 'farmgate-offer',
        ),
        const SizedBox(height: 8),
        Text(
          t(
            'Buyer collects the whole harvest at your farm.',
            'खरीदार पूरी फसल खेत से ले जाएगा।',
          ),
        ),
        _section(t('Estimated receipts', 'अनुमानित रकम')),
        if (result == null)
          Text(errorLabel())
        else ...[
          for (final option in result!.options)
            Card(
              child: ExpansionTile(
                key: PageStorageKey('${q.groupKey}-${option.label}'),
                title: Text(label(option)),
                subtitle: Text(
                  '${_rupees(option.net)} ${t('net', 'शुद्ध')} · ${_rupees(option.netPerKg)}/${t('kg harvested', 'किलो फसल')}',
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                children: [
                  _line(
                    t('Saleable weight', 'बिक्री योग्य वज़न'),
                    '${_number(option.sellableKg)} ${t('kg', 'किलो')}',
                  ),
                  _line(t('Gross receipts', 'कुल रकम'), _rupees(option.gross)),
                  _line(t('Transport', 'भाड़ा'), _rupees(option.transport)),
                  _line(t('Commission', 'कमीशन'), _rupees(option.fee)),
                  _line(t('Net receipts', 'शुद्ध रकम'), _rupees(option.net)),
                ],
              ),
            ),
          if (result!.breakEven != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                t(
                  '${result!.thresholdRoute!.label} needs ₹${_number(result!.breakEven!)}/100 kg to match ${label(result!.alternative!)}.',
                  '${label(result!.alternative!)} की बराबरी के लिए ${result!.thresholdRoute!.label} का भाव ₹${_number(result!.breakEven!)}/100 किलो होना चाहिए।',
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: result == null || saving ? null : _save,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(t('Save plan', 'योजना सहेजें')),
            ),
            OutlinedButton.icon(
              onPressed: result == null ? null : _lot,
              icon: const Icon(Icons.content_copy_outlined),
              label: Text(t('Buyer lot card', 'खरीदार का लॉट कार्ड')),
            ),
          ],
        ),
        _section(t('Price source', 'भाव का स्रोत')),
        Text('AGMARKNET · ${t('Uttar Pradesh', 'उत्तर प्रदेश')} · ${q.date}'),
        Text(
          '${t('Variety', 'किस्म')}: ${q.variety == 'Other' ? t('Other', 'अन्य') : q.variety} · ${t('Grade', 'ग्रेड')}: ${q.grade}',
        ),
        const SizedBox(height: 6),
        Text(
          t(
            'Offline report of modal wholesale prices per 100 kg. Confirm today’s price before travel.',
            'प्रति 100 किलो के प्रचलित थोक भाव की ऑफलाइन रिपोर्ट। निकलने से पहले आज का भाव पूछ लें।',
          ),
        ),
        if (g.ageDays(indiaDay()) > 7)
          Text(
            t(
              'This report is over a week old.',
              'यह रिपोर्ट एक सप्ताह से अधिक पुरानी है।',
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        SelectableText(sourceUrl, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _line(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(title)),
        Text(value),
      ],
    ),
  );
}
