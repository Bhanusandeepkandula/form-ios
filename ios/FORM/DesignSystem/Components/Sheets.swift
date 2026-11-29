import SwiftUI
import UIKit

extension View {
    /// Logging sheets (DESIGN.md §5): detents, a visible drag indicator, 40pt corners, a white
    /// panel background, panel tone and the panel accent tint (never the canvas accent).
    /// Apply it to the sheet's root view (inside `.sheet { … }`).
    func formSheetStyle(detents: Set<PresentationDetent> = [.large]) -> some View {
        sheetChrome(detents: detents, background: Palette.surface)
    }

    /// v3 name for list- and form-based sheets: same chrome on the `elevated` grey, so the white
    /// rows of a `List`/`Form` still read as rows.
    func formSheet(detents: Set<PresentationDetent> = [.large]) -> some View {
        sheetChrome(detents: detents, background: Palette.elevated)
    }

    private func sheetChrome(detents: Set<PresentationDetent>, background: Color) -> some View {
        scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // Section headers keep their sentence case (no uppercase rule).
            .textCase(nil)
            .tone(.panel)
            .tint(Palette.panelAccent)
            .background(background.ignoresSafeArea())
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.sheet)
            .presentationBackground(background)
    }

    /// Keyboard toolbar with "Done" in the panel accent. Apply once per screen with numeric fields.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    Haptics.press()
                    Keyboard.dismiss()
                }
                    .textStyle(.headline)
                    .tint(Palette.panelAccent)
                    .accessibilityIdentifier("keyboard.done")
            }
        }
    }

    /// Keyboard toolbar for several fields in one bar: [previous][next] then Done at the trailing edge.
    /// Pass nil to disable a direction (first or last field).
    func keyboardDoneButton(previous: (@MainActor () -> Void)?, next: (@MainActor () -> Void)?) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button {
                    Haptics.tap()
                    previous?()
                } label: { Image(systemName: "chevron.up") }
                    .disabled(previous == nil)
                    .accessibilityLabel("Previous field")
                    .accessibilityIdentifier("keyboard.previous")
                Button {
                    Haptics.tap()
                    next?()
                } label: { Image(systemName: "chevron.down") }
                    .disabled(next == nil)
                    .accessibilityLabel("Next field")
                    .accessibilityIdentifier("keyboard.next")
                Spacer()
                Button("Done") {
                    Haptics.press()
                    Keyboard.dismiss()
                }
                    .textStyle(.headline)
                    .tint(Palette.panelAccent)
                    .accessibilityIdentifier("keyboard.done")
            }
        }
    }

    /// A tap on empty background ends editing. Buttons, fields and other controls keep their taps.
    func dismissesKeyboardOnTap() -> some View {
        contentShape(Rectangle())
            .onTapGesture { Keyboard.dismiss() }
    }

    /// Centres content with a maximum width so lines stay readable on wide windows.
    func readableWidth(_ max: CGFloat = 680) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}

enum Keyboard {
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
