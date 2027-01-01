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
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.7.4/GPTNixDistraction-0.7.4.xcframework.zip",
            checksum: "bc9e4a9a9103b411f6a0172c5acb7079dfaa57512770c57770977d22a2e94df2"
        ),
    ]
)
