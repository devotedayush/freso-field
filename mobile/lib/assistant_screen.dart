import 'digits.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('app.freso.field/assistant');
const _aliases = {
  'Tomato': ['tomato', 'tomatoes', 'टमाटर', 'tamatar', 'tamaatar'],
  'Potato': ['potato', 'potatoes', 'आलू', 'aloo'],
  'Onion': ['onion', 'onions', 'प्याज', 'प्याज़', 'pyaz', 'pyaaz'],
};
const _namesHi = {'Tomato': 'टमाटर', 'Potato': 'आलू', 'Onion': 'प्याज'};
const _questions = {
  'rate': [
    'What price per kg can you offer?',
    'आप प्रति किलो क्या भाव दे सकते हैं?',
  ],
  'quantity': [
    'How much of the lot could you buy?',
    'आप कितनी मात्रा खरीद सकते हैं?',
  ],
  'pickup': [
    'Could you collect it from my farm?',
    'क्या आप खेत से उपज ले सकते हैं?',
  ],
  'delivery': [
    'Where and when would you like delivery?',
    'आपको माल कहाँ और कब चाहिए?',
  ],
  'grade': [
    'What size and grade do you accept?',
    'आप किस आकार और ग्रेड की उपज लेते हैं?',
  ],
  'payment': ['When would you make payment?', 'आप भुगतान कब करेंगे?'],
};

String _amount(double value) =>
    value.toString().replaceFirst(RegExp(r'\.0$'), '');
