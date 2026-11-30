import { buyerMessage, buyerQuestionPrompt, formatLotWeight, hostedCloudOptions } from './assistant.js';

const crops = new Map([['Tomato', 'टमाटर'], ['Potato', 'आलू'], ['Onion', 'प्याज़']]);
const lotKeys = ['crop', 'kg', 'pickup', 'lang'];

export function readMobileLot(hash) {
  if (!hash.startsWith('#') || hash.length > 200) return null;
  const fields = new URLSearchParams(hash.slice(1));
  if ([...fields.keys()].length !== lotKeys.length || lotKeys.some(key => !fields.has(key))) return null;
  const crop = fields.get('crop'), rawKg = fields.get('kg');
  const pickup = fields.get('pickup'), lang = fields.get('lang');
  if (!crops.has(crop) || !['0', '1'].includes(pickup) || !['en', 'hi'].includes(lang)) return null;
  if (rawKg.length > 28 || !/^(?:0|[1-9]\d*)(?:\.\d+)?(?:e[+-]?\d{1,3})?$/i.test(rawKg)) return null;
  const harvestKg = Number(rawKg);
  if (!Number.isFinite(harvestKg) || harvestKg <= 0 || harvestKg > Number.MAX_SAFE_INTEGER) return null;
  return { scenario: { crop, harvestKg, pickupOption: pickup === '1' }, hindi: lang === 'hi' };
}

async function mount() {
  const $ = id => document.getElementById(id);
  const hash = location.hash;
  const lot = location.search ? null : readMobileLot(hash);
  // The handoff is single-use. Retrying uses the validated lot held in memory.
  if (hash || location.search) history.replaceState(null, '', location.pathname);
  const hindi = lot?.hindi ?? (hash.length <= 200 && new URLSearchParams(hash.slice(1)).get('lang') === 'hi');
  const t = (en, hi) => hindi ? hi : en;
  document.documentElement.lang = hindi ? 'hi' : 'en';
  document.title = t('Freso · Buyer enquiry', 'फ़्रेसो · खरीदार से पूछताछ');
  const state = $('state'), retry = $('retry'), progress = $('progress');
  if (!lot) {
    state.textContent = t('Return to the sale plan in Freso Field and open a new buyer enquiry.', 'Freso Field की बिक्री योजना पर लौटें और खरीदार से नई पूछताछ खोलें।');
    return;
  }

  const { scenario } = lot;
  $('lot-name').textContent = formatLotWeight(scenario.harvestKg, hindi) + t(' kg of ', ' किलो ') + (hindi ? crops.get(scenario.crop) : scenario.crop);
  $('pickup').textContent = scenario.pickupOption
    ? t('Your plan includes a farm-gate offer.', 'आपकी योजना में खेत से खरीद का प्रस्ताव शामिल है।')
    : t('Your plan has no farm-gate offer.', 'आपकी योजना में खेत से खरीद का प्रस्ताव नहीं है।');
  $('lot').hidden = false;
  retry.textContent = t('Try again', 'फिर कोशिश करें');
  $('message-label').textContent = t('Review before sharing', 'साझा करने से पहले पढ़ें');
  $('copy').textContent = t('Copy enquiry', 'संदेश कॉपी करें');
  const message = $('message');
  $('copy').onclick = async () => {
    const copied = t('Copied.', 'कॉपी हुआ।');
    try {
      await navigator.clipboard.writeText(message.value);
      $('copy-state').textContent = copied;
    } catch {
      message.focus();
      message.select();
      $('copy-state').textContent = document.execCommand('copy') ? copied
        : t('Press and hold the message to copy it.', 'कॉपी करने के लिए संदेश को दबाकर रखें।');
    }
  };

  let cloud, working = false;
  async function generate() {
    if (working) return;
    working = true;
    retry.hidden = true;
    progress.hidden = false;
    progress.setAttribute('aria-label', t('Drafting enquiry', 'संदेश तैयार हो रहा है'));
    state.textContent = t('Firebase is preparing your buyer enquiry…', 'Firebase खरीदार के लिए संदेश तैयार कर रहा है…');
    let failure = t('Firebase could not complete the request. Check your connection and try again.', 'Firebase अनुरोध पूरा नहीं कर सका। इंटरनेट जाँचें और फिर कोशिश करें।');
    try {
      if (!navigator.onLine) throw new Error('offline');
      if (!cloud) {
        const options = await hostedCloudOptions();
        if (!options) {
          failure = t('Could not load the Firebase settings for this enquiry. Try again.', 'इस पूछताछ के लिए Firebase सेटिंग लोड नहीं हुईं। फिर कोशिश करें।');
          throw new Error('configuration');
        }
        const { createFirebaseAi } = await import('./firebase-ai.js');
        cloud = createFirebaseAi(options);
      }
      const { text, inferenceSource } = await cloud.generateInCloud(buyerQuestionPrompt(scenario, hindi));
      if (inferenceSource !== 'in_cloud') throw new Error('unexpected-source');
      failure = t('Firebase returned questions the app could not verify. Try again.', 'Firebase से मिले सवालों की पुष्टि नहीं हुई। फिर कोशिश करें।');
      message.value = buyerMessage(text, scenario, hindi);
      $('draft').hidden = false;
      state.textContent = t('Draft ready · Firebase in_cloud', 'ड्राफ्ट तैयार है · Firebase in_cloud');
    } catch {
      state.textContent = navigator.onLine ? failure
        : t('You’re offline. Reconnect to draft your enquiry.', 'आप ऑफ़लाइन हैं। संदेश बनाने के लिए इंटरनेट से जुड़ें।');
      retry.hidden = false;
    } finally {
      working = false;
      progress.hidden = true;
    }
  }
  retry.onclick = generate;
  await generate();
}

if (typeof document !== 'undefined') mount();
