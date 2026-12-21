// swift-tools-version: 5.9
import PackageDescription

// The app itself is built with NoteTaker.xcodeproj. This package only compiles the parts that
// don't need an iPad (models, storage, sync merging, shape recognition), so they can be tested on
// a Mac with `swift test`.
let package = Package(
    name: "NotingCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "NotingCore",
            path: "NoteTaker",
            exclude: [
                "App",
                "Assets.xcassets",
                "Resources",
                "Services/CloudSyncManager.swift",
                "Services/DocumentStore.swift",
                "Services/PDFExportService.swift",
                "Services/ThemeManager.swift",
                "Utils/FolioTheme.swift",
                "Utils/PencilInteractionManager.swift",
                "Utils/ShapeHoldGestureRecognizer.swift",
                "Views"
            ],
            sources: [
                "Models",
                "Services/LibraryStorage.swift",
                "Services/SyncMerge.swift",
                "Utils/BrandTheme.swift",
                "Utils/PageGeometry.swift",
                "Utils/ShapeSnapper.swift"
            ]
        ),
        .testTarget(name: "NotingCoreTests", dependencies: ["NotingCore"])
    ]
)
