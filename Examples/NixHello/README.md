# NixHello Example App

Example SwiftUI host app for GPTNixDistraction. Copy the integration pattern, not the UI.

## What is in this example

- `AppDelegate` — start the SDK on a background region relaunch
- `NixMonitor` — `permissionRequestMode`, `licenseKey`, delegates
- `PermissionExplanationView` — manual Bluetooth and Location requests
- `workSessions` — displays in-SDK `WorkSessionTracker` metrics (no host reimplementation)

## Getting a License Key

The SDK requires a license key to function. To obtain one:

1. **Contact GoPoint Technology**
   - Email: sales@gopointtech.com
   
2. **Provide Your Information**
   - App bundle identifier: the bundle ID you will build and run with. The sample's default is `com.gopointtech.nixhello`; if you change it to your own bundle ID (see [Use your own bundle ID](#use-your-own-bundle-id)), give GoPoint that bundle ID.
   - Requested tier: Evaluation (30 days) or Production
   
3. **Receive Your License Token**
   - Format: `nixlic_v1.<payload>.<signature>`

## Setting Your License Key

Once you receive your license token, load it from a **gitignored** xcconfig — do not paste it into Swift source:

1. **Copy the example secrets file**:
   ```bash
   cp Secrets.xcconfig.example Secrets.xcconfig
   ```

2. **Edit `Secrets.xcconfig`** and set your token:
   ```
   NIX_LICENSE_KEY = nixlic_v1.eyJiaWQiOlsiY29t...
   ```

3. **Build and run** — `Config.xcconfig` optionally includes `Secrets.xcconfig`, which expands `$(NIX_LICENSE_KEY)` into Info.plist `NIXLicenseKey`. `NixMonitor` reads that key at launch. When the key is valid, the connection header shows a green "Licensed" badge and hides the License Status section. During the 7-day grace period, the header shows an amber "Grace period" badge and the License Status section appears with the grace end time.

`Secrets.xcconfig` is listed in `.gitignore` so real tokens stay out of git.

## Verifying Your License

After setting your license key:

1. **Build and run NixHello** in Xcode
2. **Check the license UI**:
   - ✅ **Valid**: a green "Licensed" badge in the connection header (License Status section hidden).
- ⚠️ **Grace period**: an amber "Grace period" badge in the connection header, plus the License Status section showing `Licensed (grace period, ends <date/time>)` and a reminder to renew before grace ends.
   - ⚠️ **Not valid**: the License Status section appears with an orange exclamation and the SDK's `invalidReason` in readable words (for example Expired, Missing, Bundle ID mismatch, Bad signature, Unknown key ID, or Malformed)
