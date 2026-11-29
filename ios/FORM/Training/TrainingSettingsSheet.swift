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
                    Picker(selection: binding(\.experience)) {
                        ForEach(TrainingExperience.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        SettingLabel(symbol: "figure.strengthtraining.traditional", title: "Experience")
                    }
                    .onChange(of: training.settings.experience) { _, _ in Haptics.selection() }
                    Picker("Where you train", selection: binding(\.environment)) {
                        ForEach(TrainingEnvironment.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: training.settings.environment) { _, _ in Haptics.selection() }
                    .accessibilityIdentifier("training.settings.place")
                    Stepper(value: binding(\.minutesPerSession), in: 15...90, step: 5) {
                        HStack {
                            SettingLabel(symbol: "timer", title: "Per session")
                            Spacer(minLength: Space.xs)
                            Text("\(training.settings.minutesPerSession) min")
                                .textStyle(.headline)
                                .contentTransition(.numericText())
                        }
                    }
                    .stepperFeedback(training.settings.minutesPerSession)
                }

                Section {
                    ForEach(TrainingWeekday.allCases) { day in
                        let days = training.settings.availableDays
                        Toggle(day.title, isOn: Binding(
                            get: { training.settings.availableDays.contains(day) },
                            set: { on in
                                Haptics.selection()
                                training.update { s in
                                    if on { s.availableDays.insert(day) } else { s.availableDays.remove(day) }
                                }
                            }))
                        // No days at all would plan every day, so the last one stays on.
                        .disabled(days.count == 1 && days.contains(day))
                    }
                } header: {
                    Text("Days you can train")
                } footer: {
                    Text("Keep at least one day. Never strength two days in a row.")
                }

                Section {
                    ForEach(InjuryArea.allCases, id: \.self) { area in
                        Toggle(area.title, isOn: Binding(
                            get: { training.settings.injuries.contains(area) },
                            set: { on in
                                Haptics.selection()
                                training.update { s in
                                    if on { s.injuries.insert(area) } else { s.injuries.remove(area) }
                                }
                            }))
                    }
                } header: {
                    Text("Sore or injured areas")
                } footer: {
                    Text("Exercises that load these are swapped. Sharp or lasting pain needs a clinician.")
                }

                Section {
                    Label("Clearance is set in your profile", systemImage: "stethoscope")
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        dismiss()
                    }
                }
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<TrainingSettings, Value>) -> Binding<Value> {
        Binding(get: { training.settings[keyPath: keyPath] },
                set: { value in training.update { $0[keyPath: keyPath] = value } })
    }
}

private struct SettingLabel: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, size: 30)
            Text(title)
        }
    }
}
