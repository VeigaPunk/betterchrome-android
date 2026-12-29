// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ShieldCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ShieldCore", targets: ["ShieldCore"])],
    targets: [.target(name: "ShieldCore"), .testTarget(name: "ShieldCoreTests", dependencies: ["ShieldCore"])]
)
