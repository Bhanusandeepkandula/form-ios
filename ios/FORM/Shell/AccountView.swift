import SwiftUI
import SwiftData
import FormCore

/// The account page. Push it (NavigationLink or navigationDestination); it does not create its
/// own NavigationStack. Rows with one control act in place; rows with more open a bottom sheet.
struct AccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.modelContext) private var context
    @State private var sheet: AccountSheet?

    enum AccountSheet: String, Identifiable {
        case editProfile, goals, openAIKey, signIn, reminders, privacy, export, delete
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                AccountHeader(onEdit: { sheet = .editProfile })

                AccountGroup(title: "Profile") {
                    AccountRow(symbol: "person.text.rectangle", title: "Edit profile") { sheet = .editProfile }
                        .accessibilityIdentifier("profile.edit")
                    AccountRow(symbol: "target", title: "Goals and plan", value: goalValue) { sheet = .goals }
                        .accessibilityIdentifier("profile.goals")
                    UnitsRow()
                }

                AccountGroup(title: "Account") {
                    AccountRow(symbol: "key.fill", title: "OpenAI API key", value: ai.openAI.maskedKey ?? "Add") {
                        sheet = .openAIKey
                    }
                    .accessibilityIdentifier("profile.openAIKey")
                    if ai.isConfigured {
                        AccountRow(symbol: "person.crop.circle.badge.checkmark", title: "FORM account",
                                   value: ai.auth.isSignedIn ? "Signed in" : "Signed out") { sheet = .signIn }
                            .accessibilityIdentifier("profile.signIn")
                    }
                }

                AccountGroup(title: "App") {
                    AccountRow(symbol: "bell.badge", title: "Reminders") { sheet = .reminders }
                        .accessibilityIdentifier("profile.reminders")
                    AccountRow(symbol: "heart.text.square", tint: Palette.attention, title: "Apple Health access",
                               showsChevron: false) {
                        Task { try? await model.health.requestAuthorization() }
                    }
                    .accessibilityHint("Asks iOS for Apple Health access. Change it later in the Health app.")
                    .accessibilityIdentifier("profile.health")
                }

                AccountGroup(title: "Privacy") {
                    AccountRow(symbol: "hand.raised.fill", title: "Privacy and AI sharing",
                               value: ai.consent.allowsAI ? "On" : "Off") { sheet = .privacy }
                        .accessibilityIdentifier("profile.privacy")
                    AccountRow(symbol: "square.and.arrow.up", title: "Export your data") { sheet = .export }
                        .accessibilityIdentifier("profile.export")
                    AccountRow(symbol: "trash", title: "Delete account and data", isDestructive: true) { sheet = .delete }
                        .accessibilityIdentifier("profile.deleteAll")
                }

                if model.isDemo {
                    AccountGroup(title: "Sample data") {
                        AccountRow(symbol: "arrow.uturn.backward", title: "Leave sample data", showsChevron: false) {
                            leaveSampleData()
                        }
                        .accessibilityIdentifier("profile.leaveDemo")
                    }
                }

                AccountGroup(title: "About") {
                    AccountRow(symbol: "info.circle", title: "Version", value: Self.version, showsChevron: false, action: nil)
                        .accessibilityIdentifier("profile.version")
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl * 2)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .tone(.canvas)
        .background(Palette.canvas)
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(item: $sheet) { item in
            sheetContent(item)
                .formSheet(detents: [.large])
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
            NavigationStack { GoalsSheet().doneButton { sheet = nil } }
        case .openAIKey:
            NavigationStack { OpenAIKeySettingsView().doneButton { sheet = nil } }
        case .signIn:
            NavigationStack {
                Group {
                    if ai.auth.isSignedIn {
                        Form {
                            Section {
                                LabeledContent("Status", value: "Signed in")
                                Button("Sign out", role: .destructive) { Task { await ai.auth.signOut() } }
                                    .accessibilityIdentifier("profile.signOut")
                            } footer: {
                                Text("Signing out keeps your logs on this iPhone.")
                            }
                        }
                    } else {
                        CoachSignInView(onUseKey: { sheet = .openAIKey })
                    }
                }
                .navigationTitle("FORM account")
                .navigationBarTitleDisplayMode(.inline)
                .doneButton { sheet = nil }
            }
        case .reminders:
            NavigationStack { NotificationPreferencesView().doneButton { sheet = nil } }
        case .privacy:
            NavigationStack { PrivacyCenterView(host: .live(model: model, context: context)).doneButton { sheet = nil } }
        case .export:
            NavigationStack { DataExportView(host: .live(model: model, context: context)).doneButton { sheet = nil } }
        case .delete:
            NavigationStack { AccountDeletionView(host: .live(model: model, context: context)).doneButton { sheet = nil } }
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

private extension AccountView.AccountSheet {
    /// Long screens open straight to the large detent.
    var isTall: Bool { [.editProfile, .privacy, .export, .delete].contains(self) }
}

private extension View {
    func doneButton(_ action: @escaping @MainActor () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: action) }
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

// MARK: - Header

private struct AccountHeader: View {
    @Environment(AppModel.self) private var model
    let onEdit: @MainActor () -> Void

    private var summary: String {
        guard let profile = model.profile else { return "Finish your profile to see your plan" }
        guard let plan = model.plan, let calories = plan.calories else {
            return model.plan?.blockers.first?.message ?? "Add age, height and weight to see your plan"
        }
        let milestone = plan.milestones.first { $0.percent == profile.milestonePercent } ?? plan.milestones.first
        let energy = "\(Format.range(calories.lower, calories.upper)) kcal a day"
        guard let milestone else { return energy }
        return "Goal \(AccountFormat.weight(milestone.targetKg, metric: profile.prefersMetric)), \(energy)"
    }

    /// The name from the profile, or "You" until one is set.
    private var displayName: String {
        let name = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "You" : name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: "person.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.volt)
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(Palette.canvasTrack))
                    .overlay(Circle().strokeBorder(Palette.volt.opacity(0.5), lineWidth: 2))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName).textStyle(.title).foregroundStyle(Palette.onCanvas)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary).textStyle(.callout).foregroundStyle(Palette.onCanvas.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("account.summary")
                }
                Spacer(minLength: 0)
            }
            DemoBanner()
            if model.profile != nil {
                Button(action: onEdit) {
                    Label("Edit profile", systemImage: "pencil")
                        .textStyle(.headline)
                        .foregroundStyle(Palette.onVolt)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: Size.minTouch)
                        .background(Capsule().fill(Palette.volt))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("account.editProfile")
            }
        }
    }
}

