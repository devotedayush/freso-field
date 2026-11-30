import { compare, selectComparableGroups } from "./planner.js";
import { openNotebook, savePlan } from "./notebook.js";
import { mountJournal } from "./journal-ui.js";
import { mountAssistant } from "./assistant.js";

const $ = (id) => document.getElementById(id);
const elem = (tag, text, cls) =>
  Object.assign(document.createElement(tag), {
    textContent: text ?? "",
    className: cls ?? "",
  });
const str = (en, hi) => (lang === "hi" ? hi : en);
const cropMap = { Tomato: "टमाटर", Potato: "आलू", Onion: "प्याज" };
const cropName = (c) => (lang === "hi" ? (cropMap[c] ?? c) : c);
const money = (n) =>
  new Intl.NumberFormat(lang === "hi" ? "hi-IN" : "en-IN", {
    style: "currency",
    currency: "INR",
    maximumFractionDigits: 2,
  })
    .format(n)
    .replace(/\.00$/, "");
const dateLabel = (d) =>
  new Intl.DateTimeFormat(lang === "hi" ? "hi-IN" : "en-IN", {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(d + "T00:00:00Z"));
const today = () => new Date(Date.now() + 19800000).toISOString().slice(0, 10);
const store = "freso-sale-input-v1";
const tomatoExample = new URLSearchParams(location.search).get("example") === "tomato384";
let lang = localStorage.getItem("freso-language") === "hi" ? "hi" : "en",
  data,
  groups = [],
  group,
  options = [],
  result = null,
  ai,
  journal;
let selectedPlot = "",
  draft = {};
try {
  if (!tomatoExample) draft = JSON.parse(localStorage.getItem(store) || "{}") || {};
} catch {}
function status(msg) {
  $("saveStatus").textContent = msg;
}
function labelFor(option) {
  return option.type === "farmgate"
    ? str("Farm-gate buyer", "खेत पर खरीदार")
    : option.label;
}
function connectivity() {
  $("net").textContent = navigator.onLine
    ? str("● Online", "● ऑनलाइन")
    : str("○ Offline", "○ ऑफलाइन");
}
function fixedLabels() {
  document.documentElement.lang = lang;
  document
    .querySelectorAll("[data-en]")
    .forEach((n) => (n.textContent = n.dataset[lang]));
  $("lang").textContent = lang === "hi" ? "English" : "हिन्दी";
  connectivity();
}
function route() {
  const [viewName, params] = location.hash.slice(1).split("?", 2);
  if (viewName === "assistant" && params && group && ai) {
    const lot = new URLSearchParams(params);
    const crop = lot.get("crop");
    const kg = Number(lot.get("kg"));
    if (Object.hasOwn(cropMap, crop) && Number.isFinite(kg) && kg > 0 && kg <= 1e8) {
      checkCrop(crop);
      $("kg").value = kg;
      calculate();
    }
    history.replaceState(null, "", "#assistant");
  }
  const name = ["plan", "farm", "assistant"].includes(viewName) && !(tomatoExample && viewName === "farm")
    ? viewName
    : "plan";
  for (const view of document.querySelectorAll(".view"))
    view.hidden = view.id !== name;
  for (const a of document.querySelectorAll("nav a"))
    (a.toggleAttribute("data-active", a.hash === "#" + name),
      a.hash === "#" + name
        ? a.setAttribute("aria-current", "page")
        : a.removeAttribute("aria-current"));
  if (name === "farm") journal?.refresh();
  if (name === "assistant") ai?.refresh();
  window.scrollTo(0, 0);
}
function cropChoices() {
  const select = $("group");
  select.replaceChildren();
  for (const g of groups)
    select.add(
      new Option(
        cropName(g.crop) +
          " · " +
          (g.variety === "Other"
            ? str("Other variety", "अन्य किस्म")
            : g.variety) +
          " · " +
          g.grade + " · " + dateLabel(g.date),
        g.key,
      ),
    );
  select.value = group.key;
}
function defaultMarkets(g) {
  const pick = (term) =>
    g.quotes.find((r) => r.market.toLowerCase().includes(term))?.market;
  const first = pick("barabanki") ?? g.quotes[0].market;
  const second = [
    pick("lucknow"),
    pick("safdarganj"),
    ...g.quotes.map((r) => r.market),
  ].find((v) => v && v !== first);
  return [first, second];
}
function setupRoutes(useStored) {
  const defaults = defaultMarkets(group);
  options = defaults.map((market, i) => {
    const stored = useStored ? draft.routes?.[i] : null;
    return {
      market:
        stored && group.quotes.some((r) => r.market === stored.market)
          ? stored.market
          : market,
      transport: stored?.transport ?? (i === 0 ? "350" : "650"),
      lossPct: stored?.lossPct ?? "3",
      commissionPct: stored?.commissionPct ?? "0",
    };
  });
  if (options[0].market === options[1].market)
    options[1].market = group.quotes.find(
      (q) => q.market !== options[0].market,
    ).market;
  renderRoutes();
}
function renderRoutes() {
  const root = $("routes");
  root.replaceChildren();
  options.forEach((opt, i) => {
    const box = elem("div", null, "route"),
      label = elem("label", str("Market ", "मंडी ") + (i + 1)),
      select = document.createElement("select");
    select.id = "market" + i;
    group.quotes.forEach((q) => select.add(new Option(q.market, q.market)));
    select.value = opt.market;
    select.onchange = () => {
      opt.market = select.value;
      renderRoutes();
      calculate();
    };
    label.append(select);
    box.append(label);
    const quote = group.quotes.find((q) => q.market === opt.market);
    box.append(
      elem(
        "small",
        str("Reported modal price ", "दर्ज प्रचलित भाव ") +
          money(quote.pricePerQuintal) +
          "/100 kg · " +
          dateLabel(quote.date),
      ),
    );
    const fields = elem("div", null, "grid3");
    for (const [field, en, hi, unit] of [
      ["transport", "Transport", "भाड़ा", "₹"],
      ["lossPct", "Unsold / loss", "नुकसान", "%"],
      ["commissionPct", "Commission", "कमीशन", "%"],
    ]) {
      const l = elem("label", str(en, hi) + " (" + unit + ")");
      const input = document.createElement("input");
      input.type = "number";
      input.min = "0";
      input.step = "any";
      if (unit === "%") input.max = "100";
      input.id = field + i;
      input.value = opt[field];
      input.oninput = () => {
        opt[field] = input.value;
        calculate();
      };
      l.append(input);
      fields.append(l);
    }
    box.append(fields);
    root.append(box);
  });
}
function context() {
  if (!result) return null;
  return {
    plotName: $("plot").selectedOptions[0]?.textContent ?? "",
    crop: group.crop,
    harvestKg: Number($("kg").value),
    date: $("pickup").value,
    offers: result.options.map((o) => ({
      label: o.label,
      net: o.net,
      netPerKg: o.netPerKg,
    })),
    sourceDate: group.date,
    sourceUrl: data.sourceUrl,
  };
}
function pickupSummary({ market, marketNet, minimumPerKg, pickupNet, difference }) {
  if (pickupNet === null) {
    if (marketNet < 0) return str(
      `Even ₹0/kg for farm pickup leaves you better off than ${market}, where the estimated net is ${money(marketNet)}.`,
      `${market} की अनुमानित शुद्ध रकम ${money(marketNet)} है। खेत से उठान पर ₹0/किलो भी इससे बेहतर है।`,
    );
    return str(
      `For pickup of the whole lot, ask at least ${money(minimumPerKg)}/kg to match or beat ${market} after costs (${money(marketNet)}).`,
      `पूरी खेप खेत से उठाने पर कम से कम ${money(minimumPerKg)}/किलो माँगें। इससे ${market} की खर्च के बाद की रकम (${money(marketNet)}) या उससे अधिक मिलेगी।`,
    );
  }
  const net = money(pickupNet);
  if (difference === 0) return str(
    `Estimated farm pickup is ${net}. That matches ${market} after costs.`,
    `खेत से उठान पर अनुमानित रकम ${net} है। खर्च के बाद ${market} से भी इतनी ही रकम मिलेगी।`,
  );
  const delta = money(Math.abs(difference));
  return str(
    `Estimated farm pickup is ${net}. That’s ${delta} ${difference > 0 ? "more" : "less"} than ${market} after costs.`,
    `खेत से उठान पर अनुमानित रकम ${net} है। खर्च के बाद ${market} की तुलना में ${delta} ${difference > 0 ? "ज़्यादा" : "कम"}।`,
  );
}
function calculate() {
  const destination = $("breakdown");
  destination.replaceChildren();
  $("bars").replaceChildren();
  $("threshold").textContent = "";
  $("basis").textContent = "";
  status("");
  try {
    if (!$("pickup").value)
      throw Error(str("Choose a pickup date.", "उठान की तारीख चुनें।"));
    if ($("buyer").validity.badInput)
      throw Error("Enter a valid buyer offer per kg of zero or more.");
    result = compare({
      harvestKg: $("kg").value,
      markets: options.map((o) => ({
        ...o,
        quote: group.quotes.find((q) => q.market === o.market),
      })),
      farmgatePrice: $("buyer").value,
    });
    $("netvalue").textContent = money(result.best.net);
    $("winner").textContent =
      result.winners.map(labelFor).join(" / ") +
      " · " +
      str("highest estimated net", "सबसे अधिक अनुमानित शुद्ध रकम");
    const max = Math.max(1, ...result.options.map((o) => Math.abs(o.net)));
    const table = document.createElement("table"),
      head = table.createTHead().insertRow();
    for (const [en, hi] of [
      ["Option", "विकल्प"],
      ["Saleable kg", "बिक्री योग्य किलो"],
      ["Gross", "कुल रकम"],
      ["Transport", "भाड़ा"],
      ["Commission", "कमीशन"],
      ["Net", "शुद्ध रकम"],
    ])
      head.append(elem("th", str(en, hi)));
    const body = table.createTBody();
    for (const o of result.options) {
      const row = elem("div", null, "barrow"),
        track = elem("div", null, "track"),
        fill = elem("div", null, "fill");
      fill.style.width = (100 * Math.max(0, o.net)) / max + "%";
      track.append(fill);
      row.append(
        elem("span", labelFor(o)),
        track,
        elem("strong", money(o.net)),
      );
      $("bars").append(row);
      const tr = body.insertRow();
      [
        labelFor(o),
        Number(o.sellableKg.toFixed(2)),
        ...["gross", "transport", "commission", "net"].map((k) => money(o[k])),
      ].forEach((v) => (tr.insertCell().textContent = v));
    }
    const scroll = elem("div", null, "scroll");
    scroll.append(table);
    destination.append(scroll);
    $("basis").textContent =
      (result.stale ? str("Older price snapshot. ", "पुराने भाव। ") : "") +
      str("Wholesale observations from ", "थोक भाव की तारीख ") +
      dateLabel(group.date) +
      str(
        ". Confirm the rate before travelling.",
        ". यात्रा से पहले भाव की पुष्टि करें।",
      );
    $("threshold").textContent = pickupSummary(result.pickupComparison);
  } catch (e) {
    result = null;
    $("netvalue").textContent = "—";
    $("winner").textContent = str("Check your numbers", "आँकड़े जाँचें");
    const hindiErrors = {
      "Choose different mandis.": "तुलना के लिए अलग-अलग मंडियाँ चुनें।",
      "Enter loss from 0 to 100 percent.":
        "नुकसान 0 से 100 प्रतिशत के बीच भरें।",
      "Enter commission from 0 to 100 percent.":
        "कमीशन 0 से 100 प्रतिशत के बीच भरें।",
      "Enter a valid harvest in kg greater than zero.":
        "फसल का वज़न शून्य से अधिक भरें।",
      "Enter a valid transport cost of zero or more.":
        "भाड़ा शून्य या उससे अधिक भरें।",
      "Enter a valid buyer offer per kg of zero or more.":
        "खरीदार का भाव शून्य या उससे अधिक भरें।",
    };
    $("basis").textContent =
      lang === "hi" ? hindiErrors[e.message] || e.message : e.message;
    $("threshold").textContent = $("basis").textContent;
  }
  $("save").disabled = !result;
  $("lot").disabled = !result;
  const box = $("sources");
  box.replaceChildren();
  const p = elem(
    "p",
    str(
      "The reference rate is the reported modal wholesale price per 100 kg. Your crop grade, buyer, and actual sale price can differ. ",
      "संदर्भ भाव 100 किलो का दर्ज प्रचलित थोक भाव है। वास्तविक बिक्री का भाव और ग्रेड अलग हो सकते हैं। ",
    ),
  );
  const a = elem("a", str("Open government dataset", "सरकारी डेटा देखें"));
  a.href = data.sourceUrl;
  a.target = "_blank";
  a.rel = "noopener";
  p.append(a);
  box.append(p);
  draft = {
    group: group.key,
    kg: $("kg").value,
    pickup: $("pickup").value,
    buyer: $("buyer").value,
    routes: options,
    plotId: selectedPlot,
  };
  if (!tomatoExample) localStorage.setItem(store, JSON.stringify(draft));
  ai?.refresh();
}
async function plots() {
  if (tomatoExample) return;
  const state = await openNotebook(),
    sel = $("plot");
  sel.replaceChildren(new Option(str("Choose a plot", "खेत चुनें"), ""));
  state.plots
    .filter(
      (p) =>
        p.crop.toLowerCase() === group.crop.toLowerCase() ||
        p.crop === cropMap[group.crop],
    )
    .forEach((p) => sel.add(new Option(p.name, p.id)));
  sel.value = selectedPlot;
  if (!sel.value) selectedPlot = "";
  ai?.refresh();
}
function selectCrop(key) {
  group = groups.find((g) => g.key === key) ?? groups[0];
  cropChoices();
  setupRoutes(false);
  calculate();
  plots().catch((e) => status(e.message));
}
function checkCrop(crop) {
  const next = groups.find(
    (g) =>
      g.crop.toLowerCase() === String(crop).toLowerCase() ||
      cropMap[g.crop] === crop,
  );
  if (!next)
    throw Error(
      str(
        "This crop has no comparable prices in the pilot dataset.",
        "इस फसल के तुलनीय भाव पायलट डेटा में उपलब्ध नहीं हैं।",
      ),
    );
  if (group.key !== next.key) selectCrop(next.key);
}
const localPricesKey = "freso-market-day-v1";
let bundledGroups;
function groupsFor(snapshot) {
  return selectComparableGroups(snapshot.rows.map(q=>({...q,pricePerQuintal:q.modal})));
}
function recentGroups(snapshot){
  if(!snapshot || snapshot.resourceId!==data.resourceId || snapshot.sourceUrl!==data.sourceUrl ||
     !Array.isArray(snapshot.rows) || snapshot.rows.length>1000 || snapshot.asOf<data.asOf ||
     snapshot.rows.some(q=>q.date!==snapshot.asOf)) return [];
  return groupsFor(snapshot);
}
function mergeSnapshot(newer){
  const found=new Map([...bundledGroups,...newer].map(g=>[g.key,g]));
  groups=[...found.values()].sort((a,b)=>b.date.localeCompare(a.date)||a.crop.localeCompare(b.crop));
}
async function refreshRates() {
  const btn=$("refreshRates"), message=$("rateStatus");
  btn.disabled=true; message.textContent=str("Checking official reports…","सरकारी रिपोर्ट देख रहे हैं…");
  try{
    const resp=await fetch("./__freso/market-refresh",{method:"POST",headers:{"X-Freso-Client":"field"},cache:"no-store",signal:AbortSignal.timeout(25000)});
    if(!resp.ok)throw Error();
    const snapshot=await resp.json();
    const fetched=recentGroups(snapshot);
    if(!fetched.length)throw Error();
    localStorage.setItem(localPricesKey,JSON.stringify(snapshot));mergeSnapshot(fetched);
    const matching=fetched.find(g=>g.crop===group.crop&&g.variety===group.variety&&g.grade===group.grade&&g.date>=group.date&&options.every(o=>g.quotes.some(q=>q.market===o.market)));
    if(matching){group=matching;cropChoices();renderRoutes();calculate();}
    else {if(!groups.some(g=>g.key===group.key))groups.push(group);cropChoices();}
    message.textContent=str("Latest comparable reporting day: ","नवीनतम तुलनीय रिपोर्ट की तारीख: ")+dateLabel(snapshot.asOf)+
      (matching?str(". Your two markets are selected.", "। आपकी चुनी हुई दोनों मंडियाँ दिख रही हैं।"):
      str(". Your original comparison is still selected; use the crop and date selector to see other available markets.", "। आपकी मूल तुलना चुनी हुई है। दूसरे भाव देखने के लिए फसल और तारीख चुनें।"));
  }catch{message.textContent=str("Couldn’t retrieve a newer official report. Your saved prices are still available. Try again online using the local Freso app.","नई सरकारी रिपोर्ट नहीं मिली। सहेजे हुए भाव उपलब्ध हैं। ऑनलाइन होकर स्थानीय Freso ऐप में फिर कोशिश करें।");}
  finally{btn.disabled=false;}
}
async function boot() {
  fixedLabels();
  const response = await fetch(tomatoExample ? "./data/tomato384.json" : "./data/markets.json");
  if (!response.ok) throw Error("Market snapshot unavailable.");
  data = await response.json();
  bundledGroups=groupsFor(data); groups=[...bundledGroups];
  if (tomatoExample) {
    draft = { kg: "384", pickup: "2026-11-30" };
    $("exampleNotice").hidden = false;
    $("saveControls").hidden = true;
    document.querySelector('nav a[href="#farm"]').href = "./#farm";
  } else {
    try{const cached=JSON.parse(localStorage.getItem(localPricesKey));const newer=recentGroups(cached);if(newer.length)mergeSnapshot(newer);}catch{}
  }
  const localRates = !tomatoExample && ["localhost", "127.0.0.1"].includes(location.hostname);
  $("refreshRates").hidden = !localRates;
  $("hostedRates").hidden = localRates || tomatoExample;
  if (localRates) $("refreshRates").onclick = refreshRates;
  group =
    groups.find((g) => g.key === draft.group) ??
    groups.find((g) => g.crop === "Tomato") ??
    groups[0];
  if (!group) throw Error("No comparable mandi prices found.");
  cropChoices();
  $("kg").value = draft.kg ?? "500";
  $("pickup").value = draft.pickup ?? today();
  $("buyer").value = draft.buyer ?? "";
  selectedPlot = draft.plotId ?? "";
  setupRoutes(draft.group === group.key);
  await plots();
  $("group").onchange = () => selectCrop($("group").value);
  for (const id of ["kg", "buyer", "pickup"]) $(id).oninput = calculate;
  $("plot").onchange = () => {
    selectedPlot = $("plot").value;
    calculate();
  };
  if (!tomatoExample) journal = mountJournal({
    root: $("journal"),
    getLang: () => lang,
    onChange: plots,
    onPlanHarvest: async (entry) => {
      checkCrop(entry.crop);
      selectedPlot = entry.plotId;
      await plots();
      $("kg").value = entry.kg;
      $("pickup").value = entry.date;
      calculate();
      location.hash = "plan";
    },
  });
  ai = mountAssistant({
    root: $("ai"),
    getLang: () => lang,
    getContext: context,
    onApply: async ({ kg, crop }) => {
      checkCrop(crop);
      $("kg").value = kg;
      calculate();
      location.hash = "plan";
    },
  });
  $("save").onclick = async () => {
    try {
      if (!selectedPlot)
        throw Error(
          str(
            "Add or choose a plot for this crop first.",
            "पहले इस फसल का खेत जोड़ें या चुनें।",
          ),
        );
      if (!result) return;
      await savePlan(selectedPlot, {
        crop: group.crop,
        harvestKg: Number($("kg").value),
        pickupDate: $("pickup").value,
        sourceDate: group.date,
        best: { label: result.best.label, net: result.best.net },
        options: result.options.map((o) => ({
          label: o.label,
          net: o.net,
          transport: o.transport,
          commission: o.commission,
          sellableKg: o.sellableKg,
          referencePrice: o.quote?.pricePerQuintal ?? null,
        })),
        farmgatePrice: $("buyer").value || null,
        language: lang,
      });
      status(str("Saved to your farm log.", "खेत डायरी में सहेजा गया।"));
      await journal.refresh();
    } catch (e) {
      status(e.message);
    }
  };
  function updateLotCard() {
    const crop = cropName(group.crop),
      kg = $("kg").value,
      date = dateLabel($("pickup").value);
    const lines = [
      str(
        "Available for pickup: " + kg + " kg of " + crop + ".",
        "उठान के लिए उपलब्ध: " + kg + " किलो " + crop + "।",
      ),
      str("Pickup date: ", "उठान की तारीख: ") + date,
    ];
    for (const [id, en, hi] of [
      ["village", "Pickup village: ", "उठान का गाँव: "],
      ["gradeNote", "Packing / quality: ", "पैकिंग / गुणवत्ता: "],
    ]) {
      const input = $(id).value.trim();
      if (input) lines.push(str(en, hi) + input);
    }
    const asking = $("ask");
    $("copy").disabled = !asking.validity.valid;
    if (asking.value && asking.validity.valid)
      lines.push(
        str("Asking price: ", "माँगा हुआ भाव: ") +
          money(Number(asking.value)) +
          str("/kg", "/किलो"),
      );
    lines.push(
      str(
        "Please confirm your price per kg, collection time and payment terms.",
        "कृपया प्रति किलो भाव, उठान का समय और भुगतान की शर्तें बताएं।",
      ),
    );
    $("lotText").textContent = lines.join("\n");
    $("copyStatus").textContent = "";
  }
  for (const id of ["village", "gradeNote", "ask"])
    $(id).oninput = updateLotCard;
  $("lot").onclick = () => {
    for (const id of ["village", "gradeNote", "ask"]) $(id).value = "";
    updateLotCard();
    $("cardDialog").showModal();
  };
  $("copy").onclick = async () => {
    try {
      await navigator.clipboard.writeText($("lotText").textContent);
      $("copyStatus").textContent = str(
        "Copied. Ready to paste into a message.",
        "कॉपी हो गया। संदेश में पेस्ट करें।",
      );
    } catch {
      $("copyStatus").textContent = str(
        "Select and copy the text above.",
        "ऊपर दिया पाठ चुनें और कॉपी करें।",
      );
    }
  };
  $("lang").onclick = async () => {
    lang = lang === "en" ? "hi" : "en";
    if (!tomatoExample) localStorage.setItem("freso-language", lang);
    fixedLabels();
    cropChoices();
    renderRoutes();
    calculate();
    await plots();
    journal?.refresh();
    ai.refresh();
  };
  calculate();
  route();
}
addEventListener("hashchange", route);
addEventListener("online", connectivity);
addEventListener("offline", connectivity);
addEventListener("storage", (e) => {
  if (e.key && e.key !== store && e.key !== "freso-language" && group) {
    plots();
    journal?.refresh();
  }
});
boot().catch((e) => {
  $("problem").textContent = e.message;
});
if ("serviceWorker" in navigator)
  navigator.serviceWorker.register("./sw.js").catch(() => {
    $("problem").textContent = "Offline reload is unavailable in this browser.";
  });
