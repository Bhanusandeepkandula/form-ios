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
                    Section("you") {
                        LabeledContent("age", value: profile.ageYears.map { "\($0)" } ?? "—")
                        LabeledContent("height", value: profile.heightCm.map { "\(Format.number($0, decimals: 1)) cm" } ?? "—")
                        LabeledContent("weight", value: profile.weightKg.map { "\(Format.number($0, decimals: 1)) kg" } ?? "—")
                        Picker("activity", selection: Binding(get: { profile.activity ?? .sedentary },
                                                              set: { v in model.update { $0.activity = v } })) {
                            ForEach(ActivityLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Picker("exercise clearance", selection: Binding(get: { profile.clearance },
                                                                        set: { v in model.update { $0.clearance = v } })) {
                            Text("cleared").tag(ClearanceStatus.cleared)
                            Text("not yet").tag(ClearanceStatus.notYet)
                            Text("cleared with limits").tag(ClearanceStatus.restricted)
                        }
                        Picker("kidney function", selection: Binding(get: { profile.kidney },
                                                                     set: { v in model.update { $0.kidney = v } })) {
                            Text("normal").tag(KidneyStatus.normal)
                            Text("not sure").tag(KidneyStatus.unknown)
                            Text("kidney disease").tag(KidneyStatus.impaired)
                        }
                    }
                    if let plan = model.plan {
                        Section("how your plan is calculated") {
                            LabeledContent("BMR (Mifflin–St Jeor)", value: plan.bmr.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            LabeledContent("daily energy (× activity)", value: plan.tdee.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            LabeledContent("target range", value: plan.calories.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "—")
                            Text("estimates, not measurements. FORM calibrates them against 2–4 weeks of your real intake and weight, and never changes them by more than a small step at a time.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("apple health") {
                    Button("connect or review access") { Task { try? await model.health.requestAuthorization() } }
                    Text("iOS doesn't tell apps whether you allowed reading, so FORM treats \"no data\" and \"not allowed\" the same. change access in Settings › Health › Data Access.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("privacy") {
                    Text("your profile and logs live on this iPhone, excluded from iCloud backup. nothing is sent to an AI service unless you turn on coach sharing.")
                        .font(.footnote)
                }
                Section {
                    if model.isDemo {
                        Button("leave sample data and set up mine") { reset() }
                    }
                    Button("delete all my data", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("profile.deleteAll")
                }
            }
            .navigationTitle("profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("done") { dismiss() } } }
            .confirmationDialog("delete everything?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("delete all data", role: .destructive) { reset(all: true) }
            } message: {
                Text("this removes your profile, meals and weigh-ins from this iPhone. Apple Health data isn't touched.")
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
