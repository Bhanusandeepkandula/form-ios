import SwiftUI
import SwiftData
import FormCore

/// Create with AI: the person says what they'd like, picks how many (1 to 5), and gets complete
/// recipes to preview, built around their recipe preferences (shown as chips with Edit) and
/// checked against the hard ones. Each card has its own Add. Photos are opt-in per batch, made
/// after saving, and never hold a recipe back.
struct CreateRecipesSheet: View {
    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Phase: Equatable {
        case form, working, results(RecipeBatch), failed(String)
    }

    @State private var request = ""
    @State private var count = 3
    @State private var makePhotos = false
    @State private var phase: Phase = .form
    @State private var added: Set<Int> = []
    @State private var task: Task<Void, Never>?
    /// The loader plays its finish (sparkle and check) before the results replace it.
    @State private var cookingDone = false
    @State private var confirmAgain = false
    @State private var showPreferences = false
    @FocusState private var fieldFocused: Bool

    private static let pastels: [Pastel] = [.pistachio, .lemon, .sky, .peach, .lilac]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    switch phase {
                    case .form, .failed: form
                    case .working: working
                    case .results(let batch): results(batch)
                    }
                }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.l)
                .readableWidth()
                .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: phase)
            }
            .scrollDismissesKeyboard(.interactively)
            .dismissesKeyboardOnTap()
            .navigationTitle("Create with AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        Haptics.tap()
                        dismiss()
                    }.accessibilityIdentifier("createRecipes.close")
                }
            }
            .bottomBar { bottomButton }
        }
        .onDisappear { task?.cancel() }
        .sheet(isPresented: $showPreferences) {
            NavigationStack { RecipePreferencesView(isSheet: true) }
                .formSheetStyle()
        }
        .alert("Leave these recipes?", isPresented: $confirmAgain) {
            Button("Try another idea", role: .destructive) {
                Haptics.warning()
                startOver()
            }
            .accessibilityIdentifier("createRecipes.again.confirm")
            Button("Keep them", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Recipes you haven't added go away.")
        }
    }

    // MARK: Form

    @ViewBuilder
    private var form: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("What would you like to cook?").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: 0) {
                TextField("For example, a quick dal for two", text: $request, axis: .vertical)
                    .textStyle(.body)
                    .lineLimit(2...4)
                    .focused($fieldFocused)
                    .padding(Space.m)
                VoiceInputButton(text: $request)
                    .padding(.trailing, Space.xxs)
                    .padding(.bottom, Space.xxs)
                    .accessibilityIdentifier("createRecipes.mic")
            }
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
                .onChange(of: request) { _, new in if new.count > 300 { request = String(new.prefix(300)) } }
                .accessibilityIdentifier("createRecipes.request")
        }
        FlowLayout(spacing: Space.xs) {
            ForEach(Array(RecipeDrafting.examples.enumerated()), id: \.offset) { i, example in
                ChoiceChip(title: example, isSelected: request == example) { request = example }
                    .accessibilityIdentifier("createRecipes.example.\(i)")
            }
        }
        GroupedPanel(nil) {
            HStack {
                Text("How many").textStyle(.body).foregroundStyle(Palette.ink)
                Spacer()
                Stepper(value: $count, in: 1...RecipeDrafting.maxCount) {
                    Text("\(count)").textStyle(.body).monospacedDigit().contentTransition(.numericText())
                        .foregroundStyle(Palette.ink)
                }
                .fixedSize()
                .accessibilityLabel("How many recipes")
                .accessibilityValue("\(count)")
                .accessibilityIdentifier("createRecipes.count")
            }
            .frame(minHeight: Size.choiceRow)
            Toggle(isOn: $makePhotos) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Make images").textStyle(.body).foregroundStyle(Palette.ink)
                    Text("An AI photo for each recipe you add. It costs a few cents each and never holds up saving.")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            .tint(Palette.panelAccent)
            .frame(minHeight: Size.choiceRow)
            .onChange(of: makePhotos) { _, _ in Haptics.selection() }
            .accessibilityIdentifier("createRecipes.images")
        }
        .stepperFeedback(count)
        RecipePreferenceChips(preferences: model.recipePreferences) { showPreferences = true }
        Text("Nutrition is an estimate.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        if let problem = ai.recipeAIProblem {
            Notice(text: problem.message, isAttention: true)
            if problem != .offline {
                SecondaryButton(title: "Open Coach", systemImage: "sparkles") {
                    dismiss()
                    PlatformRouter.shared.open(.coach)
                }
                .accessibilityIdentifier("createRecipes.openCoach")
            }
        }
        if case .failed(let message) = phase {
            Notice(text: message, isAttention: true).accessibilityIdentifier("createRecipes.error")
        }
    }

    // MARK: Working

    private var working: some View {
        CookingProgressView(title: count == 1 ? "Cooking up your recipe" : "Cooking up \(count) recipes", isDone: cookingDone)
            .frame(maxWidth: .infinity, minHeight: 280)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("createRecipes.working")
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ batch: RecipeBatch) -> some View {
        if let note = batch.note { Notice(text: note) }
        if !batch.rejected.isEmpty {
            // Never silently: say what was thrown away and why.
            let reasons = Array(Set(batch.rejected)).sorted().prefix(3).joined(separator: " ")
            Notice(text: (batch.rejected.count == 1 ? "1 recipe broke your preferences and was left out. "
                                                    : "\(batch.rejected.count) recipes broke your preferences and were left out. ") + reasons,
                   isAttention: true)
                .accessibilityIdentifier("createRecipes.rejected")
        }
        if batch.dropped > batch.rejected.count {
            let other = batch.dropped - batch.rejected.count
            Text(other == 1 ? "1 recipe was left out because it didn't pass our checks."
                            : "\(other) recipes were left out because they didn't pass our checks.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        if batch.recipes.isEmpty {
            Text("No recipes this time. Try different words.").textStyle(.headline).foregroundStyle(Palette.ink)
        }
        ForEach(Array(batch.recipes.enumerated()), id: \.offset) { i, draft in
            RecipeDraftCard(draft: draft, pastel: Self.pastels[i % Self.pastels.count], actionTitle: "Add to my recipes",
                            isDone: added.contains(i), identifier: "createRecipes.recipe.\(i)") {
                add(draft, index: i)
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
        }
        if makePhotos, !added.isEmpty {
            Label("Photos are on their way. You can close this.", systemImage: "photo")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var bottomButton: some View {
        switch phase {
        case .form, .failed:
            PrimaryButton(title: "Create recipes", systemImage: "sparkles",
                          isEnabled: !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ai.recipeAIProblem == nil) {
                create()
            }
            .accessibilityIdentifier("createRecipes.create")
        case .working:
            SecondaryButton(title: "Cancel") {
                task?.cancel()
                phase = .form
            }
            .accessibilityIdentifier("createRecipes.cancel")
        case .results(let batch):
            SecondaryButton(title: "Try another idea", systemImage: "arrow.counterclockwise") {
                // Recipes not added yet would be lost, so ask first.
                if added.count < batch.recipes.count { confirmAgain = true } else { startOver() }
            }
            .accessibilityIdentifier("createRecipes.again")
        }
    }

    private func startOver() {
        added = []
        phase = .form
    }

    private func create() {
        fieldFocused = false
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        let (n, preferences, protein) = (count, model.recipePreferences, model.plan?.protein)
        phase = .working
        cookingDone = false
        added = []
        task?.cancel()
        task = Task {
            do {
                let batch = try await ai.createRecipes(request: text, count: n, preferences: preferences, planProteinG: protein)
                try Task.checkCancellation()
                // Let the loader's finish play (about 0.9 s) before the results swap in.
                cookingDone = true
                if !reduceMotion {
                    try await Task.sleep(for: .seconds(0.9))
                }
                phase = .results(batch)
                if batch.recipes.isEmpty { Haptics.warning() } else { Haptics.success() }
            } catch is CancellationError {
                phase = .form
            } catch let failure as DirectAIFailure {
                phase = .failed(failure.userMessage)
                Haptics.error()
            } catch let problem as AIServices.RecipeAIProblem {
                // Apple's model couldn't write them and OpenAI isn't allowed right now.
                phase = .failed(problem.message)
                Haptics.error()
            } catch {
                let mapped = APIError.from(error)
                ai.handle(mapped)
                if mapped == .cancelled {
                    phase = .form
                } else {
                    phase = .failed(mapped.userMessage)
                    Haptics.error()
                }
            }
        }
    }

    private func add(_ draft: RecipeDraft, index: Int) {
        guard !added.contains(index) else { return }
        let recipe = RecipeBook.save(draft, source: .ai, isDemo: model.isDemo, context: context)
        added.insert(index)
        Haptics.success()
        if makePhotos { RecipePhotoMaker.shared.make(for: recipe, ai: ai, context: context) }
    }
}
