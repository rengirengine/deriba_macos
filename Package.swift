// swift-tools-version: 6.2
import PackageDescription

// A warning stops the build. The deprecation of a part of macOS stays a
// warning, because an update of Xcode must not stop a release. The two
// features require `any` before a protocol that is used as a type, and the
// import of each module that a file uses. AppStore/Deriba.xcconfig
// has the same settings.
let strictSettings: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .treatWarning("DeprecatedDeclaration", as: .warning),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

// The package builds the app without Xcode: `swift run Deriba`.
// The Xcode project in AppStore/ compiles the same folder into the bundle
// for the Mac App Store.
let package = Package(
    name: "Deriba",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Deriba",
            path: "Sources/Deriba",
            resources: [
                .copy("App/AppIcon.png"),
                .copy("Help/HelpPages.json"),
                .copy("Help/HelpPagesOfAppStore.json"),
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "DeribaTests",
            dependencies: ["Deriba"],
            path: "Tests/DeribaTests",
            // GraphPictureTests finds the pictures in the source folder.
            exclude: ["Pictures"],
            swiftSettings: strictSettings
        ),
    ]
)
