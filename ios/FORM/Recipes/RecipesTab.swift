import SwiftUI

/// The Recipes tab: the recipe library with its own nutrition store. Recipe pages and the log
/// flow open as sheets, so the tab needs no NavigationStack.
struct RecipesTab: View {
    @State private var store = NutritionStore()

    var body: some View {
        RecipeLibraryView()
            .environment(store)
    }
}

/// Search capsule on the canvas. Return (Search) or a scroll ends editing; the clear button
/// empties the query and keeps the keyboard up.
struct RecipeSearchField: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var text: String
    var prompt = "Search recipes"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(tone.ink2)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(tone.ink2))
                .textStyle(.body)
                .foregroundStyle(tone.ink)
                .tint(tone.ink)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { focused = false }
                .accessibilityIdentifier("recipeSearch.field")
            if !text.isEmpty {
                Button {
                    Haptics.tap()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tone.ink2)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("recipeSearch.clear")
                .transition(.opacity)
            } else {
                VoiceInputButton(text: $text)
                    .accessibilityIdentifier("recipeSearch.mic")
            }
        }
        .padding(.leading, Space.m)
        .frame(minHeight: Size.pill + 4)
        .background(Capsule().fill(tone.unselected))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }
}
