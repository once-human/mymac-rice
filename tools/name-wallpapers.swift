// Writes each room's name onto its wallpaper: swift tools/name-wallpapers.swift
import AppKit

let out = NSHomeDirectory() + "/Pictures/Desktops/Named/", size = CGSize(width: 2560, height: 1600)
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for name in ["Browse", "Claude", "Build", "Studio"] {
    guard let img = NSImage(contentsOfFile: "wallpapers/\(name).png")?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("No picture for", name); continue }
    let g = CGContext(data: nil, width: 2560, height: 1600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let k = max(size.width / Double(img.width), size.height / Double(img.height)), w = Double(img.width) * k, h = Double(img.height) * k
    g.interpolationQuality = .high; g.draw(img, in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
    let base = NSFont.systemFont(ofSize: 136, weight: .medium), font = NSFont(descriptor: base.fontDescriptor.withDesign(.serif)!, size: 136)!
    let shade = NSShadow(); shade.shadowColor = .black.withAlphaComponent(0.3); shade.shadowBlurRadius = 14; shade.shadowOffset = NSSize(width: 0, height: -2)
    (name as NSString).draw(at: NSPoint(x: 76, y: 56), withAttributes: [.font: font, .kern: -3.6, .shadow: shade, .foregroundColor: NSColor(srgbRed: 0.96, green: 0.945, blue: 0.91, alpha: 1)])
    try NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: out + name + ".png"))
}
