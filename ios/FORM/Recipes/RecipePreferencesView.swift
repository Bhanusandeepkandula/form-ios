import SwiftUI
import FormCore

extension AppModel {
    /// The person's recipe preferences: the stored ones with the profile's diet, allergies and
    /// cuisines laid over them (onboarding, Account and the coach can change those too).
    var recipePreferences: RecipePreferences {
        guard let p = profile else { return RecipePreferences() }
        return .resolved(stored: p.recipePreferences, dietRaw: p.diet.rawValue, allergyLabels: p.allergies, cuisineLabels: p.cuisines)
    }

    /// Saves diet, allergies and cuisines to the profile fields everything else reads (the
    /// weekly plan, food search, the coach), and the rest beside them.
    func saveRecipePreferences(_ preferences: RecipePreferences) {
        let fields = preferences.profileFields
        update { p in
            p.diet = Profile.Diet(rawValue: fields.dietRaw) ?? p.diet
            p.allergies = fields.allergyLabels
            p.cuisines = fields.cuisineLabels
            p.recipePreferences = preferences
        }
    }

    /// Hard rules beyond diet and allergies (meats never, own allergy words, cuisines to avoid),
    /// or nil when there are none, so plans saved before preferences existed stay as they are.
    var recipeRuleExtras: RecipeHardRules? {
        let rules = recipePreferences.hardRules
        return rules.hasExtras ? rules : nil
    }
}

