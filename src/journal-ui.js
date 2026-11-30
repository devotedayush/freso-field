import { addEntry, addPlot, openNotebook, setTaskDone } from './notebook.js';

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function field(label, control) {
  const wrapper = element('label');
  wrapper.append(element('span', label), control);
  return wrapper;
}

function input(name, type = 'text') {
  const node = element('input');
  node.name = name;
  node.type = type;
  return node;
}

function button(text, kind = 'secondary', type = 'button') {
  const node = element('button', text, kind);
  node.type = type;
  return node;
}

function option(value, text) {
  const node = element('option', text);
  node.value = value;
  return node;
}

function localToday() {
  const now = new Date();
  return new Date(now.getTime() - now.getTimezoneOffset() * 60_000).toISOString().slice(0, 10);
}

export function mountJournal({ root, getLang, onPlanHarvest, onChange }) {
  let selectedId = '';
  let state = { plots: [], entries: [], plans: [] };
  let plotDraft = {};
  const drafts = new Map();
  let status = '';
  let showPlotForm = false;
  const body = element('div', null, 'results');
  const message = element('p', '', 'muted');
  message.setAttribute('role', 'status');
  message.setAttribute('aria-live', 'polite');
  root.replaceChildren(body, message);

  const hindi = () => /^hi(?:-|$)/i.test(getLang?.() || '');
  const t = (english, hindiText) => hindi() ? hindiText : english;
  const locale = () => hindi() ? 'hi-IN' : 'en-IN';
  const formatDate = value => new Intl.DateTimeFormat(locale(), {
    day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC'
  }).format(new Date(value));
  const money = n => new Intl.NumberFormat(locale(), {
    style: 'currency', currency: 'INR', maximumFractionDigits: 2
  }).format(n);
  const types = () => ({
    note: t('Note', 'नोट'), task: t('Task', 'काम'), harvest: t('Harvest', 'कटाई')
  });

  function say(text) {
    status = text;
    message.textContent = text;
  }

  async function refresh() {
    try {
      state = await openNotebook();
      if (!state.plots.some(p => p.id === selectedId)) selectedId = state.plots[0]?.id || '';
      render();
    } catch {
      say(t('Your notebook could not be opened. Check this browser’s site storage.',
        'नोटबुक नहीं खुली। ब्राउज़र की साइट स्टोरेज सेटिंग जाँचें।'));
    }
  }

  async function writeWith(control, action, success) {
    control.disabled = true;
    try {
      await action();
    } catch (error) {
      say(hindi() ? 'बदलाव सहेजा नहीं गया। भरी गई जानकारी और ब्राउज़र की स्टोरेज जाँचें।'
        : (error.message || 'Could not save this change. Check your browser storage.'));
      control.disabled = false;
      return;
    }
    say(success);
    await refresh();
    await onChange?.();
  }

  function plotEditor() {
    const details = element('details');
    details.open = !state.plots.length || showPlotForm;
    details.ontoggle = () => { if (details.isConnected) showPlotForm = details.open; };
    details.append(element('summary', t('Add a plot', 'नया खेत जोड़ें')));
    const form = element('form');
    const name = input('plotName'), crop = input('crop'), area = input('area');
    name.required = crop.required = true;
    for (const control of [name, crop, area]) {
      control.value = plotDraft[control.name] || '';
      control.oninput = () => { plotDraft[control.name] = control.value; };
    }
    const fields = element('div', null, 'grid2');
    fields.append(field(t('Plot name', 'खेत का नाम'), name), field(t('Crop', 'फसल'), crop));
    const save = button(t('Save plot', 'खेत सहेजें'), 'primary', 'submit');
    form.append(fields, field(t('Area and unit (optional)', 'क्षेत्रफल और इकाई (वैकल्पिक)'), area), save);
    form.onsubmit = event => {
      event.preventDefault();
      if (save.disabled) return;
      void writeWith(save, async () => {
        const plot = await addPlot({ name: name.value, crop: crop.value, area: area.value });
        selectedId = plot.id;
        plotDraft = {};
        showPlotForm = false;
      }, t('Plot saved.', 'खेत सहेजा गया।'));
    };
    details.append(form);
    return details;
  }

  function entryEditor(plot) {
    const card = element('section', null, 'card');
    card.append(element('h3', t('Add an entry', 'नई प्रविष्टि जोड़ें')));
    const form = element('form');
    const draft = drafts.get(plot.id) || { type: 'note', date: localToday(), kg: '', text: '' };
    drafts.set(plot.id, draft);
    const kind = element('select');
    kind.name = 'entryType';
    for (const [key, label] of Object.entries(types())) kind.append(option(key, label));
    kind.value = draft.type;
    const date = input('entryDate', 'date');
    date.required = true;
    date.value = draft.date;
    const text = element('textarea');
    text.name = 'entryText';
    text.rows = 2;
    text.value = draft.text;
    const kg = input('harvestKg', 'number');
    kg.min = '0';
    kg.step = 'any';
    kg.value = draft.kg;
    const weight = field(t('Harvest weight (kg)', 'कटाई का वज़न (किलो)'), kg);
    const description = field('', text);
    const adjust = () => {
      const harvest = kind.value === 'harvest';
      weight.hidden = !harvest;
      kg.disabled = !harvest;
      kg.required = harvest;
      kg.setCustomValidity(harvest && kg.value !== '' && Number(kg.value) <= 0
        ? t('Enter a weight above zero.', 'शून्य से अधिक वज़न भरें।') : '');
      text.required = !harvest;
      description.firstElementChild.textContent = kind.value === 'task' ? t('Task description', 'काम का विवरण')
        : harvest ? t('Harvest note (optional)', 'कटाई का नोट (वैकल्पिक)') : t('Note', 'नोट');
    };
    kind.onchange = () => { draft.type = kind.value; adjust(); };
    date.oninput = () => { draft.date = date.value; };
    text.oninput = () => { draft.text = text.value; };
    kg.oninput = () => { draft.kg = kg.value; adjust(); };
    adjust();
    const fields = element('div', null, 'grid2');
    fields.append(field(t('Entry type', 'प्रविष्टि का प्रकार'), kind), field(t('Date', 'तारीख'), date));
    const save = button(t('Save entry', 'प्रविष्टि सहेजें'), 'primary', 'submit');
    form.append(fields, weight, description, save);
    form.onsubmit = event => {
      event.preventDefault();
      if (save.disabled) return;
      void writeWith(save, async () => {
        await addEntry({ plotId: plot.id, type: kind.value, date: date.value, text: text.value,
          kg: kind.value === 'harvest' ? kg.value : null });
        drafts.delete(plot.id);
      }, t('Entry saved.', 'प्रविष्टि सहेजी गई।'));
    };
    card.append(form);
    return card;
  }

  function journalHistory(plot) {
    const card = element('section', null, 'card');
    card.append(element('h3', t('Plot journal', 'खेत की डायरी')));
    const entries = state.entries.filter(e => e.plotId === plot.id).reverse().sort((a, b) => b.date.localeCompare(a.date));
    if (!entries.length) card.append(element('p', t('Your first entry will appear here.', 'आपकी पहली प्रविष्टि यहाँ दिखेगी।'), 'muted'));
    for (const entry of entries) {
      const row = element('article');
      let title = types()[entry.type];
      if (entry.type === 'harvest') title += ' · ' + new Intl.NumberFormat(locale(), { maximumFractionDigits: 3 }).format(entry.kg) + t(' kg', ' किलो');
      if (entry.type === 'task') title += entry.done ? t(' · Done', ' · पूरा') : t(' · Open', ' · बाकी');
      row.append(element('strong', title), element('p', formatDate(entry.date + 'T00:00:00Z'), 'muted'));
      if (entry.text) row.append(element('p', entry.text));
      if (entry.type === 'task') {
        const toggle = button(entry.done ? t('Reopen task', 'काम फिर खोलें') : t('Mark done', 'पूरा चिह्नित करें'));
        toggle.onclick = () => void writeWith(toggle, () => setTaskDone(entry.id, !entry.done),
          entry.done ? t('Task reopened.', 'काम फिर खोला गया।') : t('Task marked done.', 'काम पूरा हुआ।'));
        row.append(toggle);
      }
      if (entry.type === 'harvest' && onPlanHarvest) {
        const compare = button(t('Plan this harvest sale', 'इस उपज की बिक्री की योजना बनाएँ'));
        compare.onclick = async () => {
          try {
            await onPlanHarvest({ plotId: plot.id, crop: plot.crop, kg: entry.kg, date: entry.date });
          } catch (error) {
            say(error.message || t('This harvest could not be opened.', 'इस उपज की योजना नहीं खुली।'));
            message.scrollIntoView({ block: 'nearest' });
          }
        };
        row.append(compare);
      }
      card.append(row);
    }
    return card;
  }

  function savedPlans(plot) {
    const card = element('section', null, 'card');
    card.append(element('h3', t('Saved sale plans', 'सहेजी गई बिक्री योजनाएँ')));
    const plans = state.plans.filter(plan => plan.plotId === plot.id).reverse();
    if (!plans.length) card.append(element('p', t('Plans saved for this plot will appear here.', 'इस खेत की सहेजी गई योजनाएँ यहाँ दिखेंगी।'), 'muted'));
    for (const plan of plans) {
      const { snapshot } = plan;
      const best = snapshot.best;
      const row = element('article');
      const route = best?.label === 'Farmgate buyer' ? t('Farmgate buyer', 'खेत से खरीदने वाला खरीदार') : best?.label;
      row.append(element('strong', route || plot.crop));
      const metadata = [snapshot.crop || plot.crop];
      if (Number.isFinite(snapshot.harvestKg)) metadata.push(new Intl.NumberFormat(locale()).format(snapshot.harvestKg) + t(' kg', ' किलो'));
      const pickup = new Date(snapshot.pickupDate + 'T00:00:00Z');
      if (Number.isFinite(pickup.getTime())) metadata.push(t('Pickup', 'उठान') + ' ' + formatDate(pickup));
      row.append(element('p', metadata.join(' · '), 'muted'));
      if (Number.isFinite(best?.net)) {
        row.append(element('p', t('Estimated net receipts', 'अनुमानित शुद्ध प्राप्ति') + ' · ' + money(best.net)));
      }
      card.append(row);
    }
    return card;
  }

  function render() {
    const plot = state.plots.find(item => item.id === selectedId);
    const picker = element('section', null, 'card');
    if (plot) {
      const select = element('select');
      select.name = 'journalPlot';
      for (const item of state.plots) select.append(option(item.id, item.name + ' · ' + item.crop));
      select.value = plot.id;
      select.onchange = () => { selectedId = select.value; say(''); render(); };
      picker.append(field(t('Selected plot', 'चुना हुआ खेत'), select));
      if (plot.area) picker.append(element('p', String(plot.area), 'muted'));
    } else {
      picker.append(element('h3', t('Your plots', 'आपके खेत')), element('p',
        t('Add a plot to keep its notes, tasks and harvests together.', 'खेत जोड़ें और उसके नोट, काम और कटाई एक जगह दर्ज करें।'), 'muted'));
    }
    picker.append(plotEditor());
    body.replaceChildren(picker);
    if (plot) body.append(entryEditor(plot), journalHistory(plot), savedPlans(plot));
    message.textContent = status;
  }
  void refresh();
  return { refresh };
}
