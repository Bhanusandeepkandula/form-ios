import SwiftUI

/// The theme canvas with its soft top-to-bottom gradient (`canvas` to `canvasEnd`, two close
/// tones measured for every on-canvas pair, DESIGN.md §2). The top stop is the flat canvas, so
/// navigation bars and screens that still draw `Palette.canvas` meet it without a seam.
/// Flat under Increase Contrast. Fills the safe area.
///
/// Use as `.background { ThemeCanvasBackground() }` wherever a page draws the canvas.
struct ThemeCanvasBackground: View {
    /// nil follows the current theme.
    var theme: ThemeID? = nil
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let colors = (theme ?? ThemeStore.shared.theme).colors
        Group {
            if contrast == .increased {
                colors.canvas
            } else {
                LinearGradient(colors: [colors.canvas, colors.canvasEnd], startPoint: .top, endPoint: .bottom)
                    .overlay { CanvasTexture() }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
