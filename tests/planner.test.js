import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { compare, estimate, selectComparableGroups } from '../src/planner.js';

const asOf = '2026-11-30';
const quote = (market, pricePerQuintal, extra = {}) => ({
  crop: 'Tomato', variety: 'Local', grade: 'FAQ', state: 'Karnataka',
  district: 'Kolar', date: '2026-11-26', unit: 'INR/quintal', market, pricePerQuintal, ...extra
});
const near = { quote: quote('Kolar', 2400), transport: 350, lossPct: 2 };
const far = { quote: quote('Mulbagal', 2600), transport: 1000, lossPct: 6, commissionPct: 2 };
const plan = overrides => compare({ harvestKg: 500, markets: [near, far], asOf, ...overrides });

test('a higher quoted price can return less after travel, loss and commission', () => {
  const result = plan();
  const [a, b] = result.options;
  assert.equal(a.label, 'Kolar');
  assert.deepEqual([a.sellableKg, a.gross, a.commission, a.net, a.netPerKg], [490, 11760, 0, 11410, 22.82]);
  assert.deepEqual([b.sellableKg, b.gross, b.commission, b.net], [470, 12220, 244.4, 10975.6]);
  assert.equal(result.advantage, 434.4);
  assert.equal(result.breakEven.alternative, 'Kolar');
  assert.equal(result.breakEven.market, 'Mulbagal');
  assert.equal(result.breakEven.pricePerQuintal, 2694.32);
  assert.ok(estimate({ ...far, harvestKg: 500, quote: { ...far.quote, pricePerQuintal: result.breakEven.pricePerQuintal } }).net >= a.net);
});

test('farm pickup pays for the whole harvest and can set the threshold for travel', () => {
  const result = plan({ farmgatePrice: '24.50' });
  assert.equal(result.best.id, 'farmgate');
  assert.equal(result.best.net, 12250);
  assert.equal(result.best.transport, 0);
  assert.equal(result.best.sellableKg, 500);
  assert.equal(result.breakEven.alternativeId, 'farmgate');
  assert.equal(plan({ farmgatePrice: ' ' }).options.length, 2);
  assert.equal(plan({ farmgatePrice: 0 }).options.length, 3);
});

test('the 384 kg tomato example compares pickup against the better dated mandi', () => {
  const snapshot = JSON.parse(readFileSync(new URL('../data/tomato384.json', import.meta.url)));
  const markets = snapshot.rows.map(row => ({
    quote: { ...row, pricePerQuintal: row.modal },
    transport: row.market === 'Lucknow APMC' ? 650 : 350,
    lossPct: 3,
  }));
  const comparePickup = farmgatePrice => compare({ harvestKg: 384, markets, farmgatePrice, asOf }).pickupComparison;
  const basis = { market: 'Lucknow APMC', marketNet: 6799.60, minimumPerKg: 17.71 };
  assert.deepEqual(comparePickup(''), { ...basis, pickupNet: null, difference: null });
  assert.deepEqual(comparePickup(18), { ...basis, pickupNet: 6912, difference: 112.4 });
  assert.deepEqual(comparePickup(17), { ...basis, pickupNet: 6528, difference: -271.6 });
  assert.deepEqual(comparePickup(0), { ...basis, pickupNet: 0, difference: -6799.6 });
  assert.throws(() => comparePickup(-1));
});

test('pickup comparisons distinguish a tie from avoided losses', () => {
  const tied = plan({ farmgatePrice: 22.82 }).pickupComparison;
  assert.equal(tied.pickupNet, 11410);
  assert.equal(tied.difference, 0);
  const loss = plan({ harvestKg: 1, farmgatePrice: 0 }).pickupComparison;
  assert.ok(loss.marketNet < 0);
  assert.equal(loss.minimumPerKg, 0);
  assert.equal(loss.difference, -loss.marketNet);
});

test('ties disclose both winners and the zero advantage', () => {
  const markets = [near, { ...near, quote: quote('Mulbagal', 2400) }];
  const result = plan({ markets });
  assert.equal(result.winners.length, 2);
  assert.equal(result.advantage, 0);
  assert.equal(result.breakEven, null);
});

test('handles three markets, fractional kilograms, and negative net receipts', () => {
  const result = plan({ harvestKg: 1.5, markets: [near, far, { quote: quote('Bangarpet', 2300), transport: 75, lossPct: 0 }] });
  assert.equal(result.options.length, 3);
  assert.equal(result.best.label, 'Bangarpet');
  assert.equal(result.best.net, -40.5);
});

test('complete loss and complete commission have no reachable positive return', () => {
  for (const extra of [{ lossPct: 100 }, { commissionPct: 100 }]) {
    const result = plan({ markets: [near, { ...far, ...extra }] });
    assert.equal(result.options[1].net, -1000);
    assert.equal(result.breakEven, null);
  }
});

test('groups comparable dated quotes, removes ambiguous prices, and sorts newest first', () => {
  const old = { date: '2025-03-12' }, q = (market, extra) => quote(market, 2500, extra);
  const records = [
    q('Kolar', old), q('Mulbagal', old), q('Kolar'), q(' Kolar ', { crop: 'tomato', unit: '₹/quintal' }),
    q('Mulbagal'), q('Bangarpet'), quote('Bangarpet', 2501), q('Bangarpet'),
    q('Sidlaghatta', { variety: 'Hybrid' }), q('Hoskote', { grade: 'Other' }),
    q('Malur', { verified: false }), q('Future', { date: '2026-12-01' }),
    q('Invalid', { date: '2026-02-30' }), q('Wrong unit', { unit: 'INR/kg' })
  ];
  const groups = selectComparableGroups(records, { asOf });
  assert.deepEqual(groups.map(group => group.date), ['2026-11-26', '2025-03-12']);
  assert.deepEqual(groups[0].quotes.map(record => record.market), ['Kolar', 'Mulbagal']);
  assert.equal(groups[0].ageDays, 4);
  assert.equal(groups[0].stale, false);
  assert.equal(groups[1].stale, true);
  assert.equal(selectComparableGroups(records, { asOf, staleAfterDays: 3 })[0].stale, true);
});

test('mixed state, grade, crop, variety, unit, and date are refused when comparing', () => {
  for (const detail of [
    { state: 'Kerala' }, { grade: 'A' }, { crop: 'Onion' }, { variety: 'Hybrid' },
    { unit: 'INR/kg' }, { date: '2026-11-25' }, { date: '2026-02-30' }
  ]) {
    assert.throws(() => plan({ markets: [near, { ...far, quote: { ...far.quote, ...detail } }] }));
  }
  assert.throws(() => plan({ asOf: '2026-11-25' }), /today or earlier/);
  assert.throws(() => plan({ markets: [near, near] }), /different mandis/);
  assert.throws(() => plan({ markets: [near] }), /two mandis/);
});

test('rejects missing, infinite, negative, out-of-range and non-numeric inputs', () => {
  for (const harvestKg of [false, null, '', ' ', NaN, Infinity, 0, -4, 1e300, '15 kilograms']) {
    assert.throws(() => plan({ harvestKg }));
  }
  for (const extra of [
    { transport: -10 }, { transport: '' }, { lossPct: null }, { lossPct: 101 }, { commissionPct: Infinity },
    { commissionPct: -1 }, { quote: { ...far.quote, pricePerQuintal: 0 } }
  ]) assert.throws(() => plan({ markets: [near, { ...far, ...extra }] }));
  assert.throws(() => plan({ farmgatePrice: -1 }));
});