Map<String, dynamic> _object(String text) {
  final json = text
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*```$'), '');
  if (json.length > 2500) throw const FormatException();
  final parsed = jsonDecode(json);
  if (parsed is! Map<String, dynamic>) throw const FormatException();
  return parsed;
}

typedef HarvestReading = ({
  String crop,
  double kg,
  String cropQuote,
  String kgQuote,
});

/// Accept a model's interpretation only when one supported crop and one kg
/// quantity are grounded in the original note, including the quoted units.
HarvestReading verifyHarvestReading(String text, String note) {
  final json = _object(text);
  final cropQuote = json['cropQuote'],
      kgQuote = json['kgQuote'],
      kg = json['kg'];
  if (cropQuote is! String ||
      kgQuote is! String ||
      kg is! num ||
      !kg.isFinite ||
      kg <= 0 ||
      kg > 9007199254740991 ||
      !note.contains(kgQuote)) {
    throw const FormatException();
  }
  final word = RegExp(r'[\p{L}\p{M}]+', unicode: true);
  final words = word.allMatches(note).map((m) => m[0]!).toList();
  final crops = _aliases.keys
      .where(
        (key) => words.any((w) => _aliases[key]!.contains(w.toLowerCase())),
      )
      .toList();
  if (crops.length != 1 ||
      !words.contains(cropQuote) ||
      !_aliases[crops.single]!.contains(cropQuote.toLowerCase())) {
    throw const FormatException();
  }
  final weights = RegExp(
    r'(?<![\p{L}\p{N}.,/+−-])([+−-]?\d[\d,]*(?:\.\d+)?)\s*(kilograms?|kilos?|kgs?|किलोग्राम|किलो|किग्रा)(?![\p{L}\p{M}])',
    unicode: true,
    caseSensitive: false,
  ).allMatches(decimalDigits(note)).toList();
  if (weights.length != 1 || weights.single[0] != decimalDigits(kgQuote)) {
    throw const FormatException();
  }
  final number = weights.single[1]!;
  if (number.contains(',') &&
      !RegExp(
        r'^(?:\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})*,\d{3})(?:\.\d+)?$',
      ).hasMatch(number)) {
    throw const FormatException();
  }
  if (double.tryParse(number.replaceAll(',', '')) != kg) {
    throw const FormatException();
  }
  return (
    crop: crops.single,
    kg: kg.toDouble(),
    cropQuote: cropQuote,
    kgQuote: kgQuote,
  );
}

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    required this.crop,
    required this.kg,
    required this.buyer,
    required this.market,
    required this.onApply,
    this.hindi = false,
  });
  final String crop, buyer, market;
  final double kg;
  final bool hindi;
  final void Function(String crop, double kg) onApply;
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _note = TextEditingController();
  String? _deviceStatus, _modelName, _cloudStatus;
  List<String>? _questionIds;
  HarvestReading? _reading;
  bool _workingLocal = false, _workingCloud = false, _nativeCloud = false;

  String t(String en, String hi) => widget.hindi ? hi : en;
  String cropName(String crop) =>
      widget.hindi ? (_namesHi[crop] ?? crop) : crop;

  @override
  void initState() {
    super.initState();
    _checkCloud();
  }

  Future<void> _checkCloud() async {
    try {
      final enabled = await _channel.invokeMethod<bool>('cloudEnabled');
      if (mounted) setState(() => _nativeCloud = enabled == true);
    } on Exception {
      /* The signed APK uses the embedded enquiry page by default. */
    }
  }

  @override
  void didUpdateWidget(AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.crop != oldWidget.crop ||
        widget.kg != oldWidget.kg ||
        widget.market != oldWidget.market ||
        widget.buyer != oldWidget.buyer) {
      _questionIds = null;
      _cloudStatus = null;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _local(bool prepare) async {
    final note = _note.text.trim();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _workingLocal = true;
      _reading = null;
      _deviceStatus = prepare ? 'preparing' : 'reading';
    });
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        prepare ? 'prepare' : 'extract',
        prepare ? null : {'note': note},
      );
      if (!mounted) return;
      if (prepare || response?['state'] == 'UNAVAILABLE') {
        setState(() {
          _modelName = response?['model'] as String?;
          _deviceStatus = response?['state'] as String? ?? 'UNAVAILABLE';
        });
      } else if (response?['source'] == 'on_device' &&
          response?['text'] is String) {
        final checked = verifyHarvestReading(response!['text'] as String, note);
        if (_note.text.trim() == note) {
          setState(() {
            _reading = checked;
            _modelName = response['model'] as String?;
            _deviceStatus = 'review';
          });
        }
      } else {
        throw const FormatException();
      }
    } on FormatException {
      if (mounted) setState(() => _deviceStatus = 'invalid');
    } on Exception {
      if (mounted) setState(() => _deviceStatus = 'unavailable');
    } finally {
      if (mounted) setState(() => _workingLocal = false);
    }
  }

  Future<void> _cloud({required bool embedded}) async {
    final crop = widget.crop,
        kg = widget.kg,
        market = widget.market,
        buyer = widget.buyer;
    setState(() {
      _workingCloud = true;
      _cloudStatus = null;
      _questionIds = null;
    });
    try {
      final args = {
        'crop': crop,
        'kg': kg,
        'market': market,
        'pickup': buyer.isNotEmpty,
      };
      if (embedded) {
        await _channel.invokeMethod<void>('openBuyerEnquiry', {
          'crop': crop,
          'kg': kg,
          'pickup': buyer.isNotEmpty,
          'lang': widget.hindi ? 'hi' : 'en',
        });
        return;
      }
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'buyerDraft',
        args,
      );
      if (response?['source'] != 'in_cloud' || response?['text'] is! String) {
        throw const FormatException();
      }
      final ids = _object(response!['text'] as String)['questionIds'];
      if (ids is! List ||
          ids.length != 2 ||
          ids.toSet().length != 2 ||
          ids.any((id) => !_questions.containsKey(id))) {
        throw const FormatException();
      }
      if (mounted &&
          widget.crop == crop &&
          widget.kg == kg &&
          widget.buyer == buyer &&
          widget.market == market) {
        setState(() {
          _questionIds = List<String>.from(ids);
          _cloudStatus = 'done';
        });
      }
    } on Exception {
      if (mounted) {
        setState(() => _cloudStatus = embedded ? 'openFailed' : 'failed');
      }
    } finally {
      if (mounted) setState(() => _workingCloud = false);
    }
  }

  String? get _deviceMessage => switch (_deviceStatus) {
    'preparing' => t(
      'Checking AICore and preparing the model…',
      'AICore की जाँच और मॉडल की तैयारी हो रही है…',
    ),
    'reading' => t('Reading on this phone…', 'इसी फ़ोन पर पढ़ा जा रहा है…'),
    'AVAILABLE' =>
      t('Ready on this phone', 'इस फ़ोन पर तैयार') +
          (_modelName == null ? '.' : ' · $_modelName'),
    'DOWNLOADING' => t(
      'AICore is downloading the model. Check again after it finishes.',
      'AICore मॉडल डाउनलोड कर रहा है। पूरा होने पर फिर जाँचें।',
    ),
    'review' =>
      t(
            'Check the words from your note · Firebase on_device',
            'अपने नोट के शब्द जाँचें · Firebase on_device',
          ) +
          (_modelName == null ? '' : ' · $_modelName'),
    'invalid' => t(
      'Write one crop and one weight in digits with kg or किलो. The reading could not be verified.',
      'अंकों में एक फसल और वजन लिखें, साथ में kg या किलो जोड़ें। नोट की पुष्टि नहीं हुई।',
    ),
    'UNAVAILABLE' || 'unavailable' || 'DOWNLOADABLE' => t(
      'Gemini Nano 4 is unavailable. On a supported phone, try again on Wi-Fi or enable AICore Developer Preview. You can enter this lot in Sale.',
      'Gemini Nano 4 उपलब्ध नहीं है। समर्थित फ़ोन पर वाई-फ़ाई से फिर कोशिश करें या AICore Developer Preview चालू करें। खेप बिक्री में भी भर सकते हैं।',
    ),
    _ => null,
  };

  String get _message {
    final crop = cropName(widget.crop), weight = _amount(widget.kg);
    return [
      t(
        'Hello, I have $weight kg of $crop available to sell.',
        'नमस्ते, मेरे पास $weight किलो $crop बिक्री के लिए है।',
      ),
      ...?_questionIds?.map((key) => _questions[key]![widget.hindi ? 1 : 0]),
    ].join(' ');
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          for (final child in children) ...[const SizedBox(height: 12), child],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final checked = _reading;
    final message = _deviceMessage;
    final validLot =
        _aliases.containsKey(widget.crop) &&
        widget.kg.isFinite &&
        widget.kg > 0 &&
        widget.kg <= 9007199254740991;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _section(t('Read a harvest note', 'कटाई का नोट पढ़ें'), [
          Text(
            t(
              'On a supported Android phone, prepare Gemini Nano over Wi-Fi once. Your note can then be read offline.',
              'समर्थित Android फ़ोन पर वाई-फ़ाई से Gemini Nano एक बार तैयार करें। फिर नोट ऑफ़लाइन पढ़ा जा सकता है।',
            ),
          ),
          OutlinedButton.icon(
            onPressed: _workingLocal ? null : () => _local(true),
            icon: const Icon(Icons.download_outlined),
            label: Text(t('Prepare device model', 'फ़ोन पर मॉडल तैयार करें')),
          ),
          TextField(
            controller: _note,
            enabled: !_workingLocal,
            maxLength: 1200,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: t('Harvest note', 'कटाई का नोट'),
              hintText: t(
                'I have 275 kg of potatoes ready.',
                'मेरे खेत में २७५ किलो आलू तैयार हैं।',
              ),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {
              _reading = null;
              if (_deviceStatus == 'review' || _deviceStatus == 'invalid') {
                _deviceStatus = null;
              }
            }),
          ),
          FilledButton.icon(
            onPressed: _workingLocal || _note.text.trim().isEmpty
                ? null
                : () => _local(false),
            icon: const Icon(Icons.notes_outlined),
            label: Text(t('Read on this phone', 'इसी फ़ोन पर पढ़ें')),
          ),
          if (_workingLocal) const LinearProgressIndicator(),
          if (message != null)
            Semantics(liveRegion: true, child: Text(message)),
          if (checked != null) ...[
            Text(
              '${cropName(checked.crop)} · ${_amount(checked.kg)} ${t("kg", "किलो")}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('“${checked.cropQuote}” · “${checked.kgQuote}”'),
            FilledButton.tonal(
              onPressed: () => widget.onApply(checked.crop, checked.kg),
              child: Text(t('Use in sale planner', 'बिक्री योजना में भरें')),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        _section(t('Buyer enquiry', 'खरीदार से पूछताछ'), [
          Text(
            validLot
                ? '${cropName(widget.crop)} · ${_amount(widget.kg)} ${t("kg", "किलो")}'
                : t(
                    'Complete a valid lot in Sale first.',
                    'पहले बिक्री में अपनी खेप भरें।',
                  ),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            _nativeCloud
                ? t(
                    'Firebase uses your confirmed lot and market to draft buyer questions. Your harvest note stays on this phone.',
                    'Firebase आपकी खेप और मंडी के आधार पर सवाल तैयार करता है। कटाई का नोट फ़ोन पर रहता है।',
                  )
                : t(
                    'Firebase uses your crop, weight and whether you have a pickup offer to draft questions in this app. Your harvest note stays on this phone.',
                    'Firebase आपकी फसल, वजन और उठान का प्रस्ताव है या नहीं, इसके आधार पर इसी ऐप में सवाल बनाता है। कटाई का नोट फ़ोन पर रहता है।',
                  ),
          ),
          FilledButton.icon(
            onPressed: !validLot || _workingCloud
                ? null
                : () => _cloud(embedded: !_nativeCloud),
            icon: const Icon(Icons.cloud_outlined),
            label: Text(
              t(
                'Draft with Firebase cloud',
                'Firebase क्लाउड से ड्राफ्ट बनाएँ',
              ),
            ),
          ),
          if (_nativeCloud && _cloudStatus == 'failed')
            OutlinedButton.icon(
              onPressed: !validLot || _workingCloud
                  ? null
                  : () => _cloud(embedded: true),
              icon: const Icon(Icons.chat_bubble_outline),
              label: Text(
                t(
                  'Retry in the in-app assistant',
                  'ऐप के सहायक में फिर कोशिश करें',
                ),
              ),
            ),
          if (_workingCloud) const LinearProgressIndicator(),
          if (_cloudStatus == 'failed' || _cloudStatus == 'openFailed')
            Text(
              _cloudStatus == 'openFailed'
                  ? t(
                      'Couldn’t open the buyer enquiry. Try again.',
                      'खरीदार से पूछताछ खुल नहीं सकी। फिर कोशिश करें।',
                    )
                  : t(
                      'Couldn’t generate the enquiry. Check your connection and try again.',
                      'पूछताछ तैयार नहीं हो सकी। इंटरनेट जाँचें और फिर कोशिश करें।',
                    ),
            ),
          if (_questionIds != null) ...[
            Text(
              t(
                'Review before sharing · Firebase in_cloud',
                'साझा करने से पहले जाँचें · Firebase in_cloud',
              ),
            ),
            SelectableText(_message),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _message));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(t('Copied enquiry.', 'सवाल कॉपी किए गए।')),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: Text(t('Copy enquiry', 'सवाल कॉपी करें')),
            ),
          ],
        ]),
      ],
    );
  }
}
