import SwiftUI
import SwiftData
import FormCore

/// The account page, pushed from You: profile, goals, FORM account and your data. Rows with one
/// control act in place; rows with more open a bottom sheet. It does not create a NavigationStack.
struct AccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.modelContext) private var context
    @State private var sheet: AccountSheet?
    @State private var confirmLeaveDemo = false

    enum AccountSheet: String, Identifiable {
        case editProfile, goals, signIn, openAIKey, export, delete
        var id: String { rawValue }
    }

    var body: some View {
        ScreenScroll(funFact: .you) {
            DemoBanner()
        } content: {
            VStack(alignment: .leading, spacing: Space.l) {
                GroupedPanel("Profile") {
                    YouLinkRow(symbol: "person.text.rectangle", title: "Edit profile", value: model.profile?.name) { sheet = .editProfile }
                        .accessibilityIdentifier("profile.edit")
                    YouLinkRow(symbol: "target", title: "Goals and plan", value: goalValue) { sheet = .goals }
                        .accessibilityIdentifier("profile.goals")
                }

                if ai.isConfigured {
                    GroupedPanel("FORM account") {
                        YouLinkRow(symbol: "person.crop.circle.badge.checkmark", title: "Sign in",
                                   value: ai.auth.isSignedIn ? "Signed in" : "Signed out") { sheet = .signIn }
                            .accessibilityIdentifier("profile.signIn")
                    }
                }

                GroupedPanel("Your data") {
                    YouLinkRow(symbol: "square.and.arrow.up", title: "Export your data") { sheet = .export }
                        .accessibilityIdentifier("profile.export")
                    YouLinkRow(symbol: "trash", title: ai.auth.isSignedIn ? "Delete account and data" : "Delete my data",
                               isDestructive: true) { sheet = .delete }
                        .accessibilityIdentifier("profile.deleteAll")
                    // With their own profile, the person turns sample data off in Settings instead.
                    if model.isDemo, model.usesSampleProfile {
                        YouLinkRow(symbol: "arrow.uturn.backward", title: "Leave sample data", showsChevron: false) {
                            confirmLeaveDemo = true
                        }
                        .accessibilityIdentifier("profile.leaveDemo")
                    }
                }
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .sheet(item: $sheet) { item in
            sheetContent(item)
                .formSheetStyle(detents: [.large])
        }
        .confirmationDialog("Leave sample data?", isPresented: $confirmLeaveDemo, titleVisibility: .visible) {
            Button("Leave sample data", role: .destructive) {
                Haptics.warning()
                leaveSampleData()
            }
            .accessibilityIdentifier("profile.leaveDemo.confirm")
            Button("Not now", role: .cancel) { Haptics.tap() }
        } message: {
            Text("The sample logs are removed and you set up your own profile.")
        }
    }

    private var goalValue: String? {
        guard let plan = model.plan, let profile = model.profile,
              let milestone = plan.milestones.first(where: { $0.percent == profile.milestonePercent }) ?? plan.milestones.first
        else { return nil }
        return AccountFormat.weight(milestone.targetKg, metric: profile.prefersMetric)
    }

    @ViewBuilder
    private func sheetContent(_ item: AccountSheet) -> some View {
        switch item {
        case .editProfile:
            if let profile = model.profile {
                NavigationStack { EditProfileSheet(profile: profile) }
            }
        case .goals:
            NavigationStack { GoalsSheet().youDoneButton { sheet = nil } }
        case .openAIKey:
            NavigationStack { OpenAIKeySettingsView().youDoneButton { sheet = nil } }
        case .signIn:
            NavigationStack {
                Group {
                    if ai.auth.isSignedIn {
                        Form {
                            Section {
                                LabeledContent("Status", value: "Signed in")
                                Button("Sign out", role: .destructive) {
                                    Haptics.warning()
                                    Task { await ai.auth.signOut() }
                                }
                                    .accessibilityIdentifier("profile.signOut")
                            } footer: {
                                Text("Signing out keeps your logs on this iPhone.")
                            }
                        }
                    } else {
                        // The sign-in hero fills the sheet with the canvas, so the bar reads on it.
                        CoachSignInView(onUseKey: { sheet = .openAIKey })
                            .canvasNavigationBar()
                    }
                }
                .navigationTitle("FORM account")
                .navigationBarTitleDisplayMode(.inline)
                .youDoneButton { sheet = nil }
                .tint(ai.auth.isSignedIn ? Palette.panelAccent : Palette.onCanvas)
            }
        case .export:
            NavigationStack { DataExportView(host: .live(model: model, context: context)).youDoneButton { sheet = nil } }
        case .delete:
            NavigationStack { AccountDeletionView(host: .live(model: model, context: context)).youDoneButton { sheet = nil } }
        }
    }

    private func leaveSampleData() {
        Store.clearDemo(in: context)
        model.resetEverything()
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(short) (\(build))"
    }
}

extension View {
    /// A Done button in the sheet's toolbar.
    func youDoneButton(_ action: @escaping @MainActor () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    Haptics.press()
                    action()
                }
            }
        }
    }
}

