// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SpacemarkCore",
    platforms: [.macOS(.v14)],
    products: [
        // Fonts, CSS, options and the editor page: what the app needs. No markdown parser.
        .library(name: "SpacemarkAssets", targets: ["SpacemarkAssets"]),
        // The markdown → HTML renderer for the Space preview (and the CLI).
        .library(name: "SpacemarkCore", targets: ["SpacemarkCore"]),
        .executable(name: "spacemark-render", targets: ["spacemark-render"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.5.0"),
    ],
    targets: [
        .target(name: "SpacemarkAssets", resources: [.copy("Resources")]),
        .target(
            name: "SpacemarkCore",
            dependencies: ["SpacemarkAssets", .product(name: "Markdown", package: "swift-markdown")]
        ),
        // Debug helper: renders a .md file to HTML on stdout, so the styling can be checked in a browser.
        .executableTarget(name: "spacemark-render", dependencies: ["SpacemarkCore"]),
    ]
)