/// Recipes > Preferences (and You > Settings): what every recipe is built around. Grouped
/// chips, a summary line on top, Save at the bottom. Diet, allergies, meats never, other
/// allergies and cuisines to avoid are hard rules every recipe is checked against; the rest
/// steer Create with AI and the coach. Push it, or present it in a NavigationStack with
/// `isSheet`.
struct RecipePreferencesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isSheet = false
    @State private var prefs = RecipePreferences()
    @State private var loaded = false
    @State private var otherAllergy = ""
    @State private var dislike = ""

    /// Display order: from most to fewest foods allowed.
    private static let diets: [NutritionDiet] = [.nonVegetarian, .pescatarian, .eggetarian, .vegetarian, .vegan, .jain]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text(prefs.summary)
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .accessibilityLabel("Recipes follow \(prefs.summary)")
                    .accessibilityIdentifier("recipePrefs.summary")
                dietSection
                allergySection
                cuisineSection
                cookingSection
                kitchenSection
                goalSection
                dislikeSection
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.l)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .dismissesKeyboardOnTap()
        .background(Palette.surface.ignoresSafeArea())
        .tone(.panel)
        .tint(Palette.panelAccent)
        .navigationTitle("Recipe preferences")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                    .accessibilityIdentifier("recipePrefs.cancel")
                }
            }
        }
        .bottomBar {
            PrimaryButton(title: "Save", systemImage: "checkmark", haptic: false) { save() }
                .accessibilityIdentifier("recipePrefs.save")
        }
        .onAppear {
            guard !loaded else { return }
            prefs = model.recipePreferences
            loaded = true
        }
    }

    // MARK: Sections

    private var dietSection: some View {
        GroupedPanel("Diet") {
            ChipGroup(nil) {
                ForEach(Self.diets, id: \.self) { d in
                    ChoiceChip(title: d.title, isSelected: prefs.diet == d) { prefs.diet = d }
                        .accessibilityIdentifier("recipePrefs.diet.\(d.rawValue)")
                }
            }
            if prefs.allowedMeats.isEmpty {
                Text(prefs.diet == .jain ? "No meat, fish, egg, root vegetables, mushrooms or honey." : "No meat, fish or egg.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.vertical, Space.s)
            } else {
                ChipGroup("Meats you eat") {
                    ForEach(prefs.allowedMeats, id: \.self) { m in
                        ChoiceChip(title: m.title, isSelected: prefs.meatsEaten.contains(m)) {
                            toggle(m, in: \.meatsEaten, clearing: \.meatsNever)
                        }
                        .accessibilityIdentifier("recipePrefs.eat.\(m.rawValue)")
                    }
                }
                ChipGroup("Never cook with") {
                    ForEach(prefs.allowedMeats, id: \.self) { m in
                        ChoiceChip(title: m.title, isSelected: prefs.meatsNever.contains(m)) {
                            toggle(m, in: \.meatsNever, clearing: \.meatsEaten)
                        }
                        .accessibilityLabel("Never \(m.title.lowercased())")
                        .accessibilityIdentifier("recipePrefs.never.\(m.rawValue)")
                    }
                }
            }
        }
    }

    private var allergySection: some View {
        GroupedPanel("Allergies and intolerances") {
            ChipGroup("Never in a recipe") {
                ForEach(FoodAllergen.allCases, id: \.self) { a in
                    ChoiceChip(title: a.title, isSelected: prefs.allergies.contains(a)) {
                        if prefs.allergies.contains(a) { prefs.allergies.remove(a) } else { prefs.allergies.insert(a) }
                    }
                    .accessibilityIdentifier("recipePrefs.allergy.\(a.rawValue)")
                }
            }
            TagField(title: "Other", prompt: "For example, kiwi", text: $otherAllergy, tags: $prefs.otherAllergies,
                     identifier: "recipePrefs.otherAllergy")
        }
    }

    private var cuisineSection: some View {
        GroupedPanel("Cuisines") {
            ChipGroup("Favourites") {
                ForEach(RecipeCuisine.allCases, id: \.self) { c in
                    ChoiceChip(title: c.title, isSelected: prefs.favouriteCuisines.contains(c)) {
                        toggle(c, in: \.favouriteCuisines, clearing: \.avoidCuisines)
                    }
                    .accessibilityIdentifier("recipePrefs.cuisine.\(c.rawValue)")
                }
            }
            ChipGroup("Avoid") {
                ForEach(RecipeCuisine.allCases, id: \.self) { c in
                    ChoiceChip(title: c.title, isSelected: prefs.avoidCuisines.contains(c)) {
                        toggle(c, in: \.avoidCuisines, clearing: \.favouriteCuisines)
                    }
                    .accessibilityLabel("Avoid \(c.title)")
                    .accessibilityIdentifier("recipePrefs.avoid.\(c.rawValue)")
                }
            }
        }
    }

    private var cookingSection: some View {
        GroupedPanel("Cooking") {
            ChipGroup("Spice") {
                ForEach(RecipeSpice.allCases, id: \.self) { s in
                    ChoiceChip(title: s.title, isSelected: prefs.spice == s) { prefs.spice = prefs.spice == s ? nil : s }
                        .accessibilityIdentifier("recipePrefs.spice.\(s.rawValue)")
                }
            }
            ChipGroup("Time per meal") {
                ForEach(RecipeCookTime.allCases, id: \.self) { t in
                    ChoiceChip(title: t.title, isSelected: prefs.cookTime == t) { prefs.cookTime = prefs.cookTime == t ? nil : t }
                        .accessibilityIdentifier("recipePrefs.time.\(t.rawValue)")
                }
            }
            ChipGroup("Skill") {
                ForEach(RecipeSkill.allCases, id: \.self) { s in
                    ChoiceChip(title: s.title, isSelected: prefs.skill == s) { prefs.skill = prefs.skill == s ? nil : s }
                        .accessibilityIdentifier("recipePrefs.skill.\(s.rawValue)")
                }
            }
            HStack {
                Text("Servings").textStyle(.body).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.s)
                Stepper(value: servingsBinding, in: RecipePreferences.servingsRange) {
                    Text(prefs.servings.map(String.init) ?? "Any")
                        .textStyle(.body).monospacedDigit().contentTransition(.numericText())
                        .foregroundStyle(Palette.ink)
                }
                .fixedSize()
                .accessibilityLabel("Servings")
                .accessibilityValue(prefs.servings.map(String.init) ?? "Any")
                .accessibilityIdentifier("recipePrefs.servings")
            }
            .frame(minHeight: Size.choiceRow)
            .stepperFeedback(prefs.servings ?? 0)
        }
    }

    private var kitchenSection: some View {
        GroupedPanel("Kitchen") {
            ChipGroup("Equipment you have") {
                ForEach(RecipeEquipment.allCases, id: \.self) { e in
                    ChoiceChip(title: e.title, isSelected: prefs.equipment.contains(e)) {
                        if prefs.equipment.contains(e) { prefs.equipment.remove(e) } else { prefs.equipment.insert(e) }
                    }
                    .accessibilityIdentifier("recipePrefs.equipment.\(e.rawValue)")
                }
            }
            ChipGroup("Budget") {
                ForEach(RecipeBudget.allCases, id: \.self) { b in
                    ChoiceChip(title: b.title, isSelected: prefs.budget == b) { prefs.budget = prefs.budget == b ? nil : b }
                        .accessibilityLabel("\(b.title) budget")
                        .accessibilityIdentifier("recipePrefs.budget.\(b.rawValue)")
                }
            }
        }
    }

    private var goalSection: some View {
        let planHasProtein = model.plan?.protein != nil
        return GroupedPanel("Goal") {
            ChipGroup(nil) {
                if planHasProtein {
                    ChoiceChip(title: "From my plan", isSelected: prefs.goalFocus == nil) { prefs.goalFocus = nil }
                        .accessibilityIdentifier("recipePrefs.goal.plan")
                }
                ForEach(RecipeGoalFocus.allCases, id: \.self) { g in
                    ChoiceChip(title: g.title, isSelected: prefs.goalFocus == g) {
                        prefs.goalFocus = prefs.goalFocus == g && !planHasProtein ? nil : g
                    }
                    .accessibilityIdentifier("recipePrefs.goal.\(g.rawValue)")
                }
            }
            if planHasProtein, prefs.goalFocus == nil {
                Text("Your plan sets a protein target, so recipes aim high in protein.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.vertical, Space.s)
            }
        }
    }

    private var dislikeSection: some View {
        GroupedPanel("Ingredients you dislike") {
            TagField(title: nil, prompt: "For example, bitter gourd", text: $dislike, tags: $prefs.dislikes,
                     identifier: "recipePrefs.dislike")
        }
    }

    // MARK: Actions

    private var servingsBinding: Binding<Int> {
        Binding(get: { prefs.servings ?? 2 }, set: { prefs.servings = $0 })
    }

    private func toggle<T: Hashable>(_ value: T, in keyPath: WritableKeyPath<RecipePreferences, Set<T>>,
                                     clearing other: WritableKeyPath<RecipePreferences, Set<T>>) {
        if prefs[keyPath: keyPath].contains(value) {
            prefs[keyPath: keyPath].remove(value)
        } else {
            prefs[keyPath: keyPath].insert(value)
            prefs[keyPath: other].remove(value)
        }
    }

    private func save() {
        // Typed but not yet added tags count too.
        prefs.otherAllergies = RecipePreferences.cleanTags(prefs.otherAllergies + RecipePreferences.tags(from: otherAllergy))
        prefs.dislikes = RecipePreferences.cleanTags(prefs.dislikes + RecipePreferences.tags(from: dislike))
        let allowed = Set(prefs.allowedMeats)
        prefs.meatsEaten.formIntersection(allowed)
        prefs.meatsNever.formIntersection(allowed)
        model.saveRecipePreferences(prefs)
        Haptics.success()
        dismiss()
    }
}

