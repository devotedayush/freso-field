import 'dart:convert';
import 'dart:math' as math;

DateTime indiaDay([DateTime? now]) {
  final day = (now ?? DateTime.now()).toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime.utc(day.year, day.month, day.day);
}

String dayStamp(DateTime day) => day.toIso8601String().split('T').first;

class MarketQuote {
  final String state, district, market, crop, variety, grade, date;
  final double price;
  const MarketQuote(
    this.state,
    this.district,
    this.market,
    this.crop,
    this.variety,
    this.grade,
    this.date,
    this.price,
  );
  String get marketKey => jsonEncode(
    [state, district, market].map((v) => v.toLowerCase()).toList(),
  );
  String get groupKey => jsonEncode(
    [state, crop, variety, grade, date].map((v) => v.toLowerCase()).toList(),
  );
}

class QuoteGroup {
  final List<MarketQuote> markets;
  QuoteGroup(this.markets);
  MarketQuote get first => markets.first;
  int ageDays(DateTime today) =>
      today.difference(DateTime.parse('${first.date}T00:00:00Z')).inDays;
}

List<QuoteGroup> comparableGroups(List<dynamic> rows, {DateTime? today}) {
  final cutoff = dayStamp(today ?? indiaDay());
  final groups = <String, Map<String, MarketQuote?>>{};
  for (final row in rows.whereType<Map>()) {
    String field(String key) =>
        row[key] is String ? (row[key] as String).trim() : '';
    final date = field('date');
    final parsed = DateTime.tryParse('${date}T00:00:00Z');
    final rate = row['modal'];
    if (row['verified'] == false ||
        field('unit') != 'INR/quintal' ||
        parsed == null ||
        dayStamp(parsed) != date ||
        date.compareTo(cutoff) > 0 ||
        rate is! num ||
        !rate.isFinite ||
        rate <= 0) {
      continue;
    }
    final quote = MarketQuote(
      field('state'),
      field('district'),
      field('market'),
      field('crop'),
      field('variety'),
      field('grade'),
      date,
      rate.toDouble(),
    );
    if ([
      quote.state,
      quote.market,
      quote.crop,
      quote.variety,
    ].any((s) => s.isEmpty)) {
      continue;
    }
    final markets = groups.putIfAbsent(quote.groupKey, () => {});
    if (!markets.containsKey(quote.marketKey)) {
      markets[quote.marketKey] = quote;
    } else if (markets[quote.marketKey]?.price != quote.price) {
      markets[quote.marketKey] = null;
    }
  }
  final result = <QuoteGroup>[];
  for (final markets in groups.values) {
    final quotes = markets.values.whereType<MarketQuote>().toList()
      ..sort((a, b) => a.market.compareTo(b.market));
    if (quotes.length >= 2) result.add(QuoteGroup(quotes));
  }
  return result..sort((a, b) {
    final dateOrder = b.first.date.compareTo(a.first.date);
    return dateOrder == 0
        ? a.first.groupKey.compareTo(b.first.groupKey)
        : dateOrder;
  });
}

class RouteCost {
  final MarketQuote quote;
  final double transport, loss, commission;
  const RouteCost(this.quote, this.transport, this.loss, this.commission);
}

class Receipts {
  final String label;
  final RouteCost? route;
  final double sellableKg, gross, fee, transport, net, netPerKg;
  const Receipts(
    this.label,
    this.route,
    this.sellableKg,
    this.gross,
    this.fee,
    this.transport,
    this.net,
    this.netPerKg,
  );
  Map<String, dynamic> toJson() => {
    'label': label,
    'sellableKg': sellableKg,
    'gross': gross,
    'commission': fee,
    'transport': transport,
    'net': net,
    'netPerKg': netPerKg,
    'referencePrice': route?.quote.price,
    'lossPct': route?.loss ?? 0,
    'commissionPct': route?.commission ?? 0,
  };
}

class SaleResult {
  final List<Receipts> options;
  final Receipts? thresholdRoute, alternative;
  final double? breakEven;
  SaleResult(
    this.options,
    this.thresholdRoute,
    this.alternative,
    this.breakEven,
  );
  double get advantage => _money(options[0].net - options[1].net);
  Iterable<Receipts> get winners =>
      options.where((option) => option.net == options.first.net);
}

double _money(double n) {
  if (!n.isFinite || n.abs() > 90071992547409) {
    throw const FormatException('range');
  }
  return (n * 100).roundToDouble() / 100;
}

SaleResult compareSale(double kg, List<RouteCost> routes, {double? farmgate}) {
  if (!kg.isFinite || kg <= 0) throw const FormatException('kg');
  if (routes.length < 2 ||
      routes.map((r) => r.quote.groupKey).toSet().length != 1 ||
      routes.map((r) => r.quote.marketKey).toSet().length != routes.length) {
    throw const FormatException('routes');
  }
  final options = <Receipts>[];
  for (final route in routes) {
    if (!route.transport.isFinite || route.transport < 0) {
      throw const FormatException('transport');
    }
    if (!route.loss.isFinite || route.loss < 0 || route.loss > 100) {
      throw const FormatException('loss');
    }
    if (!route.commission.isFinite ||
        route.commission < 0 ||
        route.commission > 100) {
      throw const FormatException('commission');
    }
    final qty = kg * (1 - route.loss / 100);
    final gross = _money(qty * (route.quote.price / 100));
    final fee = _money(gross * route.commission / 100);
    final transport = _money(route.transport);
    final net = _money(gross - fee - transport);
    options.add(
      Receipts(
        route.quote.market,
        route,
        qty,
        gross,
        fee,
        transport,
        net,
        _money(net / kg),
      ),
    );
  }
  if (farmgate != null) {
    if (!farmgate.isFinite || farmgate < 0) {
      throw const FormatException('buyer');
    }
    final net = _money(kg * farmgate);
    options.add(
      Receipts('Farm-gate buyer', null, kg, net, 0, 0, net, _money(net / kg)),
    );
  }
  options.sort((a, b) => b.net.compareTo(a.net));
  final markets = options.where((o) => o.route != null);
  final high = markets.reduce((a, b) => a.transport >= b.transport ? a : b);
  final alternative = options.firstWhere((r) => r != high);
  final afterFee = high.sellableKg * (1 - high.route!.commission / 100);
  if (markets.every((o) => o.transport == high.transport) || afterFee <= 0) {
    return SaleResult(options, null, null, null);
  }
  final threshold =
      math.max(0, alternative.net + high.transport) / afterFee * 100;
  if (!threshold.isFinite || threshold > 90071992547409) {
    return SaleResult(options, null, null, null);
  }
  return SaleResult(
    options,
    high,
    alternative,
    ((threshold * 100 - 1e-8).ceilToDouble() / 100),
  );
}
