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
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.7.2/GPTNixDistraction-0.7.2.xcframework.zip",
            checksum: "f09d487669998ec19275d828837a07b19c378ce8f63eb1397da8c54c7ca1c95c"
        ),
    ]
)
