// Values passed to this module are in rupees, kilograms and percentage points.
// The quote provider supplies vetted modal prices. A quintal equals 100 kg.
const DAY = 86_400_000;
const QUINTAL_KG = 100;
const UNIT = 'INR/quintal';

function numeric(value, label, { min = 0, max = Infinity, positive = false } = {}) {
  const n = typeof value === 'number' ? value
    : typeof value === 'string' && /^\d*\.?\d+$/.test(value.trim()) ? Number(value.trim()) : NaN;
  if (!Number.isFinite(n) || n < min || n > max || (positive && n === 0)) {
    if (max === 100) throw new Error(`Enter ${label} from 0 to 100 percent.`);
    throw new Error(`Enter a valid ${label}${positive ? ' greater than zero' : ' of zero or more'}.`);
  }
  return n;
}

function clean(value) {
  return typeof value === 'string' ? value.trim().replace(/\s+/g, ' ') : '';
}

function optional(value) {
  return value == null || (typeof value === 'string' && !value.trim());
}

function dateTime(date) {
  if (typeof date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(date)) throw new Error('Use a date in YYYY-MM-DD format.');
  const time = Date.parse(date + 'T00:00:00Z');
  if (!Number.isFinite(time) || new Date(time).toISOString().slice(0, 10) !== date) throw new Error('Use a valid calendar date.');
  return time;
}

function indiaToday() {
  return new Date(Date.now() + 330 * 60_000).toISOString().slice(0, 10);
}

function vettedQuote(record) {
  if (!record || typeof record !== 'object' || record.verified === false) throw new Error('Choose a verified market quote.');
  const market = clean(record.market), crop = clean(record.crop), variety = clean(record.variety);
  if (!market || !crop || !variety) throw new Error('Each quote needs a market, crop and variety.');
  const unit = clean(record.unit).toLowerCase();
  if (!/^(?:inr|rs\.?|₹)\s*(?:\/|per)\s*(?:quintal|qtl\.?|100\s*kg)$/.test(unit)) throw new Error('Use prices in rupees per quintal.');
  dateTime(record.date);
  const pricePerQuintal = numeric(record.pricePerQuintal, 'quoted price', { positive: true });
  return {
    ...record, crop, variety, market, unit: UNIT, pricePerQuintal,
    state: clean(record.state), district: clean(record.district), grade: clean(record.grade)
  };
}

function identity(parts) {
  return JSON.stringify(parts.map(value => value.toLowerCase()));
}

function groupId(quote) {
  return identity([quote.state, quote.crop, quote.variety, quote.grade, quote.date, quote.unit]);
}

function marketId(quote) {
  return identity([quote.state, quote.district, quote.market]);
}

function freshness(date, today, threshold) {
  const ageDays = (today - dateTime(date)) / DAY;
  if (ageDays < 0) throw new Error('Choose a quote dated today or earlier.');
  return { ageDays, stale: ageDays > threshold };
}

/** Build same-day groups with at least two distinct, unambiguous market prices. */
export function selectComparableGroups(quotes, { asOf = indiaToday(), staleAfterDays = 7 } = {}) {
  const today = dateTime(asOf);
  const threshold = numeric(staleAfterDays, 'quote age limit');
  const groups = new Map();
  for (const record of quotes) {
    let quote, age;
    try {
      quote = vettedQuote(record);
      age = freshness(quote.date, today, threshold);
    } catch {
      continue;
    }
    const key = groupId(quote);
    if (!groups.has(key)) {
      const { crop, variety, grade, state, date, unit } = quote;
      groups.set(key, { key, crop, variety, grade, state, date, unit, ...age, markets: new Map() });
    }
    const markets = groups.get(key).markets;
    const id = marketId(quote);
    if (!markets.has(id)) markets.set(id, quote);
    else if (markets.get(id)?.pricePerQuintal !== quote.pricePerQuintal) markets.set(id, null);
  }
  const results = [];
  for (const { markets, ...group } of groups.values()) {
    const quotes = [...markets.values()].filter(Boolean).sort((a, b) => a.market.localeCompare(b.market));
    if (quotes.length >= 2) results.push({ ...group, quotes });
  }
  return results.sort((a, b) => b.date.localeCompare(a.date) || a.key.localeCompare(b.key));
}

