import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Package the refreshed historical identity at the required, opaque App Store size.
// The master is preserved; regenerating assets never replaces it with another design.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appendingPathComponent("Brand/iNVEST-pra-viver-de-renda-icon-master.png")
guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(input, 0, nil) else {
    fatalError("Cannot read the brand master at \(source.path).")
}
guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                              bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Cannot create the opaque App Store bitmap.")
}
context.interpolationQuality = .high
let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fill(canvas)
context.draw(image, in: canvas)
let output = context.makeImage()!
let encoded = NSMutableData()
let encoder = CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(encoder, output, nil)
guard CGImageDestinationFinalize(encoder) else { fatalError("Cannot encode the App Store icon.") }
let data = encoded as Data
let destinations: [URL]
if CommandLine.arguments.count > 1 {
    destinations = [URL(fileURLWithPath: CommandLine.arguments[1])]
} else {
    destinations = [root.appendingPathComponent("iNVEST2/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"),
                    root.appendingPathComponent("iNVEST2/Resources/Assets.xcassets/BrandIcon.imageset/BrandIcon.png")]
}
for destination in destinations {
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: destination, options: .atomic)
    print(destination.path)
}
if CommandLine.arguments.count == 1 {
    let wordmark = root.appendingPathComponent("Brand/iNVEST-wordmark-master.png")
    let destination = root.appendingPathComponent("iNVEST2/Resources/Assets.xcassets/BrandWordmark.imageset/BrandWordmark.png")
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contentsOf: wordmark).write(to: destination, options: .atomic)
    print(destination.path)
}
