import SwiftUI
import UIKit

/// A printed halftone-and-grain texture over the coloured canvas (You > Appearance > Paper
/// texture): dots on a 45 degree screen, each a little off size and place so it reads rough, with
/// fine grain between. One small tile is drawn once and repeated, so it costs nothing per frame.
/// Off under Increase Contrast.
struct CanvasTexture: View {
    static let storageKey = "form.appearance.texture"
    @AppStorage(storageKey) private var enabled = true
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if enabled, contrast != .increased {
            Image(uiImage: Self.tile)
                .resizable(resizingMode: .tile)
                .blendMode(.overlay)
                .opacity(0.8)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// 96 pt square. Dots sit at (m·d, n·d) with m + n even: a square grid turned 45 degrees,
    /// which repeats every 2d, so the tile joins without a seam.
    static let tile: UIImage = {
        let d: CGFloat = 3, size: CGFloat = 96
        var rng = SeededRandom(seed: 7)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            let cg = context.cgContext
            let n = Int(size / d)
            for m in 0..<n {
                for k in 0..<n where (m + k) % 2 == 0 {
                    let r = 0.42 + rng.next() * 0.38
                    let x = CGFloat(m) * d + (rng.next() - 0.5) * 0.5
                    let y = CGFloat(k) * d + (rng.next() - 0.5) * 0.5
                    cg.setFillColor(UIColor.black.withAlphaComponent(0.3 + rng.next() * 0.2).cgColor)
                    // Dots at an edge are drawn again on the far side so the tile wraps.
                    for dx in [-size, 0, size] { for dy in [-size, 0, size] {
                        cg.fillEllipse(in: CGRect(x: x + dx - r, y: y + dy - r, width: r * 2, height: r * 2))
                    } }
                }
            }
            // Grain: single specks, light and dark.
            let px = 1 / format.scale
            for _ in 0..<3400 {
                let light = rng.next() < 0.5
                cg.setFillColor((light ? UIColor.white : UIColor.black).withAlphaComponent(0.1 + rng.next() * 0.22).cgColor)
                cg.fill(CGRect(x: rng.next() * size, y: rng.next() * size, width: px * 2, height: px * 2))
            }
        }
    }()
}

/// The same texture every launch.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> CGFloat {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return CGFloat(state % 1_000_000) / 1_000_000
    }
}
