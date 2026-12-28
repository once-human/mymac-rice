// Takes screenshots of Mission Control's bar (N-small.png and N-large.png, the top 1680 by 150 points)
// and rubs out the words "Desktop 1" to "Desktop 5", leaving the bar behind them: swift tools/clean-bar.swift <folder>
import AppKit

let from = CommandLine.arguments[1] + "/"
try FileManager.default.createDirectory(atPath: "bar", withIntermediateDirectories: true)
for d in 1...5 { for (kind, middles, y) in [("small", [660.5, 748.5, 838, 928, 1018], 20.0), ("large", [488.0, 664, 840, 1016, 1192], 130.0)] {
    guard let shot = NSImage(contentsOfFile: from + "\(d)-\(kind).png")?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("missing", d, kind); continue }
    let crop = shot.cropping(to: CGRect(x: 800, y: (y - 9) * 2, width: 1760, height: 36))!, w = crop.width, h = crop.height
    let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: crop.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
    let px = g.data!.assumingMemoryBound(to: UInt8.self)
    for m in middles {
        let a = Int((m - 36) * 2) - 800, b = Int((m + 36) * 2) - 800
        // Average a small block beside the word on each side, then blend across.
        for row in 0..<h { for c in 0..<3 {
            func side(_ x: Int) -> Double { var s = 0.0, n = 0.0; for r in max(0, row - 2)...min(h - 1, row + 2) { for k in 0..<4 { s += Double(px[(r * w + x + k) * 4 + c]); n += 1 } }; return s / n }
            let l = side(a - 4), r = side(b)
            for x in a..<b { px[(row * w + x) * 4 + c] = UInt8(min(255, max(0, l + (r - l) * Double(x - a) / Double(b - a) + Double.random(in: 0..<1)))) }
        } }
    }
    try NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: "bar/\(d)-\(kind).png"))
} }
