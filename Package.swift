// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Ejector",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ejectorctl", targets: ["EjectorCLI"]),
        .executable(name: "Ejector", targets: ["Ejector"]),
    ],
    targets: [
        .target(name: "EjectorCore", path: "Sources/EjectorCore"),
        .executableTarget(name: "EjectorCLI", dependencies: ["EjectorCore"], path: "Sources/EjectorCLI"),
        .executableTarget(name: "Ejector", dependencies: ["EjectorCore"], path: "Sources/Ejector"),
        // Command Line Tools 的 swift-driver 不会自动加载 Swift Testing 宏插件，
        // 显式加载它，让 `swift test` 开箱即用（仅本机测试目标，不进入产品）。
        .testTarget(
            name: "EjectorCoreTests",
            dependencies: ["EjectorCore"],
            path: "Tests/EjectorCoreTests",
            swiftSettings: [
                .unsafeFlags([
                    "-load-plugin-library",
                    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib",
                ]),
            ]
        ),
    ]
)
