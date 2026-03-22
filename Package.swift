// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KiprimControl",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "KiprimControl", targets: ["KiprimControl"])
    ],
    targets: [
        .executableTarget(
            name: "KiprimControl"
        )
    ]
)
