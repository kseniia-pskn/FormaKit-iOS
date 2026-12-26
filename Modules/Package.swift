// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormaKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ShopCore", targets: ["ShopCore"]),
        .library(name: "StoreModel", targets: ["StoreModel"]),
        .library(name: "FormaDesign", targets: ["FormaDesign"])
    ],
    targets: [
        .target(name: "ShopCore", resources: [.process("Resources")]),
        .target(name: "StoreModel", dependencies: ["ShopCore"]),
        .target(name: "FormaDesign", dependencies: ["ShopCore"]),
        .executableTarget(name: "ValidateCatalog", dependencies: ["ShopCore"]),
        .testTarget(name: "ShopCoreTests", dependencies: ["ShopCore"]),
        .testTarget(name: "StoreModelTests", dependencies: ["StoreModel", "ShopCore"])
    ]
)