/// One row of a `GroupedPanel`: an optional label over wrapping chips.
private struct ChipGroup<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let title {
                Text(title).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    .accessibilityAddTraits(.isHeader)
            }
            FlowLayout(spacing: Space.xs) { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.s)
    }
}

/// Free text as tags: type (or dictate) and Add, or separate several with commas. Each tag is
/// a chip that removes itself.
private struct TagField: View {
    let title: String?
    let prompt: String
    @Binding var text: String
    @Binding var tags: [String]
    let identifier: String
    @FocusState private var focused: Bool

    private var canAdd: Bool { !RecipePreferences.tags(from: text).isEmpty && tags.count < RecipePreferences.maxTags }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let title {
                Text(title).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            HStack(spacing: Space.xs) {
                HStack(spacing: 0) {
                    TextField(prompt, text: $text)
                        .textStyle(.body)
                        .foregroundStyle(Palette.ink)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .padding(.leading, Space.m)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityLabel(title ?? prompt)
                        .accessibilityIdentifier("\(identifier).field")
                    VoiceInputButton(text: $text)
                        .accessibilityIdentifier("\(identifier).mic")
                }
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
                Button("Add") {
                    Haptics.press()
                    add()
                }
                .textStyle(.headline)
                .frame(minWidth: Size.minTouch, minHeight: Size.minTouch)
                .disabled(!canAdd)
                .accessibilityIdentifier("\(identifier).add")
            }
            if !tags.isEmpty {
                FlowLayout(spacing: Space.xs) {
                    ForEach(tags, id: \.self) { tag in
                        RemovableTag(title: tag) { tags.removeAll { $0 == tag } }
                    }
                }
            }
        }
        .padding(.vertical, Space.s)
        .onChange(of: text) { _, new in if new.count > 120 { text = String(new.prefix(120)) } }
    }

    private func add() {
        let new = RecipePreferences.tags(from: text)
        guard !new.isEmpty else { return }
        tags = RecipePreferences.cleanTags(tags + new)
        text = ""
    }
}

private struct RemovableTag: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.warning()
            action()
        } label: {
            HStack(spacing: Space.xs) {
                Text(title).textStyle(.callout)
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(tone.ink)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(tone.well))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title)")
    }
}

/// What the recipes are based on, as one compact row of chips with an Edit link. For the
/// create flow, so the person sees the rules before asking.
struct RecipePreferenceChips: View {
    let preferences: RecipePreferences
    let onEdit: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Based on your preferences").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: Space.s)
                Button("Edit") {
                    Haptics.tap()
                    onEdit()
                }
                .textStyle(.headline)
                .foregroundStyle(Palette.panelAccent)
                .frame(minWidth: Size.minTouch, minHeight: Size.minTouch, alignment: .trailing)
                .accessibilityLabel("Edit recipe preferences")
                .accessibilityIdentifier("createRecipes.editPreferences")
            }
            FlowLayout(spacing: Space.xs) {
                ForEach(preferences.chips, id: \.self) { chip in
                    Text(chip)
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, Space.xxs + 2)
                        .background(Capsule().fill(Palette.elevated))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recipes follow \(preferences.summary)")
        }
        .accessibilityIdentifier("createRecipes.preferences")
    }
}
