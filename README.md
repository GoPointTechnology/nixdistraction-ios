# NixDistraction iOS SDK

GPTNixDistraction **0.7.1** is the NixDistraction iOS SDK. It detects phone distraction around a NIX beacon inside your own iOS app. Requires iOS 16 or later. Usable from Swift and Objective-C.

## Install

In Xcode: **File → Add Package Dependencies…**, enter:

```
https://github.com/GoPointTechnology/nixdistraction-ios
```

Dependency rule: **Up to Next Major Version**, starting at `0.7.1`. Add the **GPTNixDistraction** library to your app target.

In a `Package.swift`:

```swift
.package(url: "https://github.com/GoPointTechnology/nixdistraction-ios", from: "0.7.1")
```

## Minimal Swift setup

Set the license key before detection can run. Load it from Info.plist, filled by a gitignored xcconfig. Do not commit the key.

```swift
import GPTNixDistraction

let nix = GPTNixDistraction.shared()
nix.licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
nix.exceptionDelegate = self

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
