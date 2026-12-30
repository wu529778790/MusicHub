// Run with "swift scripts/render-brand.swift" from the macOS build directory.
// Renders the brand master SVG into the bitmap assets consumed by the build:
//   assets/Dock-White.png (icns source, via export-icons.swift),
//   assets/MusicHubWindow.png (title bar / About),
//   ../images/index.png (Windows / Linux icon source), ../docs/logo.png (README).
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("assets")
let mark = NSImage(contentsOf: assets.appendingPathComponent("MusicHubMark.svg"))!

func renderPNG(_ size: Int, to url: URL, background: NSColor?, rounded: Bool) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                               bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let cg = context.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: size, height: size))
    if let bg = background {
        bg.setFill()
        cg.fill(CGRect(x: 0, y: 0, width: size, height: size))
    }
    cg.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    if rounded {
        let path = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024),
                                xRadius: 224, yRadius: 224)
        path.addClip()
        path.lineWidth = 6
        NSColor.white.withAlphaComponent(0.14).setStroke()
        path.stroke()
    }
    mark.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url, options: .atomic)
}

// icns 源图：白底整幅（export-icons.swift 负责圆角裁切与阴影）
try renderPNG(1024, to: assets.appendingPathComponent("Dock-White.png"),
              background: .white, rounded: false)
// 标题栏 / 关于：透明底圆角
try renderPNG(128, to: assets.appendingPathComponent("MusicHubWindow.png"),
              background: nil, rounded: true)
// Windows / Linux 图标源图（resource.toml：源图最好 256×256）
try renderPNG(256, to: root.appendingPathComponent("../images/index.png"),
              background: nil, rounded: true)
// README 头图
try renderPNG(512, to: root.appendingPathComponent("../docs/logo.png"),
              background: nil, rounded: true)
