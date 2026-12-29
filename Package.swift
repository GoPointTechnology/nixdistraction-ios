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
            url: "https://github.com/GoPointTechnology/nixdistraction-ios/releases/download/0.7.3/GPTNixDistraction-0.7.3.xcframework.zip",
            checksum: "9ee4c729e6f3715c362a8bddab7a06343045bdea22cd13cdee6367adbb61dff4"
        ),
    ]
)
