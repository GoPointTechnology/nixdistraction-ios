# Integration Guide

Complete lifecycle, permissions, background behavior, and host-app responsibilities for the GPTNixDistraction iOS SDK (Swift Package).

For a minimal copy-paste path, see [Quick start](./quick-start.md). For App Store Guideline 2.5.4 declarations, Info.plist copy, and App Privacy answers, see the included App Store Review Template PDF.

## Table of Contents

- [Host app vs. SDK boundary](#host-app-vs-sdk-boundary)
- [Permissions & capabilities checklist](#permissions--capabilities-checklist)
- [Swift integration snippet](#swift-integration-snippet)
- [SDK lifecycle](#sdk-lifecycle)
- [License management](#license-management)
- [Beacon detection flow](#beacon-detection-flow)
- [Delegate protocols](#delegate-protocols)
- [`workSessions` (in-SDK session tracking)](#worksessions-in-sdk-session-tracking)
- [Always vs. When In Use location](#always-vs-when-in-use-location)
- [Background behavior](#background-behavior)
- [App relaunch](#app-relaunch)
- [Privacy and offline behavior](#privacy-and-offline-behavior)
- [Logging control](#logging-control)
- [Vehicle / motion features (disabled by default)](#vehicle--motion-features-disabled-by-default)
- [Best practices](#best-practices)
- [Advanced topics](#advanced-topics)

## Host app vs. SDK boundary

| Task | Host app | SDK |
|---|---|---|
| Add `Info.plist` usage descriptions (`NSBluetoothAlwaysUsageDescription`, `NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription`) | **Owns** | — |
| Enable Background Modes: **Location updates** (`location`) and **Uses Bluetooth LE accessories** (`bluetooth-central`) | **Owns** (Signing & Capabilities / `UIBackgroundModes`) | Requires both; sets `allowsBackgroundLocationUpdates = YES` internally |
| Explain why permissions are needed (onboarding / rationale UI) | **Owns** | — |
| Choose when system prompts appear | Sets `GPTNixDistraction.permissionRequestMode` **before** the first `shared()` call | **Automatic** (default): prompts when `shared()` first runs. **Manual** (recommended): prompts only when you call the request APIs |
| Show Bluetooth / Location system prompts | Calls `requestBluetoothPermission` / `requestLocationPermission` / `requestAllPermissions` in **manual** mode | Creates Core Bluetooth / Core Location managers; requests **Always** location |
| Read permission state without prompting | Calls `status(for:)` / `allRequiredPermissionsAuthorized()` / `canDetect()` | Reports `PermissionStatus` |
| Send the user to Settings after denial or to upgrade When In Use → Always | **Owns** (`UIApplication.openSettingsURLString`) | Does not open Settings |
| Set license key | Sets `licenseKey` on the shared instance | Verifies **offline** (Ed25519); no network |
| React to connect / disconnect / screen / radio events | Implements delegates | Delivers events; manages BLE scan, iBeacon region, learned geofences, screen-lock observation |
| Session / pickup / distraction policy | Optional: use `workSessions` (`WorkSessionTracker`) or keep a custom tracker on raw dated events | In-SDK tracker + dated exception events (raw delegates unchanged) |
| App Store / App Privacy disclosures | **Owns** (host + any of your own collection) | Ships `PrivacyInfo.xcprivacy`; collects/transmits **no** data off-device |

**Public module API** (umbrella `GPTNixDistractionSDK.h`): `GPTNixDistraction`, `GPTMotionDetector`, `CBUUID+GPTPublic`.  
**Not public:** `GPTLocationManager` (header lives beside sources, not under `include/`; do not import it). There is **no** demo mode and **no** location-callback delegate (`nixLocationEvent` / `GPTLocationDelegate` were removed).

## Permissions & capabilities checklist

Verified against `Examples/NixHello/Info.plist`, public headers, `Package.swift`, and SDK sources on `main`.

### Info.plist usage descriptions (required)

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>This app uses Bluetooth to detect the NIX workplace beacon for distraction monitoring.</string>

<key>NSLocationWhenInUseUsageDescription</key>
<string>This app uses location to detect when you arrive at or leave the workplace.</string>

<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>This app uses location services to monitor your presence at work and detect workplace region entry/exit, including when the app is not on screen.</string>
```

Write honest, app-specific strings. App Review reads them. Stronger copy-paste templates are in the included App Store Review Template PDF (Info.plist usage description templates).

### Info.plist — optional

| Key | When needed |
|---|---|
| `NSMotionUsageDescription` | **Only** if you build the SDK with `GPT_ENABLE_VEHICLE_FEATURES=1`. Standard SPM / Release builds do **not** define that flag and do **not** request Motion & Fitness. |

Standard production monitoring uses **Core Location** (iBeacon region monitoring, significant/standard location updates, learned circular geofences) and **Core Bluetooth** (central role scan/connect to the NIX). It does **not** require Core Motion / `NSMotionUsageDescription`.

### Background Modes (required)

Signing & Capabilities → **+ Capability** → **Background Modes**, or equivalently in Info.plist:

```xml
<key>UIBackgroundModes</key>
<array>
    <string>bluetooth-central</string>
    <string>location</string>
</array>
```

| Mode | Why the SDK needs it |
|---|---|
| `bluetooth-central` | Keep BLE central scanning / connection to the physical NIX alive when the app is not foregrounded |
| `location` | iBeacon / CLRegion monitoring and background location so iOS can wake the app near the workplace NIX; SDK sets `allowsBackgroundLocationUpdates` |

### Permission APIs (SDK)

| API | Role |
|---|---|
| `GPTNixDistraction.permissionRequestMode` | Class property; set **before** first `shared()` |
| `status(for:)` | `.bluetooth` / `.location` / `.motion` — never prompts |
| `allRequiredPermissionsAuthorized()` | Bluetooth authorized **and** Location **Always** |
| `requestBluetoothPermission(completion:)` | Manual mode; main-queue completion |
| `requestLocationPermission(completion:)` | Manual mode; requests **Always** (iOS may grant When In Use first) |
| `requestAllPermissions(completion:)` | Manual mode; Bluetooth then Location |
| `requestMotionPermission(completion:)` | No-op for Motions status unless vehicle features are compiled in |
| `canDetect()` | Valid license **and** `allRequiredPermissionsAuthorized()` |

`PermissionStatus.authorized` for location means **Always**. `.whenInUse` is insufficient for background monitoring.

### Checklist

- [ ] Package added; `import GPTNixDistraction`
- [ ] Three required usage-description keys present (Motion key omitted unless vehicle build)
- [ ] `UIBackgroundModes`: `bluetooth-central` + `location`
- [ ] `permissionRequestMode = .manual` set before first `shared()` (recommended)
- [ ] `licenseKey` set (detection stays off until `isLicenseValid`)
- [ ] Delegates set immediately after `shared()`
- [ ] Manual requests run from a user action (and again on launch when already granted, to finish SDK setup without prompting)
- [ ] UX guides users to **Always** if iOS returns When In Use
- [ ] App Store notes prepared with the included App Store Review Template PDF

## Swift integration snippet

Verified against current public headers (`GPTNixDistraction.h`, `GPTNixDistractionSDK.h`). Manual permission mode matches [Quick start](./quick-start.md) and the included `NixHello` sample app.

```swift
import UIKit
import GPTNixDistraction

final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Must be set BEFORE the first shared() call.
        GPTNixDistraction.permissionRequestMode = .manual

        let nix = GPTNixDistraction.shared()
        nix.logLevel = .warning
        // Load from Info.plist ← gitignored Secrets.xcconfig (see NixHello). Never commit a real key.
        nix.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String

        nix.connectionDelegate = self
        nix.exceptionDelegate = self

        // Config + WorkSessionDelegate + stale lastSession flush (see workSessions).
        attachWorkSessions()

        // On later launches (including background region wakes), finish setup
        // without prompting when Bluetooth + location were already granted.
        let location = GPTNixDistraction.status(for: .location)
        if GPTNixDistraction.status(for: .bluetooth) == .authorized,
           location == .authorized || location == .whenInUse {
            requestNixPermissions()
        }
        return true
    }

    func requestNixPermissions() {
        let nix = GPTNixDistraction.shared()
        nix.requestBluetoothPermission { _ in
            nix.requestLocationPermission { location in
                // Only .authorized (Always) enables full background monitoring.
                _ = location == .authorized && nix.canDetect()
            }
        }
    }
}

extension AppDelegate: GPTConnectionDelegate {
    // Thread is not guaranteed — hop to main before UI / @MainActor state.
    nonisolated func nixConnectionEvent(_ connected: Bool) {
        DispatchQueue.main.async {
            // Update host UI / session policy
            _ = connected
        }
    }
}

extension AppDelegate: GPTExceptionDelegate {
    nonisolated func nixExceptionEvent(_ exception: ExceptionType) {
        // Required protocol method. Prefer the dated overload below when available.
        _ = exception
    }

    // If implemented, the SDK calls this instead of nixExceptionEvent(_:) (never both).
    // Always delivered on the main queue. Use `date` for session start/end.
    nonisolated func nixExceptionEvent(_ exception: ExceptionType, occurredAt date: Date) {
        switch exception {
        case .nixConnected, .nixDisconnected,
             .screenLocked, .screenUnLocked,
             .bluetoothOff, .locationServicesOff, .nixPaused, .none:
            break
        @unknown default:
            break
        }
        _ = date
    }
}
```

There is **no** `start()` / `stop()` API. Detection begins when the license is valid, Bluetooth is authorized, location is **Always**, and (in manual mode) the request APIs have run in this process so managers are created.

If your host type is `@MainActor`, mark delegate methods `nonisolated` and hop to main — see [Swift 6 and `@MainActor` hosts](#swift-6-and-mainactor-hosts).

## SDK Lifecycle

### Initialization

```swift
// Set mode before the first shared() call (manual recommended).
GPTNixDistraction.permissionRequestMode = .manual

let distraction = GPTNixDistraction.shared()
distraction.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
```

**When to initialize**: As early as possible — typically in `application(_:didFinishLaunchingWithOptions:)` — so background region relaunches re-attach delegates quickly.

**What happens on init** (high level):

1. SDK prepares internal managers (location, motion scaffolding, Bluetooth) according to permission mode.
2. Registers for system notifications (screen lock/unlock, etc.).
3. Monitoring runs when location/Bluetooth permissions and a **valid license** allow it.

**License requirement**: Detection will not work without a valid license key. The SDK logs clearly if the license is missing, invalid, or expired.

### Delegate Setup

Set delegates immediately after getting the shared instance:

```swift
distraction.connectionDelegate = self
distraction.exceptionDelegate = self
```

### Teardown

The SDK singleton persists for the process lifetime. There is no public `stop()` / `shutdown()`. Background monitoring continues according to iOS background modes and authorization.

## License Management

### Setting a License Key

```swift
let distraction = GPTNixDistraction.shared()
// Prefer Info.plist ← gitignored Secrets.xcconfig (see NixHello). Never commit a real key.
distraction.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
```

Set early (right after `shared()`). You can update the property later.

### Checking License Status

Use `isLicenseValid` to decide whether detection can run, and inspect `licenseInfo.status` to decide what to show in your UI (for example, surfacing a renewal banner during `.grace`):

```swift
// Gate detection on isLicenseValid (true for .valid and .grace)
if distraction.isLicenseValid {
    print("Detection enabled")
} else {
    print("Detection disabled")
}

// Branch on licenseInfo.status for user/ops messaging
let info = distraction.licenseInfo
switch info.status {
case .valid:
    print("Licensed (tier: \(info.tier))")
case .grace:
    let graceEnd = info.expiryDate?.addingTimeInterval(7 * 24 * 60 * 60)
    print("Licensed (grace period, ends \(String(describing: graceEnd)))")
case .expired, .invalid, .missing:
    print("License inactive: \(info.invalidReason ?? "check licenseKey")")
@unknown default:
    break
}
```

### License Status Types

- **Valid**: Within validity period — detection works
- **Grace**: Expired but within 7-day grace — detection continues; the SDK logs a warning when detection is checked (and a Warning-level status line when `licenseKey` is set). The SDK does not display UI automatically, so inspect `licenseInfo.status == .grace` and `expiryDate` if you want to warn users or ops
- **Expired**: Beyond grace — detection disabled
- **Invalid**: Signature / format / bundle ID — detection disabled
- **Missing**: No key — detection disabled

### Obtaining a License

Contact GoPoint Technology (`sales@gopointtech.com`): provide your app’s bundle identifier and evaluation vs. production tier. Format: `nixlic_v1.<payload>.<signature>`.

**Do not commit the key in source.** Prefer a gitignored `Secrets.xcconfig` that expands into `Info.plist`:

1. Create a gitignored `Secrets.xcconfig` containing:
   ```
   NIX_LICENSE_KEY = nixlic_v1.<payload>.<signature>
   ```
2. Attach it in Xcode: open **Project → Info → Configurations** (or your target's **Build Settings → Based on Configuration File**) and set Debug/Release to `Secrets.xcconfig`.
3. Add `NIXLicenseKey` to `Info.plist` so Xcode expands `$(NIX_LICENSE_KEY)` at build time:
   ```xml
   <key>NIXLicenseKey</key>
   <string>$(NIX_LICENSE_KEY)</string>
   ```
4. Read `Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String` at launch (reference wiring also ships in [`NixHello`](../Examples/NixHello/README.md) with `Secrets.xcconfig.example`).

Verification is **offline** (embedded Ed25519 public key + bundle ID check). The SDK makes **no** network request to validate a license.

## Beacon Detection Flow

### 1. Location permission

The SDK uses **iBeacon region monitoring** (Core Location):

- **When In Use**: Foreground-oriented; not sufficient for reliable background workplace monitoring
- **Always**: Required for background region wakes and full monitoring (`allRequiredPermissionsAuthorized()` / `canDetect()`)

### 2. Region entry

When the device enters the workplace region (NIX beacon UUID):

1. iOS can wake / relaunch your app
2. SDK receives region entry
3. SDK starts actively scanning for BLE devices advertising the NIX

**Beacon UUID**: `F85558BE-F026-44FB-B2EE-D23EFE6E200F`

### 3. Beacon discovery

When the SDK discovers a device advertising **GOPOINT NIX**:

1. SDK initiates BLE connection
2. `nixConnectionEvent(true)`
3. `nixExceptionEvent(.nixConnected)` (or the dated overload)

### 4. Connected monitoring

While connected, the SDK observes screen lock/unlock and related radio/location conditions, and delivers exception / connection events to your delegates.

### 5. Disconnection

Out of range or power-off:

1. BLE connection drops
2. `nixConnectionEvent(false)`
3. `nixExceptionEvent(.nixDisconnected)` (possibly dated earlier after a suspension / kill — see below)

### 6. Region exit

**By design**, region exit is largely a no-op for host policy: the region represents the workplace; entry jumpstarts connection. Staying inside the region does not guarantee BLE range. Prefer connection / dated disconnect events for session accounting.

## Delegate Protocols

### GPTConnectionDelegate

```swift
protocol GPTConnectionDelegate {
    func nixConnectionEvent(_ connected: Bool)
}
```

- `true`: BLE connection to NIX established  
- `false`: BLE connection lost  

**Thread**: Not guaranteed. Hop to main before UI / `@MainActor` state.

### GPTExceptionDelegate

```swift
protocol GPTExceptionDelegate {
    func nixExceptionEvent(_ exception: ExceptionType)
    @objc optional func nixExceptionEvent(_ exception: ExceptionType, occurredAt date: Date)
}
```

If you implement the optional dated method, the SDK calls **it instead of** `nixExceptionEvent(_:)` (never both). Both are delivered on the **main queue** (synchronously if already on main).

**Dated disconnects** (summary):

- Most events are dated near “now.”
- `.nixDisconnected` can arrive late after suspension, dated at beacon-region exit.
- After a kill while connected, the SDK may end the prior session with a dated disconnect on relaunch (or continue the session if the NIX is confirmed present within policy windows). See header comments in `GPTNixDistraction.h` and `WorkSessionTracker` (`workSessions`).

| Case | When |
|---|---|
| `.nixConnected` | BLE connection established |
| `.nixDisconnected` | BLE connection lost (may be backdated) |
| `.screenLocked` / `.screenUnLocked` | Device lock state |
| `.bluetoothOff` | Bluetooth powered off |
| `.locationServicesOff` | Location services disabled |
| `.nixPaused` | iOS paused location updates |
| `.none` | Idle |

Raw value `0x09` is reserved (legacy) and never delivered.

```swift
let current = distraction.nixException
```

### Swift 6 and `@MainActor` hosts

Delegate protocols are Objective-C and not actor-isolated. For `@MainActor` types, mark methods `nonisolated` and hop to main:

```swift
import GPTNixDistraction

@MainActor
final class WorkMonitor: NSObject, ObservableObject {
    @Published var isConnected = false
    @Published var lastEvent: Date?
}

extension WorkMonitor: GPTConnectionDelegate {
    nonisolated func nixConnectionEvent(_ connected: Bool) {
        DispatchQueue.main.async { self.isConnected = connected }
    }
}

extension WorkMonitor: GPTExceptionDelegate {
    nonisolated func nixExceptionEvent(_ exception: ExceptionType) { }

    nonisolated func nixExceptionEvent(_ exception: ExceptionType, occurredAt date: Date) {
        MainActor.assumeIsolated { self.lastEvent = date }
    }
}
```

Use `MainActor.assumeIsolated` only for exception callbacks (promised on main). Connection callbacks should use `DispatchQueue.main.async`.

## `workSessions` (in-SDK session tracking)

Use `GPTNixDistraction.shared().workSessions` (`WorkSessionTracker`) for pickups, in-app time, distraction time, and completed `WorkSessionSummary` records. The tracker is a process-wide singleton owned by the SDK. It is fed automatically from licensed exception/connection events; app lifecycle is observed inside the SDK via `UIApplication` notifications—no `scenePhase` wiring is needed.

Defaults: `countForegroundUseAsDistraction = false`, `persistInProgressSession = true`. Set configuration before monitoring begins; changing values mid-session is undefined. The SDK never uploads—identity (employee, shift) and persistence stay in the host app.

### Attach at launch (orphan recovery)

Call `attachWorkSessions()` early after `shared()` / `licenseKey` / connection and exception delegates. That first `workSessions` read recovers a kill-and-resume orphan when the NIX is already connected, applies configuration, and attaches your upload delegate:

```swift
let nix = GPTNixDistraction.shared()
nix.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
nix.connectionDelegate = self
nix.exceptionDelegate = self

// Config + WorkSessionDelegate + stale lastSession flush (defined below).
attachWorkSessions()
```

Reading `workSessions` after a kill + relaunch syncs once. Reading again later does not restart a session after a manual `endSession()`.

### Configuration, delegate, and summary

```swift
import GPTNixDistraction

@MainActor
final class SessionUploader: WorkSessionDelegate {
    // workSessions.delegate is weak: retain this strongly for the life of the app.
    static let shared = SessionUploader()
    private var deliveredSessionIDs = Set<UUID>()

    func workSessionDidStart(_ tracker: WorkSessionTracker) {
        // Optional: UI / analytics when on-site tracking begins.
    }

    func workSessionDidUpdate(_ tracker: WorkSessionTracker) {
        // Optional: live pickups / times changed.
    }

    func workSessionDidEnd(_ summary: WorkSessionSummary) {
        deliverIfNeeded(summary)
    }

    /// Dedupe by session id so a stale `lastSession` flush and a later
    /// delegate callback for the same summary are not uploaded twice.
    func deliverIfNeeded(_ summary: WorkSessionSummary) {
        guard deliveredSessionIDs.insert(summary.id).inserted else { return }
        // Persist or upload: summary.id, startTime, endTime, duration,
        // pickups, inAppTime, distractionTime, longestDistractionStretch,
        // unknownTime, endReason (.beaconDisconnected, .recoveredAfterTermination, .manual).
        // Schema: WorkSessionSummary.currentSchemaVersion
    }
}

@MainActor
func attachWorkSessions() {
    let sessions = GPTNixDistraction.shared().workSessions
    sessions.applyConfiguration(
        WorkSessionConfiguration(
            countForegroundUseAsDistraction: false, // default
            persistInProgressSession: true          // default
        )
    )
    sessions.delegate = SessionUploader.shared

    // Stale orphans (>12h) are closed during WorkSessionTracker init — before
    // this delegate is set — so workSessionDidEnd never fires for them. The
    // summary lives only in lastSession; forward it now (deduped by id).
    if let pending = sessions.lastSession {
        SessionUploader.shared.deliverIfNeeded(pending)
    }
}
```

SwiftUI can observe the tracker directly. Refresh live times on a timer (or
`TimelineView`): `liveDistractionTime` / `liveInAppTime` are computed getters
and do not publish on their own, so a static `Text` freezes in the foreground:

```swift
import SwiftUI
import GPTNixDistraction

struct SessionMetricsView: View {
    @ObservedObject private var sessions = GPTNixDistraction.shared().workSessions
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        // Touch `now` so each timer tick re-evaluates live* getters.
        let _ = now
        VStack(alignment: .leading, spacing: 8) {
            Text("Pickups: \(sessions.currentPickups)")
            Text("In-app: \(Int(sessions.liveInAppTime)) s")
            Text("Distraction: \(Int(sessions.liveDistractionTime)) s")
        }
        .onReceive(timer) { now = $0 }
    }
}
```

### Public surface (hosts)

| API | Role |
|---|---|
| `workSessions` | `@MainActor` accessor on `GPTNixDistraction` |
| `applyConfiguration(_:)` / `delegate` | Policy + lifecycle callbacks |
| `@Published` live metrics | `isOnSite`, `currentSessionStart`, `currentPickups`, `inAppTime`, `distractionTime`, `unknownTime`, `longestDistractionStretch`, `lastSession` (read-only from outside the SDK) |
| Live helpers | `liveInAppTime`, `liveDistractionTime`, `liveUnknownTime` |
| `endSession(at:)` | Manual close (`endReason` `.manual`) |
| Types | `WorkSessionConfiguration`, `WorkSessionSummary` (+ `currentSchemaVersion`), `WorkSessionEndReason`, `WorkSessionDelegate` |

Event-feeding, persistence recovery, and test hooks are package-internal (not part of the public host API). Prefer `workSessions` over forwarding raw delegates into a second tracker.

`workSessions` is Swift-only. Objective-C hosts keep using the raw delegates or the Swift overlay.

## Always vs. When In Use location

| Status (`status(for: .location)`) | Meaning | Monitoring |
|---|---|---|
| `.authorized` | **Always** | Full background iBeacon / geofence wakes; required by `allRequiredPermissionsAuthorized()` and `canDetect()` |
| `.whenInUse` | While Using | Not enough for production workplace background monitoring; guide the user to Settings → Location → **Always** |
| `.denied` / `.restricted` | Blocked | Detection cannot run; send user to Settings |
| `.notDetermined` | Not asked | Call `requestLocationPermission` (manual mode) |

iOS often shows **When In Use** first, then an upgrade prompt for Always. Calling `requestLocationPermission` again after When In Use will **not** reliably upgrade — open Settings.

**Always is required** because the product depends on region monitoring and background relaunch near the physical NIX, not on keeping the UI open.

## Background Behavior

### What works

- iBeacon / learned geofence region monitoring (iOS can relaunch a terminated app on region events)
- BLE central activity while background modes and authorization allow
- Screen lock/unlock observation while the process is running
- Delegate callbacks while the process is running
- SDK-managed `beginBackgroundTask` windows for short scan / cleanup work
- SDK sets `allowsBackgroundLocationUpdates` internally — the host must still declare the `location` background mode

### Known limitation: swipe-away wake

If the user **swipes the app away**, iOS can still relaunch it in the background for a region event. That wake typically gets a short execution window (~one background-task budget, on the order of tens of seconds). The process is then **suspended**. Stationary workers near a beacon may see long silent gaps until the next wake or until the user opens the app.

**Foreground-started** sessions that later background generally keep running better than **background-only** relaunches after a user kill.

This is a known iOS limitation (background wake after swipe-away): after a swipe-away relaunch, iOS typically grants only a short execution window before suspending the process again.

### What does not work well in background

- Assuming continuous 30 s connection checks after a swipe-away relaunch
- High-frequency UI updates while suspended
- Relying on Motion / vehicle features (disabled in standard builds)

## App Relaunch

### Background relaunch

If the app is terminated and a region entry occurs:

1. iOS relaunches the app in the background
2. You have a short window to re-initialize
3. Call `GPTNixDistraction.shared()` early, set `licenseKey` and delegates again
4. Call `attachWorkSessions()` so orphaned sessions recover and your upload delegate is attached (flush `lastSession` if a stale orphan closed before the delegate existed)
5. In manual mode, if permissions are already granted, call the request APIs to finish manager setup **without** prompting

### State restoration

The SDK persists learned dynamic geofence places in `UserDefaults` (declared in `PrivacyInfo.xcprivacy` under UserDefaults reason **CA92.1**) and restores them at launch via its **internal** location manager. Host apps do not call a public restore API.

### Darwin notification

The SDK listens for `com.apple.mobile.SubstantialTransition` for launch-related detection. This is a semi-private API that may draw App Store scrutiny — treat it as a known limitation when preparing App Review notes.

## Privacy and offline behavior

Verified against the public SDK API in this release:

| Topic | SDK behavior |
|---|---|
| Network | **No** `URLSession` / `NSURLSession` / HTTP client usage in the SDK. License verification is offline Ed25519. |
| Off-device transmission | **None** by the SDK. Coordinates, BLE identifiers, and events are not uploaded by the library. |
| On-device use of location | Core Location for iBeacon region monitoring, significant/standard updates, and learned ~100 m geofences near NIX sightings — **app functionality**, on-device |
| On-device identifiers | Bluetooth identifiers used to find / connect to the NIX |
| Product interaction | Screen lock/unlock and related presence events delivered to **your** delegates |
| Host uploads | If **your** app sends events, analytics, or logs to a server, **you** must declare that separately in App Privacy |

Manifest details and App Store Connect mapping are in the included App Store Review Template PDF (App Privacy / PrivacyInfo.xcprivacy section).

## Logging Control

Default: warnings and errors only (`LogLevel.warning`).

```swift
public enum LogLevel {
    case off, error, warning, info, debug, verbose
}
```

- `logLevel` controls which SDK messages are printed. `.info` adds informational messages, including the license result, and is the level to use while developing.
- This package ships a prebuilt XCFramework. The SDK's debug and verbose messages are not included in it, so `.debug` and `.verbose` print no more than `.info`.
- **Recommendation**: `.info` while integrating; `.warning` (the default) or `.error` in a Release build of your app.

```swift
distraction.logLevel = .info      // While integrating, so the license result is logged
// distraction.logLevel = .warning  // Default; use .warning or .error in Release
```

Subsystem: `com.gopointtech.GPTNixDistraction` (`os_log`).

## Vehicle / motion features (disabled by default)

Standard `Package.swift` builds do **not** define `GPT_ENABLE_VEHICLE_FEATURES`. Therefore:

- No Motion & Fitness prompt
- `NSMotionUsageDescription` not required
- Accelerometer / `CMMotionActivity` vehicle paths are compiled out
- Workplace NIX beacon + Core Location monitoring work normally

`GPTMotionDetector` remains a **public** type (historical / optional utility). Host apps integrating workplace monitoring should treat **`GPTNixDistraction`** as the integration surface; do not assume vehicle motion APIs are active.

To enable vehicle features (internal / advanced only): compile with `GPT_ENABLE_VEHICLE_FEATURES=1`, add `NSMotionUsageDescription`, and optionally set `GPTMotionDetector.shared().useM7IfAvailable = true`. **Not recommended** for standard NIX workplace App Store builds.

## Best Practices

1. **Initialize early** in `didFinishLaunching`, including for background launches (`@UIApplicationDelegateAdaptor` in SwiftUI).
2. **Manual permission mode** with an in-app rationale screen before system prompts (see NixHello).
3. **Set delegates immediately** after `shared()`.
4. **Hop to main** for connection callbacks; exception callbacks are already on main.
5. **Handle all `ExceptionType` cases** with `@unknown default`.
6. **Guide users to Always** when status is `.whenInUse`.
7. **Test on a physical device** with a real NIX — Simulator has no Bluetooth.
8. **Test swipe-away relaunch** and account for the known background-wake-after-swipe limitation (short execution window, then suspension).
9. **Never commit license keys** or tokens.

## Advanced Topics

### Dynamic geofence regions

The SDK learns circular regions (~100 m) around NIX sighting locations, capped below iOS’s 20-region limit so one slot remains for the NIX beacon region. Places persist in `UserDefaults` and restore at launch. Managed internally via private `GPTLocationManager` — do not drive this from the host.

### Location manager

`GPTLocationManager` is **not** part of the public module API (header is outside `include/`; not imported by `GPTNixDistractionSDK.h`). Use `GPTNixDistraction` only.

### Beacon notifications

Exported notification name constants (also usable via `NotificationCenter` if needed; **delegates are preferred**):

```objc
extern NSString * const BeaconStateChangeNotification;
extern NSString * const BeaconStateOutsideNotification;
extern NSString * const BeaconRangeNotification;
extern NSString * const LocationNotAuthorized;
extern NSString * const AutomaticLocationPauseNotification;
```

### Background tasks

The SDK uses `beginBackgroundTask` internally for short scan / hold windows. Host apps do **not** need to wrap SDK calls in their own background tasks for normal monitoring. Hosts also cannot defeat the swipe-away suspension limit by starting location updates from a background-only wake.

## Need More Information?

- **[Quick Start](./quick-start.md)** — minimal SwiftUI path
- **App Store Review Template PDF** (included in the onboarding packet) — Guideline 2.5.4, Privacy, distribution
- **Short App Review notes** — use the paste-ready sections in the included App Store Review Template PDF
- **Background wake after swipe-away** — known iOS limitation (short wake window, then suspension); see Background Behavior above
- **[`NixHello` sample app](../Examples/NixHello/README.md)** (included) — working SwiftUI host
- **[Package README](../README.md)** — overview and install
- **Email**: sales@gopointtech.com
