// Writes each room's name onto its wallpaper: swift tools/name-wallpapers.swift
import AppKit

let out = NSHomeDirectory() + "/Pictures/Desktops/Named/", size = CGSize(width: 2560, height: 1600)
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
/// Apple's dynamic wallpapers hold a light and a dark picture. The darker one suits the dark theme.
func picture(_ path: String) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil) else { return nil }
    func brightness(_ i: CGImage) -> Int {
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(px[0]) + Int(px[1]) + Int(px[2])
    }
    return (0..<CGImageSourceGetCount(s)).compactMap { CGImageSourceCreateImageAtIndex(s, $0, nil) }.min { brightness($0) < brightness($1) }
}
let home = NSHomeDirectory() + "/Library/Application Support/com.apple.mobileAssetDesktop/Motion Green.heic"
for (name, path) in [("Home", home)] + ["Browse", "Claude", "Build", "Studio"].map({ ($0, "wallpapers/\($0).png") }) {
    guard let img = picture(path) else { print("No picture for", name); continue }
    let g = CGContext(data: nil, width: 2560, height: 1600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let k = max(size.width / Double(img.width), size.height / Double(img.height)), w = Double(img.width) * k, h = Double(img.height) * k
    g.interpolationQuality = .high; g.draw(img, in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
    if name == "Home" {      // a soft shadow in the corner, so the name reads against the bright picture
        let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [CGColor(gray: 0, alpha: 0.82), CGColor(gray: 0, alpha: 0.6), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 0.45, 1])!
        g.saveGState(); g.translateBy(x: 200, y: 60); g.scaleBy(x: 1, y: 0.62)
        g.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 900, options: []); g.restoreGState()
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
    let base = NSFont.systemFont(ofSize: 136, weight: .medium), font = NSFont(descriptor: base.fontDescriptor.withDesign(.serif)!, size: 136)!
    let shade = NSShadow(); shade.shadowColor = .black.withAlphaComponent(0.3); shade.shadowBlurRadius = 14; shade.shadowOffset = NSSize(width: 0, height: -2)
    (name as NSString).draw(at: NSPoint(x: 76, y: 56), withAttributes: [.font: font, .kern: -3.6, .shadow: shade, .foregroundColor: NSColor(srgbRed: 0.96, green: 0.945, blue: 0.91, alpha: 1)])
    try NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: out + name + ".png"))
}
