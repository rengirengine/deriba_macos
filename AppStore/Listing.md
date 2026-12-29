# Texts and settings for App Store Connect

`OWNER` marks information that only the owner of Deriba can provide. `BUNDLE_ID` is the setting `PRODUCT_BUNDLE_IDENTIFIER`. `ListingTests` checks the lengths in parentheses.

Do not mention company accounts or another place to buy Deriba in these texts (guideline 3.1.1). Before you mention functions from "Check before the submission", test them in the App Sandbox.

## Name (23 of 30 characters)

```text
Deriba: Network Monitor
```

## Subtitle (28 of 30 characters)

```text
Explains connection problems
```

## Promotional text (142 of 170 characters)

```text
Deriba measures your internet connection in the background. After an outage, you can see when it began and ended, and what probably caused it.
```

## Description (2584 of 4000 characters)

```text
Deriba is a Mac app that finds the cause of connection problems. It determines whether your Mac, your network or your internet provider causes the problem, and explains it in one sentence.

MEASUREMENTS
• Deriba measures how quickly your router, servers on the internet and the websites of your choice respond, and how much data is lost on the way.
• You can see the routers along the path to these servers and find the router at which the loss of data begins.
• All outages are recorded with their start and end times.

GRAPHS AND REPORTS
• If your internet provider caused an outage, you can send the provider a report with the exact times.
• You can view the measurements of the last 24 hours, the last 30 days or any period between two dates, and export them.
• Deriba can ping any server and display the results live.
• All graphs can be read with VoiceOver or the keyboard.

With your permission, Deriba continues to measure your connection after you quit the app and starts again when you log in. You can stop the recording at any time. Your measurements stay on your Mac unless you connect Claude or ChatGPT.

SIGN-IN PAGES OF PUBLIC NETWORKS
If a public Wi-Fi network requires a sign-in, Deriba can open its sign-in page. For other problems, Deriba explains what you can do. It does not change the network settings of your Mac.

CLAUDE OR CHATGPT (OPTIONAL)
Deriba can use Claude, a service of Anthropic, or ChatGPT, a service of OpenAI, with your own API key to answer questions about your connection. Anthropic or OpenAI charges you for the answers. When the costs of a month reach a limit that you can set, Deriba does not ask the service again until the next month. The service receives your question, the previous question with its answer, the checks and measurements of your connection, the latest problems and repairs, and your permissions for repairs. If Deriba detects a problem that it cannot repair, it asks the service for an explanation automatically. Before it sends the data, Deriba replaces your network addresses and the names of your Mac, your VPN, your proxies and your servers with placeholders.

FREE FEATURES AND FULL VERSION
The recording, the live graphs, the causes of problems and the measurements of the last 24 hours are free. With the full version, you can also view older measurements, create the report for your internet provider and ask questions about your connection. You can try it free of charge for 14 days. The trial ends automatically, and your measurements remain on your Mac. You pay once for the full version, without a subscription.
```

## Keywords (87 of 100 bytes)

```text
ping,packet loss,latency,outage,internet,wifi,traceroute,router,ISP,provider,DNS,uptime
```

## Other fields

| Field | Value |
|---|---|
| Primary Language | English (U.S.) |
| SKU | `deriba-macos`. Customers do not see this identifier. You cannot change it after you have created the app. |
| Category | Utilities, as in the app, without a second category |
| Support URL | `https://DERIBA_WEBSITE/app-store/support/`. The page must contain contact details. |
| Privacy URL | `https://DERIBA_WEBSITE/app-store/privacy/` |
| Year and owner | `2026 OWNER`, without a symbol |
| Version | The setting `MARKETING_VERSION`. App Store Connect offers "What's New" only after the first version. |
| Price | Free, with purchases in the app |
| Availability | `OWNER` chooses the countries. For France (see "Encryption") and China mainland, Apple asks for additional documents. |
| Category for the price | Software, if `OWNER` confirms it |
| Version Release | Manual, so that `OWNER` can choose the day |
| Sign-in for the review | Not required |

## The purchases

Create both products in App Store Connect under Monetization, on the page In-App Purchases. You cannot change their identifiers later or use them again for other products.

| Field | Trial | Full version |
|---|---|---|
| Type | Non-Consumable | Non-Consumable |
| Reference Name | 14-day Trial | Full Version |
| Product ID | `BUNDLE_ID.trial14` | `BUNDLE_ID.full` |
| Price | 0.00 USD | 19.99 USD |
| Display Name (30 characters) | 14-day Trial | Full Version |
| Description (45 characters) | All features of Deriba for 14 days | All features of Deriba for a single payment |
| Family Sharing | Off | `OWNER` |
| Screenshot for the review | The page before the trial, with its price | The page after the trial |

