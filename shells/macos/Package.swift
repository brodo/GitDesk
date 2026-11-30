// swift-tools-version:5.9
// GitDesk's macOS shell: an AppKit app on the Zig core. The core is built first, with
// `zig build` at the top of the repository; this package links zig-out/lib/libgitdesk.a and
// reads zig-out/include/gitdesk.h through the module map of CGitDesk.

import Foundation
import PackageDescription

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let core = repository.appendingPathComponent("zig-out/lib/libgitdesk.a").path

// The shell is drawn with Liquid Glass, which needs macOS 26 (ADR 0087): the shell and the core
// are built for it, whatever newer system they are built on.
let package = Package(
    name: "GitDesk",
    platforms: [.macOS("26.0")],
    targets: [
        .systemLibrary(name: "CGitDesk"),
        .executableTarget(
            name: "GitDesk",
            dependencies: ["CGitDesk"],
            // The compiler checks the use of the main actor and data races, completely.
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")],
            // The static library by its path: `-lgitdesk` would pick the dynamic one beside it.
            linkerSettings: [.unsafeFlags([core])]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
