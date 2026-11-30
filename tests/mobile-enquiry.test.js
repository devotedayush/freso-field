import test from 'node:test';
import assert from 'node:assert/strict';
import { readMobileLot } from '../src/mobile-enquiry.js';
import { buyerQuestionPrompt, buyerMessage } from '../src/assistant.js';

const native = '#crop=Tomato&kg=500.0&pickup=0&lang=en';
test('embedded enquiry uses only the selected native lot', () => {
  assert.deepEqual(readMobileLot(native), {
    scenario: { crop: 'Tomato', harvestKg: 500, pickupOption: false }, hindi: false,
  });
  const lot = readMobileLot('#lang=hi&pickup=1&crop=Onion&kg=123.75');
  const prompt = buyerQuestionPrompt(lot.scenario, lot.hindi);
  assert.equal(prompt.split('Selected scenario: ')[1], '{"crop":"Onion","harvestKg":123.75,"pickupOption":true}');
  assert.match(buyerMessage('{"questionIds":["rate","pickup"]}', lot.scenario, true), /123\.75 किलो प्याज़/);
  const small = readMobileLot(native.replace('500.0', '1.0E-9'));
  assert.match(buyerMessage('{"questionIds":["rate"]}', small.scenario, false), /1E-9 kg/);
});

test('a partial, oversized or unrecognized handoff yields no cloud scenario', () => {
  for (const hash of ['', '#', native.slice(1), native.replace('&pickup=0', ''), native + '&market=Other',
    native + '&kg=1000', native.replace('&pickup=0', '&kg=1'),
    native.replace('Tomato', 'Tomato%00'), native.replace('en', 'fr'),
    native.replace('pickup=0', 'pickup=true'), native.replace('500.0', '1'.repeat(210))]) {
    assert.equal(readMobileLot(hash), null, hash);
  }
  for (const kg of ['0', '-1', 'NaN', 'Infinity', '1e309', '1e-999', '9007199254740992', '0x42', '1abc', '', ' ']) {
    assert.equal(readMobileLot(native.replace('500.0', kg)), null, kg);
  }
});
