import SwiftUI
import SwiftData
import FormCore

struct ProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let profile = model.profile {
                    Section("You") {
                        LabeledContent("Age", value: profile.ageYears.map { "\($0)" } ?? "—")
                        LabeledContent("Height", value: profile.heightCm.map { "\(Format.number($0, decimals: 1)) cm" } ?? "—")
                        LabeledContent("Weight", value: profile.weightKg.map { "\(Format.number($0, decimals: 1)) kg" } ?? "—")
                        Picker("Activity", selection: Binding(get: { profile.activity ?? .sedentary },
                                                              set: { v in model.update { $0.activity = v } })) {
                            ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Picker("Exercise clearance", selection: Binding(get: { profile.clearance },
                                                                        set: { v in model.update { $0.clearance = v } })) {
                            Text("Cleared").tag(ClearanceStatus.cleared)
                            Text("Not yet").tag(ClearanceStatus.notYet)
                            Text("Cleared with limits").tag(ClearanceStatus.restricted)
                        }
                        Picker("Kidney function", selection: Binding(get: { profile.kidney },
                                                                     set: { v in model.update { $0.kidney = v } })) {
                            Text("Normal").tag(KidneyStatus.normal)
                            Text("Not sure").tag(KidneyStatus.unknown)
                            Text("Kidney disease").tag(KidneyStatus.impaired)
                        }
                    }
                    if let plan = model.plan {
                        Section("How your plan is calculated") {
                            LabeledContent("BMR (Mifflin–St Jeor)", value: plan.bmr.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            LabeledContent("Daily energy (× activity)", value: plan.tdee.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            LabeledContent("Target range", value: plan.calories.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            Text("Estimates, tuned with 2–4 weeks of your data.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Apple Health") {
                    Button("Manage Health access") { Task { try? await model.health.requestAuthorization() } }
                    Text("iOS doesn't tell apps whether you allowed reading, so FORM treats \"no data\" and \"not allowed\" the same. Change access in Settings › Health › Data Access.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Reminders") {
                    NavigationLink("Reminders") { NotificationPreferencesView() }
                        .accessibilityIdentifier("profile.reminders")
                }
                Section("Privacy") {
                    NavigationLink("Privacy and AI sharing") { PrivacyCenterView(host: .live(model: model, context: context)) }
                        .accessibilityIdentifier("profile.privacy")
                }
                Section {
                    if model.isDemo {
                        Button("Leave sample data") { reset() }
                    }
                    NavigationLink("Delete account and data") { AccountDeletionView(host: .live(model: model, context: context)) }
                        .foregroundStyle(Palette.attention)
                        .accessibilityIdentifier("profile.deleteAll")
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func reset() {
        Store.clearDemo(in: context)
        dismiss()
        model.resetEverything()
    }
}
