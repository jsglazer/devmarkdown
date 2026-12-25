// swift-tools-version: 6.2
//
// AppTests — tests for the app target's save and reload code. Not part of the app.
//
// The app is an Xcode target, which `swift test` can't import, so Sources/ holds symlinks to the
// files under test in mdview/mdview/. They are compiled with the app target's settings.
import PackageDescription

let package = Package(
    name: "AppTests",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../MarkdownRenderKit")],
    targets: [
        .target(
            name: "DevMarkdownDocuments", dependencies: ["MarkdownRenderKit"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .swiftLanguageMode(.v5),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        ),
        .testTarget(name: "DevMarkdownDocumentsTests", dependencies: ["DevMarkdownDocuments"]),
    ]
)
