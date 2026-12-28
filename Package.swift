// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GPTNixDistraction",
    platforms: [
        .iOS(.v16)
    ],
    products: [
        .library(
            name: "GPTNixDistraction",
            targets: ["GPTNixDistraction"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "GPTNixDistraction",
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.7.1/GPTNixDistraction-0.7.1.xcframework.zip",
            checksum: "87122ca17e66b1bb94402cc78ec98a799d7a42936eac52eb79ffc468915ed471"
        ),
    ]
)
