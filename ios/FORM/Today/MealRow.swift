import SwiftUI
import FormCore

// Meal row and status sheet, kept for FoodTrackerPage (food agent). Delete if it does not use them.

/// A logged or planned meal. Tap a planned meal to log it; tap a logged one to change its status.
/// Long-press or the ellipsis for quick status.
struct MealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var meal: MealLog
    /// Opens the meal's action sheet. When nil the row is not tappable.
    var open: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            Button { open?() } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(meal.status == .planned ? tone.ink3 : tone.accent)
                        .frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).textStyle(.headline).foregroundStyle(tone.ink)
                            .strikethrough(meal.status == .skipped, color: tone.ink3)
                            .lineLimit(2)
                        HStack(spacing: Space.xs) {
                            Text("\(Format.number(meal.kcal)) kcal, \(Format.number(meal.proteinG)) g")
                                .textStyle(.footnote).foregroundStyle(tone.ink2)
                            if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(open == nil)
            .accessibilityHint(open == nil ? "" : (meal.status == .planned ? "Log it" : "Change status"))
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change \(meal.name)")
        }
        .padding(.vertical, Space.xxs)
        .opacity(meal.status == .skipped ? 0.55 : 1)
        .contextMenu { actions }
        .sensoryFeedback(.success, trigger: meal.statusRaw) { _, new in new == MealEntry.Status.eaten.rawValue }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Ate it", systemImage: "checkmark") { set(.eaten) }
        Button("Skipped", systemImage: "forward") { set(.skipped) }
        Button("Back to planned", systemImage: "calendar") { set(.planned) }
    }

    private var symbol: String {
        switch meal.status {
        case .planned: "circle.dashed"
        case .eaten, .replaced, .partial: "checkmark.circle.fill"
        case .skipped: "forward.circle"
        }
    }

    private func set(_ status: MealEntry.Status) {
        withAnimation(Motion.fill) { meal.status = status }
    }
}

/// Status, numbers and actions for one meal, as a bottom sheet.
struct MealActionSheet: View {
    @Bindable var meal: MealLog
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .top, spacing: Space.l) {
                        BigStat(label: "Energy", value: meal.kcal, unit: "kcal", provenance: meal.isEstimate ? .estimated : .measured)
                        BigStat(label: "Protein", value: meal.proteinG, unit: "g", provenance: meal.isEstimate ? .estimated : .measured)
                    }
                    VStack(spacing: Space.xs) {
                        status("Ate it", .eaten)
                        status("Skipped", .skipped)
                        status("Planned", .planned)
                    }
                }
                .padding(Space.gutter)
            }
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sensoryFeedback(.selection, trigger: meal.statusRaw)
    }

    private func status(_ title: String, _ value: MealEntry.Status) -> some View {
        let selected = meal.status == value || (value == .eaten && [.partial, .replaced].contains(meal.status))
        return ChoiceRow(title: title, isSelected: selected) {
            withAnimation(Motion.fill) { meal.status = value }
        }
        .accessibilityIdentifier("meal.status.\(value.rawValue)")
    }
}
