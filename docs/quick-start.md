# Quick Start

The minimum to get GPTNixDistraction running in a SwiftUI app: add the package, set the license key, declare permissions and background modes, create the SDK at launch, request permissions, and log SDK events. Every code block below compiles as written. Copy each file as-is, then replace the license key and the `YourApp` name.

For a full example app (permission screen, Settings fallback, session metrics), see the included [`NixHello` sample app](../Examples/NixHello/README.md). For host vs. SDK responsibilities and background behavior, see the [Integration guide](./integration-guide.md). For App Store Guideline 2.5.4 and App Privacy copy, see the included App Store Review Template PDF.

## Requirements

- iOS 16.0+ deployment target
- Xcode 15+ (checked with Xcode 26.3, in Swift 5 and Swift 6 language modes)
- A license key issued for your app's bundle ID (see [License key](#license-key))
- A physical iPhone and a NIX beacon to see connection events. The iOS Simulator has no Bluetooth, so it can only show launch and license results.

## 1. Add the package

In Xcode, choose **File → Add Package Dependencies…**, enter this URL, and add the **GPTNixDistraction** library to your app target:

```
https://github.com/GoPointTechnology/nixdistraction-ios
```

For **Dependency Rule**, choose **Exact Version** `0.7.4` for reproducible evaluation builds (**Up to Next Major Version** starting at `0.7.4` is optional after evaluation) (or in `Package.swift`: `.package(url: "https://github.com/GoPointTechnology/nixdistraction-ios", from: "0.7.4")`).

## 2. Info.plist keys

Add these keys to your app's Info.plist. If your target has no Info.plist file, add them on the target's **Info** tab instead. Write your own usage strings, because App Review reads them.

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Detects the NIX beacon at your workplace.</string>
<key>NSLocationWhenInUseUsageDescription</key>
<string>Detects when you arrive at or leave your workplace.</string>
<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>Detects when you arrive at or leave your workplace, including when the app is closed.</string>
<key>UIBackgroundModes</key>
<array>
    <string>bluetooth-central</string>
    <string>location</string>
</array>
```

`UIBackgroundModes` is the same setting as **Signing & Capabilities → + Capability → Background Modes** with **Location updates** and **Uses Bluetooth LE accessories** checked. Use either one.

`NSMotionUsageDescription` is not needed. Standard SDK builds never request Motion & Fitness.

## 3. App entry

SwiftUI needs `@UIApplicationDelegateAdaptor` so the AppDelegate in step 4 runs on every launch, including when iOS launches your app in the background. In a UIKit app, skip this file and use your existing AppDelegate.

```swift
// File: YourApp.swift
import SwiftUI

@main
struct YourApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
```

## 4. Create the SDK, set the license key, and log events

```swift
// File: AppDelegate.swift
import UIKit
import os
import GPTNixDistraction

class AppDelegate: NSObject, UIApplicationDelegate, GPTConnectionDelegate, GPTExceptionDelegate {

    private let log = Logger(subsystem: "com.yourcompany.yourapp", category: "NIX")

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Must be set before the first GPTNixDistraction.shared() call.
        // .manual means the SDK never shows a permission prompt on its own.
        GPTNixDistraction.permissionRequestMode = .manual

        let nix = GPTNixDistraction.shared()
        nix.logLevel = .info  // Set before licenseKey so the license result is logged.
        // Load from Info.plist ← gitignored Secrets.xcconfig (NIX_LICENSE_KEY). Never commit a real key.
        nix.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
        // Use isLicenseValid to decide whether detection can run, and licenseInfo.status for UI.
        let license = nix.licenseInfo
        if license.status == .grace {
            log.warning("NIX license in 7-day grace period; renew before expiry + 7 days")
        } else {
            log.info("NIX license valid: \(nix.isLicenseValid, privacy: .public) (status: \(license.status.rawValue))")
        }

        // Delegates are weak. The AppDelegate lives as long as the app does.
        nix.connectionDelegate = self
        nix.exceptionDelegate = self

        // Config + WorkSessionDelegate + stale lastSession flush (see step 5).
        attachWorkSessions()

