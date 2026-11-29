import SwiftUI
import FormCore

/// An AI recipe before it's saved, on a pastel card: art, name, the per-serving estimate, and
/// ingredients and steps behind a tap. Used by Create with AI and by the coach's recipe card.
struct RecipeDraftCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let draft: RecipeDraft
    var pastel: Pastel = .pistachio
    /// Why it may not suit the person (diet or allergies), shown above the button.
    var conflict: String? = nil
    let actionTitle: LocalizedStringKey
    let isDone: Bool
    var identifier = "recipeDraft"
    let action: @MainActor () -> Void
    @State private var expanded = false

    var body: some View {
        PastelCard(pastel) {
            HStack(alignment: .top, spacing: Space.s) {
                FoodArt(category: FoodArtCategory(rawValue: draft.artKey), size: 64, backdrop: false)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(draft.name).textStyle(.headline)
                    Text([draft.cuisine, draft.mealType.title, "\(draft.cookMinutes) min"].filter { !$0.isEmpty }.joined(separator: " · "))
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !draft.summary.isEmpty { Text(draft.summary).textStyle(.callout) }
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: Format.number(draft.kcal), unit: "kcal a serving", style: .numeralMedium)
                Spacer(minLength: Space.xs)
                ProvenanceTag(provenance: .estimated)
            }
            Text(UserRecipeText.macros(draft.perServing) + " · " + NutritionText.servings(Double(draft.servings)))
                .textStyle(.footnote).foregroundStyle(.secondary)
            Button {
                withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { expanded.toggle() }
            } label: {
                HStack {
                    Text(expanded ? "Hide ingredients and steps" : "Ingredients and steps").textStyle(.headline)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 180 : 0)).accessibilityHidden(true)
                }
                .foregroundStyle(Palette.ink)
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: expanded)
            .accessibilityIdentifier("\(identifier).details")
            if expanded {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    ForEach(Array(draft.ingredients.enumerated()), id: \.offset) { _, item in
                        Label(item.line, systemImage: "circle.fill")
                            .labelStyle(BulletLabelStyle())
                            .textStyle(.callout)
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(Array(draft.steps.enumerated()), id: \.offset) { i, step in
                        Text("\(i + 1). \(step)").textStyle(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .transition(.opacity)
            }
            if let conflict { Label(conflict, systemImage: "exclamationmark.triangle.fill").textStyle(.footnote) }
            PrimaryButton(title: isDone ? "Saved to recipes" : actionTitle, systemImage: isDone ? "checkmark" : "plus",
                          isEnabled: !isDone, action: action)
                .padding(.top, Space.xxs)
                .accessibilityIdentifier("\(identifier).save")
        }
        .accessibilityIdentifier(identifier)
    }
}

/// A small dot before an ingredient line.
private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            configuration.icon.font(.system(size: 5)).accessibilityHidden(true)
            configuration.title
        }
    }
}
