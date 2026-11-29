import SwiftUI

extension View {
    /// FORM's bottom sheet: medium and large detents, a visible drag indicator and panel-radius
    /// corners. Apply it to the sheet's root view (inside `.sheet { … }`).
    func formSheet(detents: Set<PresentationDetent> = [.medium, .large]) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.panel)
    }
}
