// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InvestCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "InvestCore", targets: ["InvestCore"]),
               .executable(name: "MarketProbe", targets: ["MarketProbe"]),
               .executable(name: "ImportProbe", targets: ["ImportProbe"])],
    dependencies: [.package(url: "https://github.com/CoreOffice/CoreXLSX.git", exact: "0.14.2"),
                   .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21")],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "InvestCore", dependencies: ["CoreXLSX", "CSQLite", "ZIPFoundation"]),
        .executableTarget(name: "MarketProbe", dependencies: ["InvestCore"], path: "Tools/MarketProbe"),
        .executableTarget(name: "ImportProbe", dependencies: ["InvestCore"], path: "Tools/ImportProbe"),
        .testTarget(name: "InvestCoreTests", dependencies: ["InvestCore", "CSQLite"], resources: [.copy("Fixtures")])
    ]
)
