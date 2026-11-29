import SwiftUI
import FormCore

/// Experience, place, days, time and sore areas. Changes rebuild the week right away.
struct TrainingSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let training: TrainingModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Experience", selection: binding(\.experience)) {
                        ForEach(TrainingExperience.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Where you train", selection: binding(\.environment)) {
                        ForEach(TrainingEnvironment.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("training.settings.place")
                    Stepper(value: binding(\.minutesPerSession), in: 15...90, step: 5) {
                        LabeledContent("Time per session", value: "\(training.settings.minutesPerSession) min")
                    }
                }

                Section {
                    ForEach(TrainingWeekday.allCases) { day in
                        Toggle(day.title, isOn: Binding(
                            get: { training.settings.availableDays.contains(day) },
                            set: { on in training.update { s in
                                if on { s.availableDays.insert(day) } else { s.availableDays.remove(day) }
                            } }))
                    }
                } header: {
                    Text("Days you can train")
                } footer: {
                    Text("Strength never lands on two days in a row.")
                }

                Section {
                    ForEach(InjuryArea.allCases, id: \.self) { area in
                        Toggle(area.title, isOn: Binding(
                            get: { training.settings.injuries.contains(area) },
                            set: { on in training.update { s in
                                if on { s.injuries.insert(area) } else { s.injuries.remove(area) }
                            } }))
                    }
                } header: {
                    Text("Sore or injured areas")
                } footer: {
                    Text("Exercises that load these areas are swapped out. Sharp or lasting pain needs a clinician.")
                }

                Section {
                    Text("Exercise clearance is set in your profile.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Training preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<TrainingSettings, Value>) -> Binding<Value> {
        Binding(get: { training.settings[keyPath: keyPath] },
                set: { value in training.update { $0[keyPath: keyPath] = value } })
    }
}
