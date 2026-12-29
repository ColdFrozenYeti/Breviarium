// swift-tools-version: 6.0
import PackageDescription

// The engine as the Android app uses it (docs/android_plan.md). A package of its own,
// so that work on it triggers neither the oracle audits nor the iOS builds, which watch
// `Packages/BreviariumKit`. The calculations stay in `BreviariumKit`, unchanged.
let package = Package(
    name: "BreviariumAndroid",
    products: [
        // The library inside the Android app.
        .library(name: "BreviariumEngine", type: .dynamic, targets: ["BreviariumJNI", "CBreviariumJNI"]),
        // The same comparison on Linux, whose result the Android app is checked against.
        .executable(name: "OfficeSweep", targets: ["OfficeSweep"]),
    ],
    dependencies: [.package(path: "../BreviariumKit")],
    targets: [
        .target(name: "OfficeBridge", dependencies: [.product(name: "BreviariumKit", package: "BreviariumKit")]),
        .executableTarget(name: "OfficeSweep", dependencies: ["OfficeBridge"]),
        // The functions the C side calls, by plain C types.
        .target(name: "BreviariumJNI", dependencies: ["OfficeBridge"]),
        // The entry points Java looks up; `jni.h` comes from the Android NDK, so off
        // Android this target compiles to nothing.
        // `libandroid`, part of every Android, opens the data file inside the app.
        .target(name: "CBreviariumJNI", linkerSettings: [.linkedLibrary("android", .when(platforms: [.android]))]),
    ]
)
