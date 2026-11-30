// A single storage key makes each commit atomic. The origin-wide Web Lock
// protects read/modify/write transactions when several tabs are open.
const storageKey = 'freso-field.notebook.v1';
const entryTypes = new Set(['note', 'task', 'harvest']);

function readState() {
  const raw = globalThis.localStorage.getItem(storageKey);
  if (raw === null) return { plots: [], entries: [], plans: [] };
  const state = JSON.parse(raw);
  if (!state || !['plots', 'entries', 'plans'].every(key => Array.isArray(state[key]))) {
    throw new Error('The saved notebook could not be read.');
  }
  return state;
}

export async function openNotebook() {
  return readState();
}

async function write(change) {
  if (!globalThis.navigator?.locks) {
    throw new Error('Open Freso Field over HTTPS in a browser that supports saving the notebook.');
  }
  return navigator.locks.request(storageKey, () => {
    const state = readState();
    const result = change(state);
    globalThis.localStorage.setItem(storageKey, JSON.stringify(state));
    return result;
  });
}

function requiredText(value, message) {
  if (typeof value !== 'string' || !value.trim()) throw new Error(message);
  return value.trim();
}

function requirePlot(state, id) {
  if (!state.plots.some(plot => plot.id === id)) throw new Error('Choose a saved plot.');
}

function positiveNumber(value, message) {
  const number = typeof value === 'string' && /^\d*\.?\d+$/.test(value.trim()) ? Number(value) : value;
  if (!Number.isFinite(number) || number <= 0) throw new Error(message);
  return number;
}

function calendarDate(date) {
  if (typeof date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(date)) {
    const time = Date.parse(date + 'T00:00:00Z');
    if (Number.isFinite(time) && new Date(time).toISOString().slice(0, 10) === date) return date;
  }
  throw new Error('Choose a valid date in YYYY-MM-DD format.');
}

function identity() {
  return { id: crypto.randomUUID(), createdAt: new Date().toISOString() };
}

export async function addPlot({ name, crop, area } = {}) {
  const plot = {
    ...identity(),
    name: requiredText(name, 'Enter a plot name.'),
    crop: requiredText(crop, 'Enter a crop for this plot.')
  };
  if (typeof area === 'string') {
    if (area.trim()) plot.area = area.trim();
  } else if (area != null) {
    plot.area = positiveNumber(area, 'Enter a valid plot area.');
  }
  return write(state => {
    state.plots.push(plot);
    return plot;
  });
}

export async function addEntry({ plotId, type, text = '', date, kg } = {}) {
  if (!entryTypes.has(type)) throw new Error('Choose a note, task or harvest.');
  if (typeof text !== 'string') throw new Error('Enter text for this journal entry.');
  const harvest = type === 'harvest';
  if (!harvest && kg != null && kg !== '') throw new Error('Record weight on a harvest entry.');
  const entry = {
    ...identity(), plotId, type,
    text: harvest ? text.trim() : requiredText(text, 'Enter text for this journal entry.'),
    date: calendarDate(date),
    kg: harvest ? positiveNumber(kg, 'Enter a harvest weight above zero.') : null,
    done: false
  };
  return write(state => {
    requirePlot(state, plotId);
    state.entries.push(entry);
    return entry;
  });
}

export async function setTaskDone(id, done) {
  if (typeof done !== 'boolean') throw new Error('Choose a valid task status.');
  return write(state => {
    const entry = state.entries.find(item => item.id === id && item.type === 'task');
    if (!entry) throw new Error('Choose a saved task.');
    entry.done = done;
    return entry;
  });
}

export async function savePlan(plotId, snapshot) {
  if (!snapshot || typeof snapshot !== 'object' || Array.isArray(snapshot)) {
    throw new Error('Choose a harvest plan to save.');
  }
  // Copy before waiting for the lock. Later UI edits must not change the plan.
  const copy = JSON.parse(JSON.stringify(snapshot, (key, value) => {
    if (typeof value === 'number' && !Number.isFinite(value)) throw new Error('Plan values must be finite.');
    return value;
  }));
  if (!copy || typeof copy !== 'object' || Array.isArray(copy)) throw new Error('Invalid harvest plan.');
  const plan = { ...identity(), plotId, snapshot: copy };
  return write(state => {
    requirePlot(state, plotId);
    state.plans.push(plan);
    return plan;
  });
}

export async function deletePlan(id) {
  return write(state => {
    const index = state.plans.findIndex(plan => plan.id === id);
    if (index < 0) throw new Error('Choose a saved plan.');
    state.plans.splice(index, 1);
    return id;
  });
}
