import AppKit
import ImageIO
import UniformTypeIdentifiers

// Compose store artwork from actual screenshots; no screen content is fabricated or retouched.
struct Shot: Decodable { let id: String; let title: String; let subtitle: String; let badge: String }
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let folder = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1], relativeTo: root) : root.appendingPathComponent("release/2.0")
let shots = try JSONDecoder().decode([Shot].self, from: Data(contentsOf: folder.appendingPathComponent("art-direction.json")))
func color(_ hex: UInt32, alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double((hex >> 16) & 255)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255, alpha: alpha)
}
func top(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, canvasHeight: CGFloat) -> NSRect {
    NSRect(x: x, y: canvasHeight-y-h, width: w, height: h)
}
func text(_ value: String, rect: NSRect, size: CGFloat, weight: NSFont.Weight, tint: NSColor, spacing: CGFloat = 0) {
    let style = NSMutableParagraphStyle(); style.lineBreakMode = .byWordWrapping; style.lineSpacing = spacing
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: tint, .paragraphStyle: style]
    let needed = (value as NSString).boundingRect(with: NSSize(width: rect.width, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes).height
    precondition(needed <= rect.height + 2, "Text does not fit: \(value)")
    (value as NSString).draw(in: rect, withAttributes: attributes)
}
func canvas(width: Int, height: Int, draw: (CGFloat, CGFloat) -> Void) -> CGImage {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.imageInterpolation = .high
    draw(CGFloat(width), CGFloat(height))
    NSGraphicsContext.restoreGraphicsState()
    let rgb = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    rgb.setFillColor(CGColor(gray: 1, alpha: 1)); rgb.fill(CGRect(x: 0, y: 0, width: width, height: height))
    rgb.draw(bitmap.cgImage!, in: CGRect(x: 0, y: 0, width: width, height: height))
    return rgb.makeImage()!
}
func write(_ image: CGImage, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination))
}
func background(_ w: CGFloat, _ h: CGFloat) {
    NSGradient(colors: [color(0x040F47), color(0x073A91), color(0x075CDD)])!.draw(in: NSRect(x: 0,y: 0,width: w,height: h), angle: -40)
    for index in 0..<5 {
        let radius = w * (0.38 + CGFloat(index)*0.14)
        let orbit = NSBezierPath(ovalIn: NSRect(x: w*0.95-radius,y: h*0.35-radius,width: radius*2,height: radius*2))
        color(0x00DDEE, alpha: 0.09).setStroke(); orbit.lineWidth = 2; orbit.stroke()
    }
}
func device(_ screenshot: NSImage, rect: NSRect, corner: CGFloat, bezel: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.30); shadow.shadowBlurRadius = 38; shadow.shadowOffset = NSSize(width: 0,height: -12); shadow.set()
    color(0x0D152C).setFill(); NSBezierPath(roundedRect: rect.insetBy(dx: -bezel,dy: -bezel), xRadius: corner+bezel,yRadius: corner+bezel).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: rect,xRadius: corner,yRadius: corner).addClip()
    screenshot.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
}

for format in ["iphone", "ipad"] {
    let pad = format == "ipad"
    let width = pad ? 2064 : 1206, height = pad ? 2752 : 2622
    for shot in shots {
        let path = folder.appendingPathComponent("raw/\(format)/\(shot.id).png")
        guard let screen = NSImage(contentsOf: path) else { print("Missing source: \(path.path)"); continue }
        let image = canvas(width: width, height: height) { w,h in
            background(w,h)
            let margin: CGFloat = pad ? 140 : 84
            text("iNVEST 2.0  /  \(shot.badge)", rect: top(margin, 64, w-margin*2, 52, canvasHeight: h), size: pad ? 38 : 30, weight: .semibold, tint: color(0x00DDEE))
            text(shot.title, rect: top(margin, pad ? 135 : 145, w-margin*2, pad ? 290 : 285, canvasHeight: h), size: pad ? 116 : 106, weight: .bold, tint: .white, spacing: 3)
            text(shot.subtitle, rect: top(margin, pad ? 405 : 430, w-margin*2, 110, canvasHeight: h), size: pad ? 42 : 37, weight: .regular, tint: color(0xE6F3FF), spacing: 4)
            let screenHeight: CGFloat = pad ? 2070 : 1910
            let ratio = screen.size.width/screen.size.height
            let screenWidth = screenHeight*ratio
            let rectangle = top((w-screenWidth)/2, pad ? 585 : 620, screenWidth, screenHeight, canvasHeight: h)
            device(screen, rect: rectangle, corner: pad ? 47 : 85, bezel: pad ? 14 : 12)
            text("Dados de demonstração • telas reais do aplicativo", rect: top(margin,h-51,w-margin*2,28,canvasHeight:h), size: pad ? 23 : 20, weight: .medium, tint: color(0xD5E8FF))
        }
        try write(image,folder.appendingPathComponent("screenshots/\(format)/\(shot.id).png"))
        print("\(format)/\(shot.id).png")
    }
}

if let home = NSImage(contentsOf: folder.appendingPathComponent("raw/iphone/01-patrimonio.png")),
   let portfolio = NSImage(contentsOf: folder.appendingPathComponent("raw/iphone/04-carteira.png")) ?? NSImage(contentsOf: folder.appendingPathComponent("raw/iphone/03-carteira.png")) {
    let image = canvas(width: 5244,height: 2950) { w,h in
        background(w,h)
        text("iNVEST 2.0",rect:top(260,330,2200,140,canvasHeight:h),size:90,weight:.bold,tint:color(0x00DDEE))
        text("Pra Viver\nde Renda",rect:top(260,620,2550,650,canvasHeight:h),size:230,weight:.bold,tint:.white,spacing:12)
        text("Patrimônio, renda passiva e um plano\npara a vida que você quer construir.",rect:top(270,1470,2300,470,canvasHeight:h),size:90,weight:.regular,tint:color(0xE6F3FF),spacing:14)
        text("Telas reais • dados de demonstração",rect:top(270,2400,2100,100,canvasHeight:h),size:52,weight:.medium,tint:color(0xD5E8FF))
        let phoneHeight: CGFloat = 2300, phoneWidth = phoneHeight * home.size.width/home.size.height
        device(portfolio,rect:top(3930,430,phoneWidth,phoneHeight,canvasHeight:h),corner:100,bezel:16)
        device(home,rect:top(2800,200,phoneWidth,phoneHeight,canvasHeight:h),corner:100,bezel:16)
    }
    try write(image,folder.appendingPathComponent("header-5244x2950.png"))
    print("header-5244x2950.png")
}
