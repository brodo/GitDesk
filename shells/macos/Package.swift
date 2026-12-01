// swift-tools-version:6.0
// GitDesk's macOS shell: an AppKit app on the Zig core. The core is built first, with
// `zig build` at the top of the repository; this package links its static library and reads its
// header through the module map of CGitDesk, from where `zig build` installed them: the paths
// GITDESK_CORE_LIBRARY and GITDESK_CORE_INCLUDE name, which build.sh sets, else zig-out.

import Foundation
import PackageDescription

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let library = Context.environment["GITDESK_CORE_LIBRARY"]
    ?? repository.appendingPathComponent("zig-out/lib/libgitdesk.a").path
let include = Context.environment["GITDESK_CORE_INCLUDE"]
    ?? repository.appendingPathComponent("zig-out/include").path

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
            // The folder CGitDesk.h finds gitdesk.h in.
            swiftSettings: [.unsafeFlags(["-Xcc", "-I", "-Xcc", include])],
            // The static library by its path: `-lgitdesk` would pick the dynamic one beside it.
            linkerSettings: [.unsafeFlags([library])]
        ),
    ],
    // Swift 6: the compiler checks the use of the main actor and data races, and fails on either.
    swiftLanguageModes: [.v6]
)
