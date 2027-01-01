# NixDistraction iOS SDK

GPTNixDistraction **0.7.4** is the NixDistraction iOS SDK. It detects phone distraction around a NIX beacon inside your own iOS app. Requires iOS 16 or later. Usable from Swift and Objective-C.

## Install

In Xcode: **File → Add Package Dependencies…**, enter:

```
https://github.com/GoPointTechnology/nixdistraction-ios
```

Dependency rule: for reproducible evaluation builds, choose **Exact Version** `0.7.4`. **Up to Next Major Version**, starting at `0.7.4`, is optional after evaluation if you prefer automatic minor updates. Add the **GPTNixDistraction** library to your app target.

In a `Package.swift`:

```swift
.package(url: "https://github.com/GoPointTechnology/nixdistraction-ios", from: "0.7.4")
```

## Minimal Swift setup

Set the license key before detection can run. Load it from Info.plist, filled by a gitignored xcconfig. Do not commit the key.

```swift
import Foundation
import GPTNixDistraction

final class EventLogger: NSObject, GPTExceptionDelegate {
    func nixExceptionEvent(_ exception: ExceptionType) {
        print("NIX exception: \(exception)")
    }
}

// Delegates are weak: keep a strong reference for as long as you want callbacks.
let eventLogger = EventLogger()

let nix = GPTNixDistraction.shared()
nix.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
nix.exceptionDelegate = eventLogger

let info = nix.licenseInfo
print("License status: \(info.status)")
```

`exceptionDelegate` is a `GPTExceptionDelegate`. The full launch, permission, and event flow is in the [Quick Start](docs/quick-start.md).

## Sample app

`Examples/NixHello` is a working SwiftUI host. It depends on the package at the repository root.

```bash
cd Examples/NixHello
cp Secrets.xcconfig.example Secrets.xcconfig
```

Put your issued key in `Secrets.xcconfig` as `NIX_LICENSE_KEY`. That file is gitignored. Never commit a license key.

**Bundle ID and signing:** the sample builds as `com.gopointtech.nixhello`, and a license key only works for the bundle ID it was issued for. Either ask for an evaluation key issued for `com.gopointtech.nixhello`, or change the sample to your own ID:

1. Select the **NixHello** project → target **NixHello** → **Signing & Capabilities**.
2. Set **Bundle Identifier** to the bundle ID your evaluation key was issued for (for example `com.yourcompany.yourapp`).
3. Choose your **Team** so Xcode can sign the app for your device (the project uses automatic signing with no team set).
4. Leave the test target as `com.gopointtech.nixhello.tests`; it does not need the license.

Then open `Examples/NixHello/NixHello.xcodeproj`. See [Examples/NixHello/README.md](Examples/NixHello/README.md).

## Documentation

- [Quick Start](docs/quick-start.md)
- [Integration Guide](docs/integration-guide.md)
- [NixHello sample](Examples/NixHello/README.md)
- [App Store Review Template (PDF)](docs/NixDistraction-SDK-App-Store-Review-Template.pdf)
- [License](LICENSE)
- [Third-party licenses](LICENSES.md)

## Evaluation license

Request an evaluation license key at [https://nixdistraction.com/request-access](https://nixdistraction.com/request-access). A key works only for the bundle ID it was issued for.
