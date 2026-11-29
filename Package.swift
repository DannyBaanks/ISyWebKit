// swift-tools-version: 6.0
import PackageDescription

// Dos módulos a propósito:
//  - ISyWebKitCore: lógica pura (contrato, parser, política, configuración). Compila y se
//    prueba en Linux con `swift test`.
//  - ISyWebKitApp: capa iOS (WKWebView + SwiftUI), ejecutable. Solo compila con el SDK de
//    iOS (xtool en Linux / Xcode en macOS). En Linux se omite para que `swift test` funcione.
let isIOSBuild = Context.environment["ISY_WEBKIT_IOS"] == "1"

var targets: [Target] = [
    .target(
        name: "ISyWebKitCore",
        path: "Core",
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
]
// xtool exige un único producto *library* con el mismo nombre que `product` en xtool.yml;
// el @main del target produce el ejecutable de la app.
var products: [Product] = isIOSBuild
    ? [.library(name: "ISyWebKit", targets: ["ISyWebKit"])]
    : [.library(name: "ISyWebKitCore", targets: ["ISyWebKitCore"])]

if isIOSBuild {
    targets.append(.target(
        name: "ISyWebKit",
        dependencies: ["ISyWebKitCore"],
        path: "App",
        swiftSettings: [.swiftLanguageMode(.v5)]
    ))
} else {
    targets.append(.testTarget(
        name: "ISyWebKitCoreTests",
        dependencies: ["ISyWebKitCore"],
        path: "Tests/ISyWebKitCoreTests",
        resources: [.copy("Fixtures")],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ))
}

let package = Package(
    name: "ISyWebKit",
    platforms: [.iOS(.v16)],
    products: products,
    targets: targets
)
