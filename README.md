# Freso Field

An English and Hindi harvest-sale planner for farmers in central Uttar Pradesh. Compare two mandis and a buyer’s optional pickup offer, record work on a plot, and prepare a lot card to share with a buyer or farmer producer organization.

[Watch the 1:44 hackathon demo on YouTube](https://www.youtube.com/watch?v=aHWfMcoZVrU) · [Download the demo](https://devotedayush.github.io/freso-field/output/demo/freso-android-harvest-demo-v2-landscape.mp4) · [Try the same 384 kg harvest](https://devotedayush.github.io/freso-field/?example=tomato384) · [Download the Android APK](https://github.com/devotedayush/freso-field/releases/download/android-v1.0.2/freso-field-1.0.2.apk) · [Open the public web app](https://devotedayush.github.io/freso-field/) · [Watch the web demo](https://devotedayush.github.io/freso-field/output/demo/freso-field-demo.mp4)

## The decision before the trip

For the 384 kg tomato harvest in our Android recording, Freso estimated ₹6,799.60 after the trip to Lucknow and ₹3,374.80 after the trip to Barabanki. The two markets reported different prices for the same crop and grade on 28 November 2026. The example assumes 3% unsold, no commission, and transport of ₹650 and ₹350 respectively. At those figures, a buyer collecting the entire load at the farm would need to offer **₹17.71/kg** to match the better trip. Try ₹17/kg and then ₹18/kg in the web example to see the choice change. [Project story and sources](output/submission/freso-v2-story.md)

## Install on Android

The [Android walkthrough](https://devotedayush.github.io/freso-field/output/demo/freso-android-harvest-demo.mp4) follows one harvest on a physical Pixel 11 Pro. Watch the farmer enter 384 kg of tomatoes in airplane mode, apply Nano’s reading to the planner, reconnect and draft the buyer enquiry from that lot. A [widescreen version](https://devotedayush.github.io/freso-field/output/demo/freso-android-harvest-demo-landscape.mp4) enlarges each tap for presentations.

Download the signed APK above on an Android 8.0 or newer phone. Open the downloaded file and follow Android’s installer prompts. Freso Field includes Hindi and English, dated mandi prices, an offline sale calculator and a farm log stored on that phone. To update from 1.0.0 or 1.0.1, install the new APK over the existing app to keep your farm log. Uninstalling clears the log. To contact a buyer, open **Assistant** and tap **Draft with Firebase cloud** while connected. Freso opens its enquiry screen inside the app and uses the selected crop, weight and whether you entered a pickup offer to draft questions. Copy the enquiry in English or Hindi, then use Back to return to your lot. Your plot name, notes and buyer price stay on the phone.

On supported phones, open **Assistant → Prepare device model** to use Gemini Nano 4 through Firebase AI Logic. Freso checks for an installed stable Nano 4 first. If your phone supports Nano 4 through AICore Developer Preview, enable the preview, accept its terms and prepare the model over Wi-Fi. Once ready, you can read a harvest note offline. Review the extracted crop and weight before applying them. The planner accepts manual entry on all supported Android versions. [Android AI setup](https://firebase.google.com/docs/ai-logic/hybrid/android/get-started) · [AICore preview setup](https://developers.google.com/ml-kit/genai/aicore-dev-preview)

On a physical Pixel 11 Pro running Android 17, Freso 1.0.2 read “I harvested 361 kg of tomatoes” in airplane mode using `nano-v4-full`. After the farmer applied the reading and reconnected, the in-app Firebase cloud enquiry used the same 361 kg lot. [Test record](output/qa/android-1.0.2-aws-pixel11-pro.json) · [Offline reading](output/qa/android-1.0.2-aws-pixel11-pro-offline.png) · [Buyer draft](output/qa/android-1.0.2-aws-pixel11-pro-cloud.png)

A second physical Pixel 11 downloaded Nano 4 through **Prepare device model** on a fresh installation. The same APK read 472 kg of potatoes offline and drafted the enquiry for that lot after reconnection. [First-time setup and test record](output/qa/android-1.0.2-aws-pixel11-fresh.json)

To develop the Android app, open `mobile/` with Flutter 3.44 and run `flutter pub get`, `flutter test` and `flutter run`. To build an update with your own signing key, set `FRESO_ANDROID_SIGNING_PROPERTIES` to an external Java properties file containing `storeFile` (absolute keystore path), `storePassword`, `keyAlias` and `keyPassword`, then run `flutter build apk --release`. Keep the key for future updates. The Android market snapshot in `mobile/assets/markets.json` is copied from `data/markets.json`.

## Try the hybrid flow

1. Open **AI assistant → Prepare device model** on a supported desktop Chrome installation while online. The verified Chrome 158 profile had the Prompt API and Gemma 4 for built-in AI flags enabled. Wait for the model and the application to finish loading before going offline. [Chrome device requirements](https://developer.chrome.com/docs/ai/get-started) · [Firebase web setup](https://firebase.google.com/docs/ai-logic/hybrid/web/get-started)
2. Disconnect, enter **मेरे खेत में २७५ किलो आलू तैयार हैं।** and select **Read harvest note**. Review **Potato · 275 kg** and the quoted evidence, then select **Use in planner**. The result displays Firebase's actual `on_device` inference source.
3. Compare two mandis for this lot. Edit freight, expected loss and the optional pickup offer. The net figures and break-even price are calculated on the device.
4. Reconnect, return to **AI assistant**, and select **Draft with Firebase cloud**. A successful App Check-protected generation displays `in_cloud`. Review the buyer enquiry before copying it.

## Open the app locally

Run `npm start` (or `python3 -B scripts/serve_local.py`) from this folder and open [Freso Field](http://127.0.0.1:4179/). Python 3 serves the app. The browser SDK, market data, and illustration photo are included. No dependency install is required. Keep the same browser profile and URL to recover your farm log. On macOS, the accompanying `Open Freso.command` launcher opens a dedicated Chrome profile. On a new machine, enable the organizer’s Nano 4 flags and download the model before disconnecting.

## Try one sale

1. Choose tomato, 500 kg, Barabanki APMC and Lucknow APMC. The starting trip costs and 3% loss are editable examples.
2. With the 28 November 2026 snapshot, the reported modal prices were ₹1,000 and ₹2,000 per quintal, respectively. After 3% loss, 485 kg remain for sale. At Lucknow, 485 × ₹20 minus ₹650 freight gives estimated net receipts of ₹9,050 before any commission. Enter actual freight, loss and commission for each option. Production costs are outside this calculation.
3. Enter a buyer's offer of ₹19/kg for pickup of the entire lot. The estimate becomes ₹9,500 at the farm. The app also gives the per-kg pickup price needed to match the best mandi.
4. Preview a lot card, optionally add a village, packing note and your own asking price, then copy it into a message. The card omits cost assumptions. Nothing is sent automatically.
5. In **Farm log**, add a plot with a supported crop. Record a harvest and open it in the planner. Save the comparison to that plot to review later. Plot, task and harvest records stay in browser storage. Clearing site data removes them.

## Market data

The included snapshot has 31 reported modal prices across tomato, onion and potato. Comparisons use the same reporting date, crop, state, variety, grade and units (100 kg per quintal). Reports with conflicting market values are omitted. A reported wholesale rate is a historical reference; a buyer confirms the price and demand. The app labels the observation date and flags rates older than seven days.

Open **Market prices and sources → Check for newer mandi prices** in the local app to retrieve the most recent comparable reporting day. If a selected market has no newer quote, its original dated comparison stays available. The refreshed dataset is stored on this device for offline use. Use `python3 scripts/refresh_markets.py YYYY-MM-DD` to fetch a different published reporting day. The script validates rows and replaces the snapshot atomically. Reload online to refresh the browser’s cached copy. Market observations are from the Directorate of Marketing and Inspection, Department of Agriculture and Farmers Welfare (2024), *Variety-wise Daily Market Prices Data of Commodity*, Open Government Data Platform India. The bundled observations are dated 28/11/2026 and reproduced under the Government Open Data License – India. [Official dataset](https://www.data.gov.in/resource/variety-wise-daily-market-prices-data-commodity) · [Government Open Data License India](https://data.gov.in/Godl)

## Firebase hybrid flow

**On device.** In a supported desktop Chrome installation with the [hackathon’s Nano 4 configuration](https://firebasehybridaihackathon.devpost.com/resources), use **AI assistant → Prepare device model** while connected. After the app and model are cached, disconnect and enter a note such as “मेरे खेत में २७५ किलो आलू तैयार हैं।” Freso requests Firebase device-only inference and validates that both the crop and quantity appear in the original note. Select **Use in planner** to apply the draft. The app supports kg notes for tomato, onion and potato in English, Hindi and Hinglish. Mobile browsers can use the planner and journal independently of model support. [Firebase hybrid web setup](https://firebase.google.com/docs/ai-logic/hybrid/web/get-started)

**In the cloud.** The public app is preconfigured. In **AI assistant**, select **Draft with Firebase cloud** to try the current example lot. The [hosted verification record](output/qa/hosted-cloud.json) includes the confirmed inference source and the App Check enforcement result. To run your own project, configure a Firebase web app with AI Logic using the Gemini Developer API and App Check. The Mac launcher loads the dedicated project configuration from outside the workspace. Its localhost service exchanges the registered debug token for a short-lived attestation and keeps the long-lived token off the page. For your own localhost project, create `~/.config/freso-field/local-cloud.json` with mode `0600`. Use a JSON object with `firebaseConfig` (the web app’s `apiKey`, `projectId`, and `appId`), `debugAppCheck` (your registered debug token), and optional `cloudModel`. Keep this file outside the repository. The UI also supports manual configuration; hosted builds use an appropriate reCAPTCHA Enterprise site key. On an explicit request the cloud model chooses buyer questions from a bounded catalog using the current pricing scenario. Freso supplies the confirmed crop and quantity and renders the enquiry in the selected language. The model cannot invent a purchase commitment. The UI shows the source reported by Firebase. [Firebase App Check](https://firebase.google.com/docs/ai-logic/app-check)

## Verification and licensing

Run `npm test` with Node 22+. Tests cover price normalization, matching comparable observations, cost calculations and ties, harvest evidence, private-field filtering, farm logs and saved plans. The QA directory contains real Chrome offline inference evidence and desktop/mobile screenshots. The configured Spark project was also tested through the buyer enquiry UI with App Check and gemini-3.5-flash-lite; see output/qa/cloud.json. A live price refresh returned 10 official observations for 29 November 2026 and retained the farmer’s original comparison when a selected market was absent. The application uses the MIT license. The official Firebase 13.4.0 browser modules have their own license in `vendor/LICENSE`. The adapter was adapted from the earlier, local Relief Desk prototype. The market dataset, farm workflows and UI are specific to Freso.

[Harvest photograph by Oli Bekh](https://unsplash.com/photos/tomatoes-growing-on-garden-vines-2hJc1QeEFSs) · [Unsplash license](https://unsplash.com/license)