        // This runs on every launch, including background launches with no UI.
        // Restart the SDK only if permissions are already granted, which
        // doesn't prompt. First-time prompts come from a button (step 6).
        let location = GPTNixDistraction.status(for: .location)
        if GPTNixDistraction.status(for: .bluetooth) == .authorized,
           location == .authorized || location == .whenInUse {
            NixPermissions.request()
        }
        return true
    }

    // UIApplicationDelegate makes this class @MainActor, and the SDK's delegate protocols aren't,
    // so the methods are `nonisolated` (required in Swift 6 mode). They only log here. To touch
    // @MainActor state, hop to main first: see the integration guide, "Swift 6 and @MainActor hosts".

    // Called when the NIX beacon connects or disconnects.
    nonisolated func nixConnectionEvent(_ connected: Bool) {
        log.info("NIX connected: \(connected, privacy: .public)")
    }

    // Connection, screen lock/unlock, and Bluetooth/location problems.
    nonisolated func nixExceptionEvent(_ exception: ExceptionType) {
        let name: String
        switch exception {
        case .nixConnected: name = "nixConnected"
        case .nixDisconnected: name = "nixDisconnected"
        case .screenLocked: name = "screenLocked"
        case .screenUnLocked: name = "screenUnLocked"
        case .bluetoothOff: name = "bluetoothOff"
        case .locationServicesOff: name = "locationServicesOff"
        case .nixPaused: name = "nixPaused"
        case .none: name = "none"
        @unknown default: name = "unknown(\(exception.rawValue))"
        }
        log.info("NIX exception: \(name, privacy: .public)")
    }
}
```

There is no `start()` call. Detection starts once the license is valid, Bluetooth is authorized, location is set to **Always**, and `requestBluetoothPermission` and `requestLocationPermission` have run in this launch. `nix.canDetect()` returns `true` once the license and permissions are in place.

Raw `connectionDelegate` / `exceptionDelegate` callbacks remain useful for logging and advanced hosts. For pickups, in-app time, distraction time, and completed session summaries, prefer the built-in `workSessions` API—do not also feed the same events into a second tracker (double-counting).

## 5. Session tracking (`workSessions`)

Use `GPTNixDistraction.shared().workSessions` (`WorkSessionTracker`) for pickups, in-app time, distraction time, and completed `WorkSessionSummary` records. The tracker is a process-wide singleton owned by the SDK. It is fed automatically from licensed exception/connection events; app lifecycle is observed inside the SDK via `UIApplication` notifications—no `scenePhase` wiring is needed.

Defaults: `countForegroundUseAsDistraction = false`, `persistInProgressSession = true`. Set configuration before monitoring begins; changing values mid-session is undefined. The SDK never uploads—identity (employee, shift) and persistence stay in the host app.

```swift
// File: SessionUploader.swift
import GPTNixDistraction

@MainActor
final class SessionUploader: WorkSessionDelegate {
    // workSessions.delegate is weak: retain this strongly for the life of the app.
    static let shared = SessionUploader()
    private var deliveredSessionIDs = Set<UUID>()

    func workSessionDidEnd(_ summary: WorkSessionSummary) {
        deliverIfNeeded(summary)
    }

    /// Dedupe by session id so a stale `lastSession` flush and a later
    /// delegate callback for the same summary are not uploaded twice.
    func deliverIfNeeded(_ summary: WorkSessionSummary) {
        guard deliveredSessionIDs.insert(summary.id).inserted else { return }
        // Persist or upload: summary.id, startTime, endTime, duration,
        // pickups, inAppTime, distractionTime, longestDistractionStretch,
        // unknownTime, endReason. The SDK never uploads.
    }
}

