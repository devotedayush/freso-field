# Freso Field

**Know what you could take home before you load the truck.**

## Why we built it

Imagine you have 384 kg of tomatoes ready for sale. A buyer offers ₹17 a kilo to collect them today. Lucknow’s wholesale market reported ₹20. Is it worth taking the tomatoes there? You have to decide before paying for the truck. And a reported market price tells you little about how much of the load you will sell or what the trip will cost.

An estimated **292 million people worked in Indian agriculture in 2023–24**. One local finding explains why we chose this particular decision. In a 2022–23 study, 60% of the surveyed farmers in Kaushambi district, Uttar Pradesh, got crop prices from traders or middlemen. A farmer negotiating with a buyer deserves a second reference they can check for themselves. We started with tomato, potato and onion markets in central Uttar Pradesh. [NITI Aayog, p. 14](https://www.niti.gov.in/sites/default/files/2025-10/Indias_Services_Sector_Insights_from_Employment_Trends_State_level_Dynamics.pdf#page=31) · [NABARD Research Study 41, §5.4.1](https://www.nabard.org/auth/writereaddata/tender/1201243818assessing-the-state-of-affairs-in-indian-agriculture-with-a-focus-on-credit-insurance-and-storage-marketing.pdf#page=145)

## What happens in the field

On a physical Pixel 11 Pro, we switched on airplane mode and confirmed the phone had no internet route. We typed one harvest note. Through Firebase AI Logic, Gemini Nano 4 read **384 kg of tomatoes** offline. Freso showed the exact words behind the reading. A tap put the checked crop and weight into the sale planner. [Watch the Android demo](https://devotedayush.github.io/freso-field/output/demo/freso-android-harvest-demo-v2-landscape.mp4)

The planner compared wholesale reports for the same date and grade. For this load, after 3% expected loss and the example transport costs, **Lucknow came to ₹6,799.60 and Barabanki to ₹3,374.80**. That gives the farmer a number to take back to the buyer. At ₹17/kg for the entire load, farm pickup comes in ₹271.60 below the better trip. At ₹18/kg it comes in ₹112.40 above it. Change the offer or the trip costs and see the estimate change yourself. [Try the recorded harvest](https://devotedayush.github.io/freso-field/?example=tomato384) · [Government price data](https://www.data.gov.in/resource/variety-wise-daily-market-prices-data-commodity)

Back online, we tapped **Draft with Firebase cloud**. The in-app enquiry used the same 384 kg and asked how much the buyer could take and where and when they wanted delivery. The raw note stayed on the phone. The farmer could review and copy the draft before contacting anyone.

## How we built it

We use Firebase AI Logic for two distinct jobs. Harvest extraction runs in device-only mode. Freso checks the model’s reported source, the crop word and the weight against the original note before accepting it. The planner calculates estimates locally from dated price records and the farmer’s costs. The buyer draft uses cloud-only inference after the farmer asks for it, with Firebase App Check protecting the deployed service. We verified the released APK on two physical Pixels and separately ran offline extraction on desktop Chrome, including a Hindi note. [Android hardware test](https://github.com/devotedayush/freso-field/blob/main/output/qa/android-1.0.2-aws-pixel11-fresh.json) · [Chrome test](https://github.com/devotedayush/freso-field/blob/main/output/qa/nano.json)

During the build we created the farmer workflows, Hindi and English interfaces, mandi comparisons, local farm log, signed Android app, and in-app buyer enquiry. The web Firebase adapter builds on our earlier Relief Desk prototype. The repository includes the source, package licenses, data attribution and test instructions. [Source and installation](https://github.com/devotedayush/freso-field)

## What comes next

Our next test is with growers making real sales. We want to record which option they preferred before and after seeing the comparison, then check the estimate against their actual receipt. That is how we will find out whether Freso changes a trip, improves a negotiation or misses a cost that matters.
