import SwiftUI

extension View {
    /// FORM's bottom sheet: full height by default, a visible drag indicator, panel-radius corners
    /// and a solid FORM background (never the system's translucent glass or plain black).
    /// Lists and forms inside drop their own grouped background so the FORM colour shows.
    /// Apply it to the sheet's root view (inside `.sheet { … }`).
    func formSheet(detents: Set<PresentationDetent> = [.large]) -> some View {
        scrollContentBackground(.hidden)
            .background(Palette.elevated.ignoresSafeArea())
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.panel)
            .presentationBackground(Palette.elevated)
    }
}
