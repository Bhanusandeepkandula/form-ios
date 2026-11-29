import SwiftUI
import SwiftData
import FormCore

struct ProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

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
                            Text("Estimates, not measurements. FORM calibrates them against 2–4 weeks of your real intake and weight, and never changes them by more than a small step at a time.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Apple Health") {
                    Button("Connect or Review Access") { Task { try? await model.health.requestAuthorization() } }
                    Text("iOS doesn't tell apps whether you allowed reading, so FORM treats \"no data\" and \"not allowed\" the same. Change access in Settings › Health › Data Access.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Privacy") {
                    Text("Your profile and logs live on this iPhone, excluded from iCloud backup. nothing is sent to an AI service unless you turn on coach sharing.")
                        .font(.footnote)
                }
                Section {
                    if model.isDemo {
                        Button("Leave Sample Data and Set Up Mine") { reset() }
                    }
                    Button("Delete All My Data", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("profile.deleteAll")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Delete everything?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete All Data", role: .destructive) { reset(all: true) }
            } message: {
                Text("This removes your profile, meals and weigh-ins from this iPhone. Apple Health data isn't touched.")
            }
        }
    }

    private func reset(all: Bool = false) {
        Store.clearDemo(in: context)
        if all {
            try? context.delete(model: WeightLog.self)
            try? context.delete(model: MealLog.self)
            try? context.save()
        }
        dismiss()
        model.resetEverything()
    }
}