enum AccountFormat {
    static func weight(_ kg: Double, metric: Bool) -> String {
        metric ? "\(Format.number(kg, decimals: 1)) kg" : "\(Format.number(Units.pounds(kilograms: kg))) lb"
    }

    static func height(_ cm: Double, metric: Bool) -> String {
        if metric { return "\(Format.number(cm)) cm" }
        let inches = Int((cm / Units.cmPerInch).rounded())
        return "\(inches / 12) ft \(inches % 12) in"
    }
}

// MARK: - Edit profile

/// Body, food and safety fields, bound to a copy of the profile and saved with `AppModel.update`.
/// Same ranges as onboarding: age 13–110, height 100–250 cm, weight 20–400 kg; anything else is
/// left unknown, never zero.
struct EditProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Profile
    @State private var ageText: String
    @State private var weightText: String
    @State private var nameText: String

    init(profile: Profile) {
        _draft = State(initialValue: profile)
        _nameText = State(initialValue: profile.name ?? "")
        _ageText = State(initialValue: profile.ageYears.map { "\($0)" } ?? "")
        let weight = profile.weightKg.map { profile.prefersMetric ? $0 : Units.pounds(kilograms: $0) }
        _weightText = State(initialValue: weight.map { Format.number($0, decimals: 1) } ?? "")
    }

    private var metric: Bool { draft.prefersMetric }

    /// Typed but out of range: Save waits rather than quietly clearing the old value.
    private var ageInvalid: Bool { !ageText.trimmingCharacters(in: .whitespaces).isEmpty && parsedAge == nil }
    private var weightInvalid: Bool { !weightText.trimmingCharacters(in: .whitespaces).isEmpty && parsedWeightKg == nil }

    private var parsedAge: Int? {
        Int(ageText.filter(\.isNumber)).flatMap { (13...110).contains($0) ? $0 : nil }
    }

    private var parsedWeightKg: Double? {
        let normalized = weightText.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }
        guard let v = Double(normalized), v > 0 else { return nil }
        let kg = metric ? v : Units.kilograms(pounds: v)
        return (20...400).contains(kg) ? kg : nil
    }

    private var heightCm: Binding<Double> {
        Binding(get: { draft.heightCm ?? 170 }, set: { draft.heightCm = min(max($0, 100), 250) })
    }

    private var heightInches: Binding<Int> {
        Binding(get: { Int(((draft.heightCm ?? 170) / Units.cmPerInch).rounded()) },
                set: { draft.heightCm = min(max(Double($0) * Units.cmPerInch, 100), 250) })
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Name") {
                    TextField("Optional", text: $nameText)
                        .textContentType(.givenName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("profile.edit.name")
                }
            } footer: {
                Text("Used in your greeting on Today.")
            }

            Section {
                LabeledContent("Age") {
                    TextField("Years", text: $ageText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("profile.edit.age")
                }
                if metric {
                    Stepper(value: heightCm, in: 100...250, step: 1) {
                        LabeledContent("Height", value: AccountFormat.height(heightCm.wrappedValue, metric: true))
                    }
                    .stepperFeedback(heightCm.wrappedValue)
                } else {
                    Stepper(value: heightInches, in: 40...98) {
                        LabeledContent("Height", value: AccountFormat.height(heightCm.wrappedValue, metric: false))
                    }
                    .stepperFeedback(heightInches.wrappedValue)
                }
                LabeledContent("Weight") {
                    HStack(spacing: Space.xxs) {
                        TextField(metric ? "kg" : "lb", text: $weightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("profile.edit.weight")
                        Text(metric ? "kg" : "lb").foregroundStyle(.secondary)
                    }
                }
                Picker("Energy equation", selection: $draft.sex) {
                    Text("Male").tag(EquationSex.male)
                    Text("Female").tag(EquationSex.female)
                    Text("Skip, show a range").tag(EquationSex.unspecified)
                }
                Picker("Activity", selection: Binding(get: { draft.activity ?? .sedentary }, set: { draft.activity = $0 })) {
                    ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Body")
            } footer: {
                if ageInvalid || weightInvalid {
                    Text(bodyHint)
                        .foregroundStyle(Palette.attention)
                        .accessibilityIdentifier("profile.edit.invalid")
                }
            }

            Section("Food") {
                Picker("Diet", selection: $draft.diet) {
                    ForEach(Profile.Diet.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }

            Section {
                Picker("Exercise clearance", selection: $draft.clearance) {
                    Text("Cleared").tag(ClearanceStatus.cleared)
                    Text("Not yet").tag(ClearanceStatus.notYet)
                    Text("Cleared with limits").tag(ClearanceStatus.restricted)
                }
                Picker("Kidney function", selection: $draft.kidney) {
                    Text("Normal").tag(KidneyStatus.normal)
                    Text("Not sure").tag(KidneyStatus.unknown)
                    Text("Kidney disease").tag(KidneyStatus.impaired)
                }
                if draft.sex == .female {
                    Toggle("Pregnant or breastfeeding", isOn: $draft.isPregnantOrBreastfeeding)
                }
                Toggle("History of disordered eating", isOn: $draft.hasEatingDisorderHistory)
            } header: {
                Text("Safety")
            } footer: {
                Text("These keep your plan safe. They stay on this iPhone unless you share your profile.")
            }
        }
        // Picks and switches: one selection haptic per change.
        .onChange(of: draft.sex) { Haptics.selection() }
        .onChange(of: draft.activity) { Haptics.selection() }
        .onChange(of: draft.diet) { Haptics.selection() }
        .onChange(of: draft.clearance) { Haptics.selection() }
        .onChange(of: draft.kidney) { Haptics.selection() }
        .onChange(of: draft.isPregnantOrBreastfeeding) { Haptics.selection() }
        .onChange(of: draft.hasEatingDisorderHistory) { Haptics.selection() }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    Haptics.tap()
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Haptics.press()
                    save()
                }
                    .disabled(ageInvalid || weightInvalid)
                    .accessibilityIdentifier("profile.edit.save")
            }
        }
    }

    private var bodyHint: String {
        let weightRange = metric ? "20 to 400 kg" : "45 to 881 lb"
        switch (ageInvalid, weightInvalid) {
        case (true, true): return "Age is 13 to 110 and weight \(weightRange)."
        case (true, false): return "Age is 13 to 110."
        default: return "Weight is \(weightRange)."
        }
    }

    private func save() {
        var next = draft
        let name = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        next.name = name.isEmpty ? nil : String(name.prefix(40))
        next.ageYears = parsedAge
        next.weightKg = parsedWeightKg
        if next.sex != .female { next.isPregnantOrBreastfeeding = false }
        model.update { $0 = next }
        dismiss()
    }
}

