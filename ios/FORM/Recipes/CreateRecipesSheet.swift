import SwiftUI
import SwiftData
import FormCore

/// Create with AI: the person says what they'd like, picks how many (1 to 5), and gets complete
/// recipes to preview. Each card has its own Add. Photos are opt-in per batch, made after saving,
/// and never hold a recipe back.
struct CreateRecipesSheet: View {
    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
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
    @State private var saves = 0
    @State private var failures = 0
    @State private var allAdded = 0
    @State private var task: Task<Void, Never>?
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
                .padding(.bottom, Space.xxl)
                .readableWidth()
                .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: phase)
            }
            .scrollDismissesKeyboard(.interactively)
            .dismissesKeyboardOnTap()
            .navigationTitle("Create with AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("createRecipes.close")
                }
            }
            .bottomBar { bottomButton }
        }
        .onDisappear { task?.cancel() }
        .sensoryFeedback(.success, trigger: saves)
        .sensoryFeedback(.warning, trigger: failures)
        .sensoryFeedback(.impact(weight: .medium), trigger: allAdded)
    }

    // MARK: Form

    @ViewBuilder
    private var form: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("What would you like to cook?").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            TextField("For example, a quick dal for two", text: $request, axis: .vertical)
                .textStyle(.body)
                .lineLimit(2...4)
                .focused($fieldFocused)
                .padding(Space.m)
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
                    Text("\(count)").textStyle(.headline).monospacedDigit().contentTransition(.numericText())
                        .foregroundStyle(Palette.ink)
                }
                .fixedSize()
                .accessibilityLabel("How many recipes")
                .accessibilityValue("\(count)")
                .accessibilityIdentifier("createRecipes.count")
            }
            .frame(minHeight: Size.choiceRow)
            Toggle(isOn: $makePhotos) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make images").textStyle(.body).foregroundStyle(Palette.ink)
                    Text("An AI photo for each recipe you add. It costs a few cents each and never holds up saving.")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            .tint(Palette.panelAccent)
            .frame(minHeight: Size.choiceRow)
            .accessibilityIdentifier("createRecipes.images")
        }
        .stepperFeedback(count)
        .sensoryFeedback(.selection, trigger: makePhotos)
        Label(profileLine, systemImage: "person.crop.circle").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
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

    private var profileLine: String {
        let allergies = store.allergies(model)
        let a = allergies.isEmpty ? "no allergies listed" : "avoiding " + allergies.sorted().map { $0.title.lowercased() }.joined(separator: ", ")
        return "Uses your profile: \(store.diet(model).title.lowercased()), \(a). Nutrition is an estimate."
    }

    // MARK: Working

    private var working: some View {
        VStack(spacing: Space.m) {
            ProgressView().controlSize(.large).tint(Palette.panelAccent)
            Text(count == 1 ? "Writing your recipe" : "Writing \(count) recipes").textStyle(.headline).foregroundStyle(Palette.ink)
            Text("This takes about half a minute.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("createRecipes.working")
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ batch: RecipeBatch) -> some View {
        if let note = batch.note { Notice(text: note) }
        if batch.dropped > 0 {
            Text(batch.dropped == 1 ? "1 recipe was left out because it didn't fit your profile or our checks."
                                    : "\(batch.dropped) recipes were left out because they didn't fit your profile or our checks.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        if batch.recipes.isEmpty {
            Text("No recipes this time. Try different words.").textStyle(.headline).foregroundStyle(Palette.ink)
        }
        ForEach(Array(batch.recipes.enumerated()), id: \.offset) { i, draft in
            RecipeDraftCard(draft: draft, pastel: Self.pastels[i % Self.pastels.count], actionTitle: "Add to my recipes",
                            isDone: added.contains(i), identifier: "createRecipes.recipe.\(i)") {
                add(draft, index: i, total: batch.recipes.count)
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
        case .results:
            SecondaryButton(title: "Try another idea", systemImage: "arrow.counterclockwise") {
                added = []
                phase = .form
            }
            .accessibilityIdentifier("createRecipes.again")
        }
    }

    private func create() {
        fieldFocused = false
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        let (n, diet, allergies) = (count, store.diet(model), store.allergies(model))
        phase = .working
        added = []
        task?.cancel()
        task = Task {
            do {
                let batch = try await ai.createRecipes(request: text, count: n, diet: diet, allergies: allergies)
                try Task.checkCancellation()
                phase = .results(batch)
                if batch.recipes.isEmpty { failures += 1 }
            } catch is CancellationError {
                phase = .form
            } catch let failure as DirectAIFailure {
                phase = .failed(failure.userMessage)
                failures += 1
            } catch {
                let mapped = APIError.from(error)
                ai.handle(mapped)
                if mapped == .cancelled {
                    phase = .form
                } else {
                    phase = .failed(mapped.userMessage)
                    failures += 1
                }
            }
        }
    }

    private func add(_ draft: RecipeDraft, index: Int, total: Int) {
        guard !added.contains(index) else { return }
        let recipe = RecipeBook.save(draft, source: .ai, isDemo: model.isDemo, context: context)
        added.insert(index)
        saves += 1
        if added.count == total, total > 1 { allAdded += 1 }
        if makePhotos { RecipePhotoMaker.shared.make(for: recipe, ai: ai, context: context) }
    }
}
