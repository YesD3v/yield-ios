// swift-tools-version: 6.0
// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import PackageDescription

// Only for testing what doesn't need a phone, on any computer with Swift: `swift test`. The app itself is made from project.yml.
let package = Package(
    name: "Yield",
    platforms: [.macOS(.v15), .iOS(.v18)],
    targets: [
        .target(name: "Core", path: "Core", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "Tests", dependencies: ["Core"], path: "Tests", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
