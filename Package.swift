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
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.6.1/GPTNixDistraction-0.6.1.xcframework.zip",
            checksum: "1745030f5ca8c07e8c558c654c8942f97a9b42a8e40f207413ed69f80f7b5c03"
        ),
    ]
)