Apple requires the name "14-day Trial" for the free product (guideline 3.1.1).

With Family Sharing, up to five other members of a family can use a purchase. You cannot turn off Family Sharing later. Leave it off for the trial, because all family members can start their own trials.

`Deriba.storekit` contains the same products for tests in Xcode. If `Local.xcconfig` sets another `PRODUCT_BUNDLE_IDENTIFIER`, change the identifiers in this file.

### Notes for the review of the trial (366 of 4000 characters)

```text
With this free product, users start the 14-day trial. Open the settings of the app, select General, and choose "Try or Buy..." next to Full Version. On this page, users can read the length of the trial, the features that require the full version afterwards, and its price. The trial begins after a click on "Start Free Trial" and ends automatically without a charge.
```

### Notes for the review of the full version (383 of 4000 characters)

```text
This product adds the measurements older than 24 hours, the report for the internet provider and the answers to questions. Open the settings of the app, select General, and choose "Try or Buy..." next to Full Version. The button "Buy for" on this page includes the price. If users have purchased the full version before, they can restore it with "Restore Purchases" on the same page.
```

## Steps

Steps 1 and 2 require the Account Holder.

1. Open Business in App Store Connect, and complete all steps for paid apps, including the bank account. Until Apple has activated paid apps for your account, the App Store does not return the products, and you cannot test the purchases with a signed app.
2. Enroll in the App Store Small Business Program at developer.apple.com/app-store/small-business-program, and name all other developer accounts that you own. Apple then charges a commission of 15% instead of 30% while your proceeds stay below 1 million US dollars a year. The lower rate begins 15 days after the end of the fiscal month in which Apple approves the enrollment, so enroll several weeks before the release.
3. Under Business, answer the question about your contact details. Depending on the answer, Apple displays your address, your phone number and your e-mail address on the page of the app. `OWNER` decides this.
4. Register the App ID `BUNDLE_ID` at developer.apple.com under Certificates, Identifiers & Profiles. The login agent and the app group do not require a registration.
5. Create the app with the values from "Other fields". Select the countries before the upload, because the questions about encryption depend on them. Copy the texts from this page, and answer the questions about age and privacy.
6. Create both purchases.
7. Run `AppStore/archive.sh --upload`, and answer the questions about encryption for the build. TestFlight offers the build only after you have answered them.
8. Complete "Check before the submission" with the build from TestFlight. TestFlight does not charge for purchases.
9. Open each purchase, choose Add for Review, and select the submission of the version. Apple reviews the first purchases of an app together with a version, and would reject the app without them.
10. Submit the version.

## Age rating

Answer all questions with No or None. If App Review asks for an explanation, use these reasons:

| Question | Answer | Reason |
|---|---|---|
| Unrestricted Web Access | No | Deriba opens links in the default browser. |
| Messaging and Chat | No | Users send questions to a language model and cannot contact other people. |
| User-Generated Content | No | Other users cannot see the notes and the questions. |

## Privacy label

Choose "Yes, we collect data from this app". Apple counts data as collected if a third-party partner stores it for longer than the request requires. Anthropic stores questions and answers for 30 days, and OpenAI stores them for up to 30 days. Apple's exception for optional data does not apply, because Deriba also asks automatically.

| Data type | What Anthropic or OpenAI receives | Purpose | Used for tracking |
|---|---|---|---|
| Other User Content | The question of the user, and the previous question with its answer | App Functionality | No |
| Other Diagnostic Data | The checks and measurements of the connection, the latest problems and repairs, and the permissions for repairs | App Functionality | No |

`OWNER` confirms these answers and decides whether the data is linked to the user. Deriba replaces addresses and names before it sends the data, but the request contains the API key of the user. Therefore, "Linked to you" is the careful answer.

Deriba does not collect other data. The app does not contain analytics, advertising or crash reports.

## Encryption

* The app does not contain encryption of its own design.
* It uses HTTPS from the Go standard library instead of the encryption of macOS.
* Answer the question about the type of encryption with "Standard encryption algorithms instead of, or in addition to, using or accessing the encryption within Apple's operating system".
* For France, Apple asks for an additional document about the encryption. You can exclude France from the first release under Availability.

