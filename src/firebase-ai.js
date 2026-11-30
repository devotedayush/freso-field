import { initializeApp } from 'firebase/app';
import { getAI, getGenerativeModel, GoogleAIBackend, InferenceMode, InferenceSource } from 'firebase/ai';
import { CustomProvider, getToken, initializeAppCheck, ReCaptchaEnterpriseProvider } from 'firebase/app-check';

const textOptions = {
  expectedInputs: [{ type: 'text', languages: ['en'] }],
  expectedOutputs: [{ type: 'text', languages: ['en'] }],
};

// The Firebase SDK requires these three fields even for Chrome's offline model.
// This named app has no cloud credentials, and its model has no network endpoint.
const deviceConfig = {
  apiKey: 'device-only',
  projectId: 'freso-field-device-only',
  appId: 'freso-field-device-only',
};
let cloudInstance = 0;

async function getDeviceAvailability() {
  const languageModel = globalThis.window?.LanguageModel;
  if (!languageModel?.availability || !languageModel.create) return 'unavailable';
  return languageModel.availability(textOptions);
}

function requirePrompt(prompt) {
  if (typeof prompt !== 'string' || !prompt.trim()) throw new Error('Enter a non-empty prompt.');
}

async function generate(model, prompt, expectedSource) {
  const { response } = await model.generateContent(prompt);
  if (response.inferenceSource !== expectedSource) {
    throw new Error('Firebase returned an unexpected inference source. The result was discarded.');
  }
  const text = response.text();
  if (!text.trim()) throw new Error('The model returned an empty response.');
  return { text, inferenceSource: response.inferenceSource, modelVersion: response.modelVersion ?? null };
}

// The SDK's global debug mode prints the registered secret to the console.
// Use the official token exchange through its public CustomProvider instead.
function localDebugProvider(config, debugToken) {
  if (!['localhost', '127.0.0.1', '[::1]'].includes(globalThis.location?.hostname)) {
    throw new Error('The debug provider is available only on localhost. Use reCAPTCHA Enterprise on a deployed site.');
  }
  if (typeof debugToken !== 'string' || !debugToken.trim()) {
    throw new Error('Enter a registered Firebase App Check debug token.');
  }
  const project = encodeURIComponent(config.projectId);
  const app = encodeURIComponent(config.appId);
  const url = `https://firebaseappcheck.googleapis.com/v1/projects/${project}/apps/${app}:exchangeDebugToken`;
  return new CustomProvider({
    async getToken() {
      const response = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': config.apiKey },
        body: JSON.stringify({ debugToken: debugToken.trim() }),
        redirect: 'error',
      });
      if (!response.ok) throw new Error(`Firebase App Check rejected the debug token (HTTP ${response.status}).`);
      const { token, ttl } = await response.json();
      const duration = /^(\d+(?:\.\d+)?)s$/.exec(ttl);
      if (!token || !duration || Number(duration[1]) <= 0) throw new Error('Firebase returned an invalid App Check token.');
      return { token, expireTimeMillis: Date.now() + Number(duration[1]) * 1000 };
    },
  });
}

function loopbackProvider() {
  if (!['localhost', '127.0.0.1'].includes(globalThis.location?.hostname)) throw new Error('The local provider requires the Freso loopback server.');
  return new CustomProvider({
    async getToken() {
      const response = await fetch('/__freso/attest', {
        method: 'POST', mode: 'same-origin', credentials: 'omit', redirect: 'error', cache: 'no-store',
        headers: { 'X-Freso-Client': 'field' },
      });
      if (!response.ok) throw new Error('Local Firebase App Check exchange failed.');
      const { token, expireTimeMillis } = await response.json();
      if (typeof token !== 'string' || !token || !Number.isFinite(expireTimeMillis) || expireTimeMillis <= Date.now()) {
        throw new Error('Local Firebase App Check returned an invalid token.');
      }
      return { token, expireTimeMillis };
    },
  });
}

export function createFirebaseAi({ firebaseConfig, recaptchaSiteKey, cloudModel, debugAppCheck, localAttestation = false } = {}) {
  let deviceModel;
  let cloud;
  let appCheck;

  function getDeviceModel() {
    if (!deviceModel) {
      const app = initializeApp(deviceConfig, 'freso-field-device');
      const ai = getAI(app, { backend: new GoogleAIBackend() });
      // In SDK 13.4 a missing Chrome adapter dispatches to the cloud. A
      // relative baseUrl fails URL construction before fetch on that path.
      deviceModel = getGenerativeModel(ai, {
        mode: InferenceMode.ONLY_ON_DEVICE,
        onDeviceParams: { createOptions: textOptions },
      }, { baseUrl: 'disabled-for-device-only' });
    }
    return deviceModel;
  }

  function getCloudModel() {
    if (cloud) return cloud;
    if (!firebaseConfig?.apiKey || !firebaseConfig.projectId || !firebaseConfig.appId) {
      throw new Error('Add your Firebase web API key, project ID and app ID to use cloud inference.');
    }
    if (!localAttestation && !recaptchaSiteKey && !debugAppCheck) {
      throw new Error('Configure Firebase App Check with a reCAPTCHA Enterprise site key or a registered localhost debug token.');
    }
    const provider = localAttestation ? loopbackProvider() : debugAppCheck
      ? localDebugProvider(firebaseConfig, debugAppCheck)
      : new ReCaptchaEnterpriseProvider(recaptchaSiteKey);
    const app = initializeApp(firebaseConfig, `freso-field-cloud-${++cloudInstance}`);
    // getAI snapshots the App Check provider when the service is created.
    appCheck = initializeAppCheck(app, { provider, isTokenAutoRefreshEnabled: false });
    const ai = getAI(app, { backend: new GoogleAIBackend() });
    cloud = getGenerativeModel(ai, {
      mode: InferenceMode.ONLY_IN_CLOUD,
      ...(cloudModel ? { inCloudParams: { model: cloudModel } } : {}),
    });
    return cloud;
  }

  async function prepareDevice(onProgress) {
    if (await getDeviceAvailability() === 'unavailable') {
      throw new Error('Chrome’s on-device text model is unavailable in this browser.');
    }
    await getDeviceModel().initializeDeviceModel(onProgress);
    const availability = await getDeviceAvailability();
    if (availability !== 'available') throw new Error(`Chrome reports that its model is ${availability}.`);
    return availability;
  }

  return {
    prepareDevice,
    getDeviceAvailability,
    async generateOnDevice(prompt) {
      requirePrompt(prompt);
      if (await getDeviceAvailability() !== 'available') {
        throw new Error('Prepare the on-device model in a supported desktop Chrome browser first.');
      }
      return generate(getDeviceModel(), prompt, InferenceSource.ON_DEVICE);
    },
    async generateInCloud(prompt) {
      requirePrompt(prompt);
      if (globalThis.navigator?.onLine === false) throw new Error('Connect to the internet to generate a buyer message.');
      const model = getCloudModel();
      // Confirm attestation before sending the prompt, including on projects
      // where enforcement has not yet been enabled in the Firebase console.
      await getToken(appCheck);
      return generate(model, prompt, InferenceSource.IN_CLOUD);
    },
  };
}
