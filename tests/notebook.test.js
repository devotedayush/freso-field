import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { addEntry, addPlot, deletePlan, openNotebook, savePlan, setTaskDone } from '../src/notebook.js';

// Browser-owned APIs are replaced only in this isolated test process.
let disk;
let lockRequests;
beforeEach(() => {
  disk = new Map();
  Object.defineProperty(globalThis, 'localStorage', {
    configurable: true,
    value: {
      getItem: key => disk.get(key) ?? null,
      setItem: (key, value) => disk.set(key, value)
    }
  });
  let queue = Promise.resolve();
  lockRequests = [];
  Object.defineProperty(globalThis, 'navigator', {
    configurable: true,
    value: { locks: { request(name, callback) {
      lockRequests.push(name);
      const pending = queue.then(callback);
      queue = pending.catch(() => {});
      return pending;
    } } }
  });
});

const date = '2028-02-29';
const plotInput = { name: ' River plot ', crop: ' Tomato ', area: '1.5 acres' };

test('new notebook is empty and two saved plots survive a new module instance', async () => {
  assert.deepEqual(await openNotebook(), { plots: [], entries: [], plans: [] });
  assert.equal(disk.size, 0);
  const first = await addPlot(plotInput);
  const second = await addPlot({ name: 'Orchard', crop: 'Mango' });
  assert.equal(first.name, 'River plot');
  assert.equal(first.crop, 'Tomato');
  assert.equal(first.area, '1.5 acres');
  assert.ok(Number.isFinite(Date.parse(first.createdAt)));
  assert.notEqual(first.id, second.id);
  const reopened = await import('../src/notebook.js?reopened');
  assert.deepEqual((await reopened.openNotebook()).plots, [first, second]);
});

test('two module instances serialize concurrent entries using the same origin lock', async () => {
  const other = await import('../src/notebook.js?another-tab');
  const plot = await addPlot(plotInput);
  const otherPlot = await other.addPlot({ name: 'Hill', crop: 'Peas' });
  const tasks = await Promise.all(Array.from({ length: 30 }, (_, index) => {
    const [add, plotId] = index % 2 ? [other.addEntry, otherPlot.id] : [addEntry, plot.id];
    return add({ plotId, type: 'task', text: 'Check row ' + index, date });
  }));
  await Promise.all([setTaskDone(tasks[0].id, true), other.setTaskDone(tasks[1].id, true)]);
  const entries = (await openNotebook()).entries;
  assert.equal(entries.length, 30);
  assert.equal(new Set(entries.map(entry => entry.id)).size, 30);
  assert.equal(entries.filter(entry => entry.plotId === plot.id).length, 15);
  assert.equal(entries.filter(entry => entry.done).length, 2);
  assert.equal((await setTaskDone(tasks[0].id, false)).done, false);
  assert.equal(lockRequests.length, 35);
  assert.equal(new Set(lockRequests).size, 1);
});

test('notes and weighed harvests preserve the plot, exact date and optional harvest note', async () => {
  const { id: plotId } = await addPlot(plotInput);
  const note = await addEntry({ plotId, type: 'note', text: ' Watered. ', date });
  const harvest = await addEntry({ plotId, type: 'harvest', kg: '12.5', date });
  assert.equal(note.text, 'Watered.');
  assert.equal(note.kg, null);
  assert.equal(harvest.kg, 12.5);
  assert.equal(harvest.text, '');
  assert.deepEqual((await openNotebook()).entries, [note, harvest]);
  await assert.rejects(setTaskDone(note.id, true), /saved task/);
});

test('plan captures the input at click time and deletion only removes that plan', async () => {
  const { id } = await addPlot(plotInput);
  const snapshot = { options: [{ net: 1200 }], crop: 'Tomato' };
  const pending = savePlan(id, snapshot);
  snapshot.options[0].net = 300;
  const first = await pending;
  assert.equal(first.snapshot.options[0].net, 1200);
  const second = await savePlan(id, snapshot);
  const { plans } = await openNotebook();
  plans[0].snapshot.options[0].net = -1;
  assert.equal((await openNotebook()).plans[0].snapshot.options[0].net, 1200);
  assert.equal(await deletePlan(first.id), first.id);
  assert.deepEqual((await openNotebook()).plans, [second]);
});

test('invalid fields and broken references leave existing records untouched', async () => {
  const { id: plotId } = await addPlot(plotInput);
  const before = await openNotebook();
  await assert.rejects(addPlot({ name: ' ', crop: 'Beans' }));
  await assert.rejects(addPlot({ name: 'Field', crop: '' }));
  await assert.rejects(addEntry({ plotId, type: 'note', text: 'Weed', date: '2026-02-29' }));
  await assert.rejects(addEntry({ plotId, type: 'task', text: ' ', date }));
  await assert.rejects(addEntry({ plotId, type: 'other', text: 'x', date }));
  await assert.rejects(addEntry({ plotId, type: 'harvest', kg: -1, date }));
  await assert.rejects(addEntry({ plotId, type: 'harvest', kg: Infinity, date }));
  await assert.rejects(addEntry({ plotId: 'missing', type: 'task', text: 'Irrigate', date }));
  await assert.rejects(setTaskDone('missing', true));
  await assert.rejects(setTaskDone('missing', 'true'));
  await assert.rejects(savePlan('missing', { crop: 'Rice' }));
  await assert.rejects(savePlan(plotId, null));
  await assert.rejects(savePlan(plotId, { net: NaN }));
  await assert.rejects(deletePlan('missing'));
  assert.deepEqual(await openNotebook(), before);
});

test('storage failures reject without replacing or claiming a saved record', async () => {
  await addPlot(plotInput);
  const before = await openNotebook();
  localStorage.setItem = () => { throw new Error('Storage quota reached.'); };
  await assert.rejects(addPlot({ name: 'Field 2', crop: 'Beans' }), /quota/);
  assert.deepEqual(await openNotebook(), before);
  const key = [...disk.keys()][0];
  disk.set(key, 'damaged value');
  await assert.rejects(addPlot(plotInput));
  assert.equal(disk.get(key), 'damaged value');
});
