import AppKit

// Quick Look thumbnails may composite a white background into the Dock icon.
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
guard let image = NSImage(contentsOf: source),
      let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Unable to render \(source.lastPathComponent)")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
let bounds = NSRect(origin: .zero, size: bitmap.size)
context.cgContext.clear(bounds)
image.draw(in: bounds)
NSGraphicsContext.restoreGraphicsState()

guard bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0,
      bitmap.colorAt(x: 512, y: 512)?.alphaComponent == 1,
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Expected an opaque icon with transparent corners")
}
try png.write(to: destination, options: .atomic)
