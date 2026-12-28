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
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.7.0/GPTNixDistraction-0.7.0.xcframework.zip",
            checksum: "a6708c363e8ee8c6f527ea7004370927ca712666dafa150e178ba488861274b9"
        ),
    ]
)
