// swift-tools-version: 6.0
// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import PackageDescription

// Only for testing what doesn't need a phone, on any computer with Swift: `swift test`. The app itself is made from project.yml.
let package = Package(
    name: "Yield",
    platforms: [.macOS(.v15), .iOS(.v18)],
    // (What an iPhone seals things with isn't on other computers. This is Apple's own stand-in for it, and not in the app.)
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0")],
    targets: [
        .target(name: "Core", dependencies: [.product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))], path: "Core", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Moves data to and from another Yield, to be tried on a computer: see Tools/Carry/main.swift.
        .executableTarget(name: "carry", dependencies: ["Core"], path: "Tools/Carry", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Fetches songs the way the app does, for a computer at home.
        .executableTarget(name: "probe", dependencies: ["Core"], path: "Tools/Probe", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "Tests", dependencies: ["Core"], path: "Tests", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