// MARK: - Goals and plan

private struct GoalsSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            if let plan = model.plan, let profile = model.profile, !plan.milestones.isEmpty {
                Section {
                    Picker("First milestone", selection: Binding(get: { profile.milestonePercent },
                                                                 set: { v in
                                                                     guard v != profile.milestonePercent else { return }
                                                                     Haptics.selection()
                                                                     model.update { $0.milestonePercent = v }
                                                                 })) {
                        ForEach(plan.milestones) { m in
                            Text("\(Format.number(m.percent, decimals: m.percent.rounded() == m.percent ? 0 : 1)) %, \(AccountFormat.weight(m.targetKg, metric: profile.prefersMetric))")
                                .tag(m.percent)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("First milestone")
                } footer: {
                    Text("Never faster than 1 % of body weight a week.")
                }
            }
            if let plan = model.plan {
                Section("How your plan is calculated") {
                    LabeledContent("BMR (Mifflin–St Jeor)", value: plan.bmr.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "–")
                    LabeledContent("Daily energy (× activity)", value: plan.tdee.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "–")
                    LabeledContent("Target range", value: plan.calories.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "–")
                    LabeledContent("Protein", value: plan.protein.map { "\(Format.range($0.lower, $0.upper)) g" } ?? "–")
                }
                if let blocker = plan.blockers.first {
                    Section { Text(blocker.message) }
                }
            } else {
                Section { Text("Finish your profile to see your plan.") }
            }
        }
        .navigationTitle("Goals and plan")
        .navigationBarTitleDisplayMode(.inline)
    }
}
