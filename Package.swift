// swift-tools-version: 6.0
import PackageDescription

// Dos módulos a propósito:
//  - ISyWebKitCore: lógica pura (contrato, parser, política, configuración). Compila y se
//    prueba en Linux con `swift test`.
//  - ISyWebKitApp: capa iOS (WKWebView + SwiftUI). Solo compila con el SDK de iOS (xtool/Xcode).
let package = Package(
    name: "ISyWebKit",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "ISyWebKitCore", targets: ["ISyWebKitCore"]),
    ],
    targets: [
        .target(
            name: "ISyWebKitCore",
            path: "Core",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ISyWebKitCoreTests",
            dependencies: ["ISyWebKitCore"],
            path: "Tests/ISyWebKitCoreTests",
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