// MARK: - Groups and rows

/// A titled white group of rows, iOS Settings style.
private struct AccountGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .textStyle(.headline)
                .foregroundStyle(Palette.onCanvas)
                .padding(.leading, Space.xxs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                        if index > 0 {
                            Divider().overlay(Palette.hairline).padding(.leading, 60)
                        }
                        subview
                    }
                }
            }
            .tone(.panel)
            .background(RoundedRectangle(cornerRadius: Radius.well + 8, style: .continuous).fill(Palette.surface))
            .clipShape(RoundedRectangle(cornerRadius: Radius.well + 8, style: .continuous))
        }
    }
}

private struct AccountRow: View {
    let symbol: String
    var tint: Color? = nil
    let title: String
    var value: String? = nil
    var isDestructive = false
    var showsChevron = true
    let action: (@MainActor () -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
        } else {
            label.accessibilityElement(children: .combine)
        }
    }

    private var label: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, tint: isDestructive ? Palette.attention : tint, size: 32)
            Text(title)
                .textStyle(.body)
                .foregroundStyle(isDestructive ? Palette.attention : Palette.ink)
            Spacer(minLength: Space.xs)
            if let value {
                Text(value)
                    .textStyle(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Space.m)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

/// One control, so it changes in place.
private struct UnitsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: "ruler", size: 32)
            Text("Units").textStyle(.body).foregroundStyle(Palette.ink)
            Spacer(minLength: Space.xs)
            Picker("Units", selection: Binding(get: { model.profile?.prefersMetric ?? true },
                                               set: { metric in model.update { $0.prefersMetric = metric } })) {
                Text("cm · kg").tag(true)
                Text("ft · lb").tag(false)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Palette.panelAccent)
            .disabled(model.profile == nil)
        }
        .padding(.leading, Space.m)
        .padding(.trailing, Space.xs)
        .frame(minHeight: 54)
        .accessibilityIdentifier("profile.units")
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

            Section("Body") {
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
                } else {
                    Stepper(value: heightInches, in: 40...98) {
                        LabeledContent("Height", value: AccountFormat.height(heightCm.wrappedValue, metric: false))
                    }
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
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .accessibilityIdentifier("profile.edit.save")
            }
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
                                                                 set: { v in model.update { $0.milestonePercent = v } })) {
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
