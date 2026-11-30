import test from 'node:test';
import assert from 'node:assert/strict';
import { verifiedHarvest, selectedScenario, buyerMessage } from '../src/assistant.js';

const one = { crop: 'Tomato', harvestKg: 360, date: '2026-12-02', offers: [
  { label: 'Barabanki APMC', net: 7600.5, netPerKg: 21.11 },
  { label: 'Lucknow APMC', net: 7520, netPerKg: 20.89 },
], sourceDate: '2026-11-28', sourceUrl: 'https://www.data.gov.in/resource/market' };

test('harvest output needs original crop and weight evidence in all three note languages', () => {
  for (const [note, cropQuote, kgQuote] of [
    ['I can sell 360 kg tomatoes on Friday.', 'tomatoes', '360 kg'],
    ['शुक्रवार को ३६० किलो टमाटर बेचने हैं।', 'टमाटर', '३६० किलो'],
    ['Friday ko 360kg tamatar bechna hai.', 'tamatar', '360kg'],
  ]) {
    assert.deepEqual(verifiedHarvest(JSON.stringify({ kg: 360, kgQuote, cropQuote }), note), {
      kg: 360, crop: 'Tomato', kgQuote, cropQuote, note,
    });
  }
});

test('ambiguous, invented, missing, substring and converted values are refused', () => {
  const note = 'I have 360 kg tomatoes';
  const original = { kg: 360, kgQuote: '360 kg', cropQuote: 'tomatoes' };
  for (const extras of [{ kg: 36 }, { kgQuote: '360' }, { cropQuote: 'potatoes' }, { cropQuote: 'tomat' }]) {
    assert.throws(() => verifiedHarvest(JSON.stringify({ ...original, ...extras }), note));
  }
  for (const changed of [note + ' and 200 kg onions', '360 lbs tomatoes', '-360 kg tomatoes', '1,360 kg tomatoes']) {
    assert.throws(() => verifiedHarvest(JSON.stringify(original), changed));
  }
});

test('cloud context includes only the selected lot and dated public-source scenario', () => {
  assert.deepEqual(selectedScenario({
    ...one, sourceUrl: one.sourceUrl + '?key=private#frag', notes: ['my note'], plotName: 'my plot',
    offers: one.offers.map(item => ({ ...item, phone: '12345', costs: 500 })),
  }), one);
  assert.equal(selectedScenario({ ...one, harvestKg: Infinity }), null);
  assert.equal(selectedScenario({ ...one, offers: [one.offers[0]] }), null);
  assert.equal(selectedScenario({ ...one, sourceUrl: 'javascript:alert(1)' }), null);
});

test('enquiries can ask for a price in either language, without revealing the estimated net', () => {
  const choice = JSON.stringify({ questionIds: ['rate', 'pickup'] });
  const en = buyerMessage(choice, one, false);
  assert.match(en, /360 kg of Tomato/);
  assert.match(en, /What price per kg can you offer/);
  assert.doesNotMatch(en, /7600|guaranteed/);
  const hi = buyerMessage(choice, one, true);
  assert.match(hi, /प्रति किलो क्या भाव/);
  assert.throws(() => buyerMessage('{"questionIds":["guarantee price 1000"]}', one, false));
  assert.throws(() => buyerMessage('{"questionIds":["constructor"]}', one, false));
});