3. **Check the Xcode console** for SDK license messages (`checkLicenseStatus` is Info-level, so it appears when `logLevel` is `.info` or higher — already true for this example's Debug setting of `.verbose`; in a Release build this example uses `.warning`, so these Info-level messages are not printed):
   - Valid: `✅ License valid (production)` or `✅ License valid (evaluation)`
   - Invalid: `❌ License invalid: [reason]`. When detection is blocked, also `🚫 Detection disabled: [reason]`

## Troubleshooting

### License Failure Reasons

The License Status section shows a short title and the SDK's failure reason, so you don't have to guess from a generic "Missing or Invalid" message.

**Missing:**
- No license key has been set, or the key was cleared

**Malformed:**
- The token is not in the `nixlic_v1.<payload>.<signature>` format (3 parts separated by dots)
- Ensure you copied the entire token without modifications

**Bundle ID mismatch:**
- The license was issued for a different bundle ID than the one the app is built with (the sample's default is `com.gopointtech.nixhello`)
- Either change the app's bundle ID to the one your license was issued for (see [Use your own bundle ID](#use-your-own-bundle-id)), or request a new license for the bundle ID you are using

**Expired:**
- The status line includes the expiry date
- Licenses have a 7-day grace period after expiration
- Request a renewed license if expired beyond grace period

**Bad signature / Unknown key ID:**
- The token may have been truncated or altered, so copy it again in full
- Make sure you are using the evaluation or production key GoPoint issued to you

**Evaluation and production keys:**
- Evaluation and production keys issued by GoPoint both work with this prebuilt SDK, in Debug and Release builds of your app alike
- A key is checked against the app's bundle ID and its expiry date, not against whether the app is a Debug or Release build

### Console Logs

This example sets the SDK log level in `NixMonitor.swift`:

```swift
// In NixMonitor.swift startMonitoring()
#if DEBUG
distraction.logLevel = .verbose  // Debug builds of this example
#else
distraction.logLevel = .warning  // Release builds: warnings and errors only
#endif
```

`logLevel` controls which SDK messages are printed. The default is `.warning` (warnings and errors). `.info` also prints informational messages, including the license result, and is the level to use while developing. In a Release build of your app, keep `.warning` or use `.error`.

This package ships a prebuilt XCFramework, and the SDK's debug and verbose messages are not included in it. Setting `.debug` or `.verbose` therefore prints no more than `.info`. In a Debug build, this example's `.verbose` setting shows the same SDK messages as `.info`, including the license result. In a Release build, this example uses `.warning`, so Info-level license messages are not printed.

Filter the Xcode console for subsystem `com.gopointtech.GPTNixDistraction`.

## Running the Example

### Requirements
- Xcode 15.0+
- iOS 16.0+ Simulator or physical device
- Valid license key

### Steps

1. **Open the project**:
   ```bash
   open Examples/NixHello/NixHello.xcodeproj
   ```

2. **Set your license key** (see above)

3. **Use your own bundle ID** when running on a physical iPhone (see [Use your own bundle ID](#use-your-own-bundle-id))

4. **Select a simulator or device** (iPhone 15 or any iOS 16+)

5. **Build and run** (Cmd+R)

6. **Grant permissions** on the in-app permission screen. This example sets
   `GPTNixDistraction.permissionRequestMode = .manual` and calls
   `requestBluetoothPermission()` / `requestLocationPermission()`; it does not
   rely on automatic prompts from `shared()`.
   - Bluetooth: allow when prompted (`NSBluetoothAlwaysUsageDescription`)
   - Location: choose **Always** (`NSLocationAlwaysAndWhenInUseUsageDescription`).
     Always is required for background iBeacon / geofence monitoring. If iOS
     grants only When In Use, open Settings — calling the request API again
     will not upgrade the authorization.

Also enable **Location updates** and **Uses Bluetooth LE accessories** under
Signing & Capabilities → Background Modes (`UIBackgroundModes`: `location`,
`bluetooth-central`).

### Use your own bundle ID

The NixHello target ships with `PRODUCT_BUNDLE_IDENTIFIER` set to `com.gopointtech.nixhello`. To run the sample on a physical iPhone, change it to your own bundle ID, the one your license key was issued for:

1. In Xcode, select the **NixHello** project, then the **NixHello** target, and open **Signing & Capabilities**. Set **Bundle Identifier** to your bundle ID (for example `com.yourcompany.yourapp`). You can also change `PRODUCT_BUNDLE_IDENTIFIER` for the NixHello target under **Build Settings**, in both Debug and Release.
2. Under **Signing & Capabilities**, choose your own **Team**.

This matters for two reasons:

- **Signing on a device.** Xcode signs an iPhone build with a provisioning profile for the target's bundle ID and your team. `com.gopointtech.nixhello` is GoPoint's identifier, so a build for a physical iPhone cannot be signed until you use a bundle ID your team can sign. (The simulator does not need this.)
- **Matching your license.** A license key works only for the bundle ID it was issued for. If the app's bundle ID differs, the SDK reports a bundle ID mismatch and detection stays off. If you keep `com.gopointtech.nixhello`, you need a key issued for that bundle ID.

### Testing with NIX Beacon

For full testing with a physical NIX beacon:

1. **Run on a physical iOS device** (Simulator cannot access Bluetooth)
2. **Ensure NIX beacon is powered** and in range
3. **Beacon UUID**: `F85558BE-F026-44FB-B2EE-D23EFE6E200F`
4. **Wait for region entry** (bring device within ~10m of beacon)
5. **Connection status** should change to "NIX Connected" (cyan indicator in this example)

## Background wake after swipe-away

If the user swipes the app away, iOS can still relaunch it in the background
when the device enters the beacon region or a monitored geofence
(`launchOptions[.location]`). The process then runs for about 30 seconds and
is suspended. Location updates started from that background wake do not keep
the app alive.

If the app reached the foreground in the same process and is then backgrounded,
monitoring can continue. This is an iOS limitation; the host cannot work around
it by starting location updates from the wake. See `Sources/AppDelegate.swift`.

## What This Example Demonstrates

### SDK Integration (`AppDelegate.swift`, `NixHelloApp.swift`, `NixMonitor.swift`, `PermissionExplanationView.swift`)

- Set `GPTNixDistraction.permissionRequestMode = .manual` before `shared()`
- In `PermissionExplanationView`, check `status(for:)` (never prompts), then
  call `requestBluetoothPermission` / `requestLocationPermission` only for
  what's still `.notDetermined`. Completions arrive on the main queue.
- Start the SDK in `application(_:didFinishLaunchingWithOptions:)` when a
  background region launch finds permissions already granted
- Singleton: `GPTNixDistraction.shared()` — no separate `start()` API
- `licenseKey` on the shared instance (detection is disabled until it is valid)
- Delegates (callbacks may arrive off the main thread):
  - `GPTConnectionDelegate` — `nixConnectionEvent(_:)`
  - `GPTExceptionDelegate` — `nixExceptionEvent(_:occurredAt:)` (lock/unlock, connect, Bluetooth/location, with the time each event happened; `nixExceptionEvent(_:)` is still required and only called by SDKs without the dated callback)
- Debug-only host logs: coordinates and identifiers are gated with `#if DEBUG`

### In-SDK session metrics (`GPTNixDistraction.workSessions`)

NixHello no longer ships a host-side session tracker. Use the SDK API:
- `GPTNixDistraction.shared().workSessions` (`WorkSessionTracker`)
- Touch `workSessions` early at launch (in NixHello, `AppDelegate` calls NixHello's `NixMonitor.shared.startMonitoring()` helper, which accesses `GPTNixDistraction.shared().workSessions`; in your own app, touch `workSessions` right after `GPTNixDistraction.shared()`) for orphan recovery
- `NixMonitor` attaches `SessionUploadHook` (`WorkSessionDelegate.workSessionDidEnd`) as a logging/upload example
- Sessions start/end from dated `.nixConnected` / `.nixDisconnected`
- Pickups and in-app vs. distraction time are computed inside the SDK (lifecycle observed automatically)
- Read `@Published` state in `WorkSessionCard`, or extend `SessionUploadHook` to upload `WorkSessionSummary` to your backend (the SDK never uploads)

### UI (ContentView.swift)

- **License status display**, including the SDK failure reason when a license is not valid
- Real-time connection status
- Beacon and location information
- Last event display
- Work session metrics

## Next Steps

After running the example:

1. **Review the integration code** in `AppDelegate.swift`, `NixMonitor.swift`, and `PermissionExplanationView.swift`
2. **Wire `workSessions` / `WorkSessionDelegate`** for your backend upload and identity
3. **Build your own UI** or customize `ContentView.swift`
4. **Test with your NIX beacon** on a physical device
5. **Integrate into your app** following the [Quick Start](../../docs/quick-start.md)

## Support

- **SDK Documentation**: [Quick Start](../../docs/quick-start.md) | [Integration Guide](../../docs/integration-guide.md)
- **Package README**: [README](../../README.md)
- **Email**: sales@gopointtech.com
