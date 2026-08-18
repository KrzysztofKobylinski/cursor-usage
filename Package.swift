// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CursorUsage",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CursorUsage",
            path: "Sources/CursorUsage",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
    ]
)
