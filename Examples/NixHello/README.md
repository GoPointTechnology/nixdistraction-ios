# NixHello Example App

Example SwiftUI host app for GPTNixDistraction. Copy the integration pattern, not the UI.

## What is in this example

- `AppDelegate` — start the SDK on a background region relaunch
- `NixMonitor` — `permissionRequestMode`, `licenseKey`, delegates
- `PermissionExplanationView` — manual Bluetooth and Location requests
- `WorkSessionTracker` — example host metrics from SDK exception events

## Getting a License Key

The SDK requires a license key to function. To obtain one:

1. **Contact GoPoint Technology**
   - Email: sales@gopointtech.com
   
2. **Provide Your Information**
   - App bundle identifier: `com.gopointtech.nixhello` (or your custom bundle ID)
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

3. **Build and run** — `Config.xcconfig` optionally includes `Secrets.xcconfig`, which expands `$(NIX_LICENSE_KEY)` into Info.plist `NIXLicenseKey`. `NixMonitor` reads that key at launch. When the key is accepted, the connection header shows a green "Licensed" badge (this example hides the License Status section while `isLicenseValid` is true).

`Secrets.xcconfig` is listed in `.gitignore` so real tokens stay out of git.

## Verifying Your License

After setting your license key:

1. **Build and run NixHello** in Xcode
2. **Check the license UI**:
   - ✅ **Valid**: a green "Licensed" badge in the connection header. This example hides the License Status section while `isLicenseValid` is true. The mapped title/detail (used when the section is shown, or if you display them yourself) are "Valid" / "Detection enabled" (grace: "Grace period — detection enabled")
   - ⚠️ **Not valid**: the License Status section appears with an orange exclamation and the SDK's `invalidReason` in readable words (for example Expired, Missing, Bundle ID mismatch, Bad signature, Unknown key ID, or Malformed)
3. **Check the Xcode console** for SDK license messages (`checkLicenseStatus` is Info-level, so it appears when `logLevel` is `.info` or higher — already true for this example's Debug `.verbose` setting):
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
- Your license must include `com.gopointtech.nixhello` (or your custom bundle ID)
- Request a new license with the correct bundle ID

**Expired:**
- The status line includes the expiry date
- Licenses have a 7-day grace period after expiration
- Request a renewed license if expired beyond grace period

**Bad signature / Unknown key ID:**
- The token may have been truncated or altered
- Test licenses work only in Debug builds; Release builds reject them

**Key ID and build configuration:**
- Release builds trust only the production key (`nix_v1_001`)
- Debug builds include additional test keys for development
- Test licenses work only in Debug builds; Release builds reject them

### Console Logs

**Debug builds only**: Verbose logging is automatically enabled in debug builds to show detailed SDK behavior:

```swift
// In NixMonitor.swift startMonitoring()
#if DEBUG
distraction.logLevel = .verbose  // Already set in this example's Debug builds
#else
distraction.logLevel = .warning  // Release builds: warnings and errors only
#endif
```

**Important**: Debug and verbose SDK logs are compiled out of Release (`Package.swift` defines `GPT_INTERNAL_BUILD` only for the Debug configuration). Warning, error, and info logs remain in Release; this example sets `logLevel = .warning` there, so only warnings and errors print. Do not ship `.verbose`.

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

3. **Select a simulator or device** (iPhone 15 or any iOS 16+)

4. **Build and run** (Cmd+R)

5. **Grant permissions** on the in-app permission screen. This example sets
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
  - `GPTBtuuidDelegate` — `nixBtuuidEvent(_:)`
- Debug-only host logs: coordinates and identifiers are gated with `#if DEBUG`

### Host business logic (`WorkSessionTracker.swift`)

Example layer on top of the SDK, not part of it:
- Start a session on `.nixConnected`, end it on `.nixDisconnected` (region exit is a no-op in the SDK)
- Use the event's date for start and end: a disconnect the SDK reports on a later wake, or after iOS relaunched a killed app, is dated at the loss. A session left open by a killed process is closed by that disconnect (fallback: at its last-known-alive time when a new session starts)
- Count pickups from `.screenUnLocked` / `.screenLocked`
- Measure in-app vs. distraction time from the host's `scenePhase`
- Build a `SessionSummary` you can persist or upload

### UI (ContentView.swift)

- **License status display**, including the SDK failure reason when a license is not valid
- Real-time connection status
- Beacon and location information
- Last event display
- Work session metrics

## Next Steps

After running the example:

1. **Review the integration code** in `AppDelegate.swift`, `NixMonitor.swift`, and `PermissionExplanationView.swift`
2. **Adapt the business logic** in `WorkSessionTracker.swift` to your needs
3. **Build your own UI** or customize `ContentView.swift`
4. **Test with your NIX beacon** on a physical device
5. **Integrate into your app** following the Quick Start guide (`quick-start.md` in the docs packet)

## Support

- **SDK Documentation**: Quick Start (`quick-start.md`) | Integration Guide (`integration-guide.md`)
- **Package README**: see the SDK package materials included with your delivery
- **Email**: sales@gopointtech.com