function amount(value) {
  if (!Number.isFinite(value) || Math.abs(value) > Number.MAX_SAFE_INTEGER / 100) {
    throw new Error('These values exceed the supported calculation range.');
  }
  return Math.round((value + Number.EPSILON) * 100) / 100 || 0;
}

/** Estimate receipts from a mandi. Commission applies to gross sale proceeds. */
export function estimate({ harvestKg, quote: record, transport, lossPct, commissionPct }) {
  const kg = numeric(harvestKg, 'harvest in kg', { positive: true });
  const quote = vettedQuote(record);
  const trip = numeric(transport, 'transport cost');
  const loss = numeric(lossPct, 'loss', { max: 100 });
  const rate = optional(commissionPct) ? 0 : numeric(commissionPct, 'commission', { max: 100 });
  const sellableKg = kg * (1 - loss / 100);
  const gross = amount(sellableKg * (quote.pricePerQuintal / QUINTAL_KG));
  const commission = amount(gross * (rate / 100));
  const cost = amount(trip);
  const net = amount(gross - commission - cost);
  return {
    id: marketId(quote), type: 'market', label: quote.market, quote, harvestKg: kg,
    sellableKg, lossPct: loss, commissionPct: rate, gross, commission, transport: cost, net, netPerKg: amount(net / kg)
  };
}

function farmgateOption(kg, price) {
  const pricePerKg = numeric(price, 'buyer offer per kg');
  const net = amount(kg * pricePerKg);
  return {
    id: 'farmgate', type: 'farmgate', label: 'Farmgate buyer', harvestKg: kg, pricePerKg,
    sellableKg: kg, lossPct: 0, commissionPct: 0, gross: net, commission: 0,
    transport: 0, net, netPerKg: amount(net / kg)
  };
}

function breakEvenPrice(options) {
  const markets = options.filter(option => option.type === 'market');
  const highestCost = markets.reduce((highest, option) => option.transport > highest.transport ? option : highest);
  if (markets.every(option => option.transport === highestCost.transport)) return null;
  const alternative = options.find(option => option.id !== highestCost.id);
  const afterCommissionKg = highestCost.sellableKg * (1 - highestCost.commissionPct / 100);
  if (afterCommissionKg === 0) return null;
  const requiredGross = Math.max(0, alternative.net + highestCost.transport);
  const raw = requiredGross / afterCommissionKg * QUINTAL_KG;
  // Round the threshold upwards so a displayed two-decimal quote covers the target.
  const pricePerQuintal = amount(Math.ceil(raw * 100 - 1e-8) / 100);
  return {
    market: highestCost.label, marketId: highestCost.id, alternative: alternative.label, alternativeId: alternative.id,
    pricePerQuintal, pricePerKg: pricePerQuintal / QUINTAL_KG
  };
}

/** Rank complete routes by net receipts, retaining ties to the nearest paise. */
export function compare({ harvestKg, markets, farmgatePrice, asOf = indiaToday(), staleAfterDays = 7 }) {
  const kg = numeric(harvestKg, 'harvest in kg', { positive: true });
  if (!Array.isArray(markets) || markets.length < 2) throw new Error('Choose at least two mandis to compare.');
  const options = markets.map(market => estimate({ ...market, harvestKg: kg }));
  if (new Set(options.map(option => groupId(option.quote))).size !== 1) {
    throw new Error('Choose prices for the same state, crop, variety, grade, unit and date.');
  }
  if (new Set(options.map(option => option.id)).size !== options.length) throw new Error('Choose different mandis.');
  const age = freshness(options[0].quote.date, dateTime(asOf), numeric(staleAfterDays, 'quote age limit'));
  if (!optional(farmgatePrice)) options.push(farmgateOption(kg, farmgatePrice));
  options.sort((a, b) => b.net - a.net);
  const [best, next] = options;
  const bestMarket = options.find(option => option.type === 'market');
  const pickup = options.find(option => option.type === 'farmgate');
  return {
    options, best, winners: options.filter(option => option.net === best.net),
    pickupComparison: {
      market: bestMarket.label,
      marketNet: bestMarket.net,
      minimumPerKg: Math.max(0, Math.ceil(bestMarket.net / kg * 100 - 1e-8) / 100),
      pickupNet: pickup?.net ?? null,
      difference: pickup ? amount(pickup.net - bestMarket.net) : null
    },
    advantage: amount(best.net - next.net), breakEven: breakEvenPrice(options), ...age
  };
}