`OWNER` confirms these answers. App Store Connect asks these questions for all builds, because the project does not set `ITSAppUsesNonExemptEncryption`.

## Notes for the review (3348 of 4000 bytes)

Before you send the notes, record the screen of a Mac on which you use the signed app.

```text
Deriba monitors the internet connection of the Mac and explains its problems. The app does not require an account.

HOW TO TEST
1. Open the app and choose Start Recording. Deriba asks for permission, because the recording continues after the app quits and starts again at login. The app then registers a login agent with SMAppService, which Stop Recording removes.
2. macOS asks for access to the local network, because Deriba pings the router.
3. After about two minutes, the first values appear in the graphs. Open Internet in the sidebar, and choose "Live" in the toolbar to see the individual pings.

FEATURES THAT DO NOT APPEAR ON A WORKING NETWORK
While the connection is working, the Overview states only this fact. This recording shows the app during an outage and at a sign-in page: OWNER
Deriba can open the sign-in page of a public network. It does not change network settings, because the required commands are not available in the App Sandbox. This limit is stated in the description.

QUESTIONS, APPLE'S MODEL, CLAUDE AND CHATGPT
In the text field on the Overview, users can enter instructions such as "never touch the VPN" and "what did I allow?", which Deriba understands without a language model. If Apple Intelligence is turned on, Apple's model on the Mac answers all other questions. Users can also add their own API key for Claude or ChatGPT. Before they do so, they can read in a sheet which data the app sends to Anthropic or OpenAI: the question, the previous question with its answer, the checks of the connection, the latest problems and repairs, and the permissions for repairs. Both services can also request the measurements of a period. The app replaces IP addresses and the names of the Mac, the VPNs, the proxies and the servers with placeholders. If a key is connected, Deriba also asks for an explanation automatically when it detects a problem that it cannot repair. The key is optional. The answers of all models require the trial or the full version, so start the trial first. Instructions do not require it.

PURCHASES
The app is free. The recording, the live graphs, the Overview and the last 24 hours do not require a purchase. Measurements older than 24 hours, the report for the provider and the answers to questions require the full version. This submission contains two non-consumable products: "14-day Trial" for free, and "Full Version". To open the page with both products, choose 7d in the toolbar, "Report for Provider..." in the Recording menu, or "Try or Buy..." in the General settings. On this page, users can read the length of the trial, the features that require the full version afterwards, and its price. "Restore Purchases" is on the same page.

PROGRAMS IN THE BUNDLE
Contents/Helpers/DeribaAgent.app is the login agent. It contains the recorder, which is written in Go and C#. deriba-wifi reads the Wi-Fi signal, deriba-model asks Apple's model, and DeribaNotifier.app displays notifications. All programs are signed and run in the App Sandbox. The app does not download code.

ENTITLEMENTS
network.client and network.server: The ICMP socket for pings requires both. Deriba does not accept connections from other computers.
files.user-selected.read-write: Users choose where to save an export.
application-groups: The app and its login agent share the configuration and the measurements.
```

App Review requires a contact with a name, an e-mail address and a phone number that begins with a plus sign: `OWNER`.

## Screenshots

App Store Connect accepts one to ten PNG or JPEG pictures without transparency in the sizes 1280 × 800, 1440 × 900, 2560 × 1600 or 2880 × 1800. Use `swift run Deriba --demo` for pictures 2 to 6. Take the first one in the signed app, because the demo offers a repair that this edition does not contain.

1. Overview with a working connection
2. Outages with the details of an outage
3. Route with packet loss that begins at one router
4. Internet with a graph of the last hour
5. Ping window with two hosts
6. Report for the provider, which requires the full version as the description says

## Check before the submission

Test these functions with a signed build from TestFlight. [app-store.md](../../deriba_cli/wiki/developers/app-store.md) lists the untested parts.

* The Help menu opens the pages for support and privacy, and these pages do not contain links to the shop.
* The login agent starts, stops, and starts again after an update.
* The price on the page about the trial comes from the App Store. You can start the trial and buy the full version, also on a second Mac with the same Apple Account and after "Restore Purchases".
* On a public network, Deriba opens the sign-in page. If it does not, remove this function from the description and the notes.
* Deriba disconnects a VPN. After this test, you can mention the repair in the description.
* Apple's model answers a question while no API key for Claude or ChatGPT is set. If it does not, remove `deriba-model` from the bundle and from the notes.
* The Wi-Fi signal, the traffic of the Mac, the test under load and the notifications are available. After this test, you can mention them in the description.
