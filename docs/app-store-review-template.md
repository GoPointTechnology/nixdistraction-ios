# App Store review template (iOS host apps)

Copy-paste templates for apps that embed **GPTNixDistraction**. Replace every `<PLACEHOLDER>`. Keep every statement accurate for **your** app: if your app collects or uploads more than the SDK does (accounts, analytics, crash reporting, your own location use), declare that too.

Related: [Integration guide](integration-guide.md#host-app-vs-sdk-boundary) · [Quick start](quick-start.md) · concise paste note [`docs/reviewer/app-store-reviewer.txt`](reviewer/app-store-reviewer.txt).

Verified against SDK `main` (public headers under `Sources/GPTNixDistractionCore/include/`, `PrivacyInfo.xcprivacy`, NixHello `Info.plist`). There is **no** demo mode and **no** location-callback API. `GPTLocationManager` is private.

---

## 1. App Store Guideline 2.5.4 (Background Modes)

Apple asks why the app declares background modes. GPTNixDistraction hosts need both:

| `UIBackgroundModes` value | Xcode checkbox | Why |
|---|---|---|
| `location` | Location updates | iBeacon / Core Location **region monitoring** and local learned geofences so iOS can wake the app near the physical NIX; background location updates the SDK enables for workplace presence |
| `bluetooth-central` | Uses Bluetooth LE accessories | Core Bluetooth **central** role keeps BLE monitoring / connection to the NIX alive when the UI is not foregrounded |

### Plain-English justification (suggested App Review text)

> **Why we use Background Modes — Location updates and Bluetooth LE (`bluetooth-central`)**
>
> `<APP NAME>` is a workplace phone-distraction safety tool. Employees use it at locations equipped with a physical **NIX** Bluetooth beacon from GoPoint Technology.
>
> - **Location (Always) + `location` background mode:** The SDK uses Core Location **iBeacon region monitoring** and small on-device **learned geofences** around places where the NIX has been seen. That lets iOS wake the app when the employee arrives near the workplace beacon so monitoring can resume — including when the app is not on screen. This is **not** consumer navigation, fitness tracking, advertising, or analytics. Location coordinates are used **on the device** for region monitoring only; the GPTNixDistraction SDK **does not send location (or any user data) off the device**.
> - **`bluetooth-central` background mode:** The app acts as a Bluetooth LE **central** to detect and stay aware of the NIX accessory advertising as a workplace beacon (`GOPOINT NIX` / NIX iBeacon UUID). Background central mode is required so proximity monitoring can continue without keeping the app open.
>
> Together, these modes support **workplace / vehicle phone-distraction safety** around the customer’s installed NIX hardware — not user tracking for ads or cross-app profiling.

Customize “vehicle” only if your host product actually covers vehicle contexts; for desk/warehouse-only apps, say “workplace” only.

### What not to claim

- Do **not** claim a demo / simulated beacon mode (the SDK has none; a physical NIX is required).
- Do **not** claim the SDK uploads GPS tracks, analytics, or advertising IDs.
- Do **not** claim driving / `CLActivityTypeAutomotiveNavigation` features unless **your** binary actually implements them (standard SDK builds leave vehicle/Core Motion features **off**).
- Do **not** claim continuous background execution after the user swipes the app away — see [background-wake-after-swipe.md](known-limitations/background-wake-after-swipe.md).

---

## 2. Info.plist usage description templates

Required keys (standard SDK builds). Write strings in **your** app’s voice; App Review reads them.

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string><APP NAME> uses Bluetooth to detect the NIX beacon at your workplace so we can help reduce phone distraction while you are at work. Bluetooth is used only to find and connect to that workplace hardware—not to scan for unrelated devices for advertising.</string>

<key>NSLocationWhenInUseUsageDescription</key>
<string><APP NAME> uses your location to detect when you arrive at or leave your workplace near the NIX beacon. Location stays on this device for that workplace monitoring feature; it is not used for ads.</string>

<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string><APP NAME> needs Location set to Always so it can notice when you arrive near the workplace NIX beacon—even if the app is not on screen—and keep phone-distraction monitoring running at work. We use location on this device for beacon and workplace region monitoring only. Coordinates are not sent off the device by the NIX monitoring SDK.</string>
```

Optional — **only** if you ship a build with `GPT_ENABLE_VEHICLE_FEATURES=1`:

```xml
<key>NSMotionUsageDescription</key>
<string><APP NAME> uses motion data to detect driving activity for distraction monitoring.</string>
```

Standard SPM Release builds do **not** require `NSMotionUsageDescription`.

Also declare background modes (Signing & Capabilities or Info.plist):

```xml
<key>UIBackgroundModes</key>
<array>
    <string>bluetooth-central</string>
    <string>location</string>
</array>
```

---

## 3. App Privacy (Nutrition Label) & `PrivacyInfo.xcprivacy`

### What the SDK ships

File: `Sources/GPTNixDistractionCore/PrivacyInfo.xcprivacy` (copied into the package resources).

| PrivacyInfo key / type | Declared value | Meaning for hosts |
|---|---|---|
| `NSPrivacyTracking` | `false` | SDK does not track |
| `NSPrivacyTrackingDomains` | empty | No tracking domains |
| `NSPrivacyCollectedDataTypePreciseLocation` | Linked **no**, Tracking **no**, Purpose **App Functionality** | On-device region / workplace monitoring |
| `NSPrivacyCollectedDataTypeDeviceID` | Linked **no**, Tracking **no**, Purpose **App Functionality** | Bluetooth identifiers for the NIX |
| `NSPrivacyCollectedDataTypeProductInteraction` | Linked **no**, Tracking **no**, Purpose **App Functionality** | Motion/screen-style interaction signals used for monitoring (e.g. lock events) |
| `NSPrivacyAccessedAPICategoryUserDefaults` | Reason **CA92.1** | Persist learned dynamic geofence places (and related on-device prefs) |
| `NSPrivacyAccessedAPICategoryFileTimestamp` | Reason **C617.1** | As declared in `PrivacyInfo.xcprivacy` (region timestamp tracking) |

### Offline / transmission table (SDK only)

| Item | SDK behavior (verified on `main`) |
|---|---|
| Network access | **None.** No URL loading session / HTTP client in the SDK sources. |
| License check | **Offline** Ed25519 verification of `nixlic_v1` tokens against the app bundle ID. |
| GPS / coordinates | Used **on-device** for Core Location regions / geofences. **Not transmitted** by the SDK. |
| Bluetooth identifiers | Used **on-device** to detect / connect to the NIX; the SDK does not upload them. |
| Events (connect, disconnect, screen lock, …) | Delivered to **your** delegates in-process. |
| Data sent off-device by the SDK | **None.** |
| Advertising ID, contacts, accounts, analytics SDKs | **Not used** by GPTNixDistraction. |

### Filling App Store Connect App Privacy

- For **the SDK alone**, you can treat data as used for **App Functionality**, **not** linked to identity by the SDK, **not** used for tracking, and **not** transferred off-device by the library.
- Apple’s nutrition label is answered for the **app binary as shipped**. If **your** host app uploads session events, logs, crash reports, or account data, declare **those** collection types and purposes separately.
- Keep a privacy policy URL that matches what the **host** actually does.

Debug builds may log sensitive details when `logLevel` is `.verbose`. Ship production with `.warning` (default) or `.error`.

---

## 4. Hardware accessory / demo video checklist

App Review often asks how to exercise BLE + Always location without guessing. Prepare:

### Review notes checklist

- [ ] State that a **physical NIX** beacon is required (no simulated beacon / demo mode in the SDK).
- [ ] Offer how reviewers obtain a beacon (loan, GoPoint lab contact, or “video provided instead”).
- [ ] List exact permission steps: Bluetooth allow → Location **Always**.
- [ ] Describe the on-screen signal for success (e.g. “NIX Connected”).
- [ ] Link an **unlisted** demo video if you cannot ship hardware to Apple.

### Suggested reviewer hardware note

> Core monitoring depends on a physical **NIX** Bluetooth beacon installed at the workplace (iBeacon UUID `F85558BE-F026-44FB-B2EE-D23EFE6E200F`, advertised name `GOPOINT NIX`). Without a beacon nearby, the app installs, can show permission flows and license state, and can declare background modes, but it will not show a sustained NIX connection. <If lending hardware or providing a video: "A demonstration video is available at <VIDEO_URL>." / "Contact <CONTACT> for reviewer hardware."> There is no in-app demo mode that simulates the beacon.

### Unlisted demo video script (~2–3 minutes)

Record on a physical iPhone with a powered NIX in frame when possible.

1. **Cold start** — Launch `<APP NAME>`; show the permission rationale screen (if any).
2. **Bluetooth prompt** — Allow Bluetooth; narrate that it is only for the workplace NIX.
3. **Location prompts** — Allow Location; if iOS grants When In Use first, show opening **Settings → Location → Always** and returning to the app.
4. **BLE connection** — With the NIX nearby/powered, show the UI change to connected / monitoring active.
5. **Distraction-related signal** — Lock and unlock the phone (or your host’s distraction UI) so screen events / session UI update.
6. **Background** — Background the app (Home); optionally show Control Center / that monitoring is still intended via Always + background modes. Optional: brief note that after a **user swipe-away**, iOS may only give short region-wake windows (honest; see known limitation doc).
7. **Stop / open-app resume** — Return to the app; show connected state or your stop/start control if the host has one.

Upload as **unlisted** (or otherwise accessible without a login wall) and paste the link in App Review notes.

---

## 5. Distribution paths

Brief practical notes for NIX workplace deployments:

### Public App Store

- Full App Review, including Guideline **2.5.4** background-mode justification and clear permission strings.
- Expect questions about Always location and BLE accessories — use the text above.
- Best when the app has a general download audience but still needs employee login / org gating.

### Apple Business Manager — Unlisted App

- App is still reviewed by Apple but **not searchable** on the store; distribution via a direct link.
- Useful when you want App Store infrastructure without public discovery.
- Still prepare 2.5.4 / privacy answers; unlisted is not a review bypass.

### Apple Business Manager — Custom Apps

- Distributed to specific organizations through ABM / ASM.
- Fits B2B workplace tools tied to customer orgs and NIX hardware rollouts.
- Customers assign the app to managed devices/users via MDM.

### Enterprise / MDM (Apple Developer Enterprise Program)

- In-house distribution to employees of **your** organization (not a substitute for customer-wide public distribution).
- MDM can help with supervised-device policies (e.g. discouraging swipe-away, managing permissions) that make background monitoring more reliable operationally — still subject to iOS limits documented in [background-wake-after-swipe.md](known-limitations/background-wake-after-swipe.md).
- Enterprise signing has its own Program agreements; do not use it to distribute to arbitrary third-party customers outside those rules.

**Practical recommendation:** For most GoPoint customers embedding the SDK, **Custom Apps (ABM)** or **Unlisted** plus MDM-managed devices is often smoother than positioning the binary as a mass-market consumer utility. Public App Store remains fine when product/marketing requires it — just keep workplace-only claims accurate.

---

## 6. Suggested App Review notes (short form)

Paste into App Store Connect → App Review Information → Notes (customize):

> `<APP NAME>` is a workplace productivity / phone-distraction safety app. It uses Bluetooth LE and Location Always to detect a physical **NIX** beacon at the employee’s workplace (iBeacon + BLE central). Background Modes `location` and `bluetooth-central` exist so monitoring can continue when the app is not on screen. The GPTNixDistraction SDK does not send location or other user data off the device; license checks are offline. There is no demo beacon mode — see video `<VIDEO_URL>` / hardware contact `<CONTACT>`. Privacy policy: `<PRIVACY_URL>`.

For a plain-text twin of the 2.5.4 sections, see [`docs/reviewer/app-store-reviewer.txt`](reviewer/app-store-reviewer.txt).
