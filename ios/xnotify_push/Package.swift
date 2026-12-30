// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "xnotify_push",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "xnotify-push", targets: ["xnotify_push"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // The address and version are written by release/set-environment.sh. The setup_ios
        // command reads them from here, so keep them as plain text.
        .package(url: "https://github.com/xnotify-org/xnotify-ios-push-staging", exact: "4.3.11"),
    ],
    targets: [
        .target(
            name: "xnotify_push",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "NotificationSDK", package: "xnotify-ios-push-staging"),
            ]
        )
    ]
)
