// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HitherKit",
    platforms: [.iOS(.v17)],
    products: [.library(name: "HitherKit", targets: ["HitherKit"])],
    targets: [.target(name: "HitherKit")]
)