@MainActor
func attachWorkSessions() {
    let sessions = GPTNixDistraction.shared().workSessions
    sessions.applyConfiguration(
        WorkSessionConfiguration(countForegroundUseAsDistraction: false) // default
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

SwiftUI: observe the tracker and refresh live times on a timer (the computed
`liveDistractionTime` / `liveInAppTime` helpers do not publish on their own):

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

- `countForegroundUseAsDistraction = false` (default): unlocked time in your app is in-app time; unlocked time in the background is distraction. Set `true` to count both as distraction (`inAppTime` is still recorded).
- `persistInProgressSession = true` (default): checkpoints the open session so process death does not lose it.
- Reading `workSessions` after a kill + relaunch syncs once (orphan resumed or new session started). Reading again later does not restart a session after a manual `endSession()`.
- After `attachWorkSessions()`, read `lastSession` once: stale (>12h) recovery runs in tracker init before your delegate exists, so that summary is only in `lastSession` until you forward it.
- `workSessions` is a Swift-only `@MainActor` extension. Objective-C hosts keep using the raw delegates.

## 6. Request permissions

Ask for Bluetooth first, then location. Call this from a button the first time. Calling it again when permissions are already granted doesn't prompt; it only completes the SDK's setup, which is why step 4 calls it on later launches.

```swift
// File: NixPermissions.swift
import GPTNixDistraction
import os

enum NixPermissions {
    static func request() {
        let log = Logger(subsystem: "com.yourcompany.yourapp", category: "NIX")
        GPTNixDistraction.shared().requestBluetoothPermission { bluetooth in
            log.info("NIX Bluetooth authorized: \(bluetooth == .authorized, privacy: .public)")
            GPTNixDistraction.shared().requestLocationPermission { location in
                // Only .authorized (Always) runs in the background. For .whenInUse,
                // .denied or .restricted, iOS won't prompt again: send the user to Settings.
                log.info("NIX location Always: \(location == .authorized, privacy: .public)")
            }
        }
    }
}
```

Completions are called on the main queue. `GPTNixDistraction.status(for:)` reads the current status without prompting.

```swift
// File: ContentView.swift
import SwiftUI
import UIKit

struct ContentView: View {
    var body: some View {
        VStack(spacing: 20) {
            Button("Enable NIX monitoring") {
                NixPermissions.request()
            }
            // Location must be "Always". Denied, restricted, or "While Using"
            // can only be changed in Settings.
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
    }
}
```

Tap **Enable NIX monitoring**, allow Bluetooth, then allow location. If iOS only grants **While Using the App**, open **Settings → your app → Location** and choose **Always**. You don't need to call anything when the user comes back from Settings: the SDK picks up the change.

## 7. Check it works

Run on an iPhone, then open Console.app on your Mac, select the phone, and filter on `subsystem:com.yourcompany.yourapp` or `subsystem:com.gopointtech.GPTNixDistraction`.

At launch you should see these messages:

| Message | Meaning |
|---|---|
| `✅ License valid (evaluation)` or `(production)` | The license key is accepted for this bundle ID. |
| `❌ License invalid: …` | The key is wrong, or it was issued for a different bundle ID. Detection stays off. |
| `⚠️ No license key provided - detection will be disabled` | `licenseKey` wasn't set. |
| `🚫 Detection disabled: …` | Logged when detection is about to start but the license isn't valid. |
| `NIX license valid: true` | Your own log line from step 4. |

Then walk to within about 10 m of a powered NIX beacon. `NIX connected: true` and `NIX exception: nixConnected` are logged when the phone connects. Lock and unlock the phone to see `screenLocked` and `screenUnLocked`.

`NIX exception: locationServicesOff` means location isn't set to **Always**, not only that Location Services is off. It can arrive a few seconds after the user switches to Always. If `GPTNixDistraction.status(for: .location)` is already `.authorized`, ignore it.

`.info` logging is for development. In Release, use `.warning` (the default) or `.error`.

## License key

Email sales@gopointtech.com with your app's bundle ID (for example `com.yourcompany.yourapp`) and whether you need an evaluation or production key. You'll get a token in the format `nixlic_v1.<payload>.<signature>`. A key works only for the bundle ID it was issued for.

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

## Next steps

- **Event times:** implement the optional `nixExceptionEvent(_:occurredAt:)` to get when each event happened. The SDK then calls it instead of `nixExceptionEvent(_:)`. Both methods are delivered on the main queue. A `.nixDisconnected` reported after the app was suspended or relaunched is dated at the loss, so use the date to end a session. See [Delegate Protocols](./integration-guide.md#delegate-protocols).
- **Session tracking:** see [Session tracking (`workSessions`)](#5-session-tracking-worksessions) above and the [Integration guide](./integration-guide.md#worksessions-in-sdk-session-tracking).
- **Permission UI:** `PermissionExplanationView.swift` in the included `NixHello` sample app shows a step-by-step permission screen with Settings handling.
- **Support:** sales@gopointtech.com
