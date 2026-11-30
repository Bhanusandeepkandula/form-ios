import SwiftUI
import SwiftData
import Charts
import FormCore

/// Optional health journal: lab values and readings copied from the user's own reports, plus
/// symptoms and observations. Recorded and charted, never interpreted or diagnosed.
struct HealthJournalView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \JournalEntry.date) private var entries: [JournalEntry]
    @State private var showAdd = false

    private var labs: [JournalEntry] { entries.filter { $0.kind == .lab && $0.value != nil } }
    private var symptoms: [JournalEntry] { entries.filter { $0.kind == .symptom }.reversed() }
    private var labKinds: [BodyLabKind] { BodyLabKind.allCases.filter { kind in labs.contains { $0.lab == kind } } }

    private var hasRecentUrgent: Bool {
        let since = Date.now.addingTimeInterval(-7 * 86_400)
        return entries.contains { $0.date >= since && $0.symptom?.isUrgent == true }
    }

    var body: some View {
        ScreenScroll {
            summary
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                if labKinds.isEmpty && symptoms.isEmpty {
                    Panel(title: "Your journal") {
                        ContentStateView<Never, EmptyView>(state: .empty, emptyTitle: "Nothing logged yet",
                                                           emptyMessage: "Tap plus to add a lab result, a reading or how you feel.") { _ in EmptyView() }
                    }
                }
                ForEach(labKinds) { kind in
                    LabPanel(kind: kind, entries: labs.filter { $0.lab == kind }) { delete($0) }
                }
                if !symptoms.isEmpty { symptomsPanel }
            }
        }
        .navigationTitle("Health journal")
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    showAdd = true
                } label: { Image(systemName: "plus") }
                    .canvasBarButton()
                    .accessibilityLabel("Add a journal entry")
                    .accessibilityIdentifier("journal.add")
            }
        }
        .sheet(isPresented: $showAdd) { AddJournalEntrySheet(isDemo: model.isDemo).formSheet() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            Numeral(value: "\(entries.count)", unit: entries.count == 1 ? "entry" : "entries", style: .numeralLarge)
            Text(BodyJournalCopy.notADiagnosis).textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            if hasRecentUrgent {
                Notice(text: BodyJournalCopy.urgentCare, isAttention: true)
                    .accessibilityIdentifier("journal.urgent")
            }
        }
    }

    private var symptomsPanel: some View {
        Panel(title: "Symptoms and observations") {
            VStack(spacing: 0) {
                ForEach(symptoms) { entry in
                    JournalRow(entry: entry) { delete(entry) }
                    if entry.id != symptoms.last?.id { Divider().overlay(Palette.hairline) }
                }
            }
        }
    }

    private func delete(_ entry: JournalEntry) {
        withAnimation(Motion.fill) {
            context.delete(entry)
            try? context.save()
        }
    }
}

/// One lab: latest value, its position against the user's reference range, a chart and history.
struct LabPanel: View {
    let kind: BodyLabKind
    let entries: [JournalEntry]
    let onDelete: @MainActor (JournalEntry) -> Void

    private var latest: JournalEntry? { entries.last }

    /// Entries in the chart unit. Values in a unit FORM can't convert are left out of the chart, not guessed.
    private var chartPoints: [LabChartPoint] {
        guard let target = kind.chartUnit ?? latest?.unit else { return [] }
        return entries.flatMap { e -> [LabChartPoint] in
            guard let v = e.value, let unit = e.unit ?? kind.chartUnit,
                  let primary = BodyLabUnits.convert(v, kind: kind, from: unit, to: target) else { return [] }
            var out = [LabChartPoint(id: "\(e.id)-1", date: e.date, value: primary, series: kind.hasSecondValue ? "Systolic" : kind.title)]
            if kind.hasSecondValue, let d = e.secondValue {
                out.append(LabChartPoint(id: "\(e.id)-2", date: e.date, value: d, series: "Diastolic"))
            }
            return out
        }
    }

    var body: some View {
        Panel(title: latest?.title ?? kind.title, subtitle: subtitle) {
            if let latest, let value = latest.value {
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: valueText(value, second: latest.secondValue), unit: latest.unit, style: .numeralMedium)
                    Spacer()
                    ProvenanceTag(provenance: .measured)
                }
                if let position = latest.referencePosition.text {
                    Text(position).textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
            if chartPoints.count >= 2 {
                LabChart(points: chartPoints, unit: kind.chartUnit ?? latest?.unit ?? "", reference: referenceForChart)
            }
            VStack(spacing: 0) {
                ForEach(entries.reversed()) { entry in
                    JournalRow(entry: entry) { onDelete(entry) }
                    if entry.id != entries.first?.id { Divider().overlay(Palette.hairline) }
                }
            }
        }
    }

    private var subtitle: String? {
        guard let latest else { return nil }
        return "Latest \(latest.date.formatted(date: .abbreviated, time: .omitted))"
    }

    private func valueText(_ value: Double, second: Double?) -> String {
        if kind.hasSecondValue, let second { return "\(Format.number(value))/\(Format.number(second))" }
        return Format.number(value, decimals: kind.decimals)
    }

    /// The latest report's range, drawn only when it is in the chart's unit.
    private var referenceForChart: ValueRange? {
        guard let latest, latest.unit == (kind.chartUnit ?? latest.unit), !kind.hasSecondValue,
              let low = latest.referenceLow, let high = latest.referenceHigh else { return nil }
        return ValueRange(low, high)
    }
}

struct LabChartPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
    let series: String
}

struct LabChart: View {
    @Environment(\.surfaceTone) private var tone
    let points: [LabChartPoint]
    let unit: String
    let reference: ValueRange?

    var body: some View {
        Chart {
            if let reference, let first = points.first?.date, let last = points.last?.date {
                RectangleMark(xStart: .value("Start", first), xEnd: .value("End", last),
                              yStart: .value("Low", reference.lower), yEnd: .value("High", reference.upper))
                    .foregroundStyle(tone.accent.opacity(0.12))
                    .accessibilityLabel("Range from your report")
                    .accessibilityValue("\(Format.number(reference.lower, decimals: 1)) to \(Format.number(reference.upper, decimals: 1)) \(unit)")
            }
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value(unit, p.value))
                    .foregroundStyle(by: .value("Series", p.series))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(x: .value("Date", p.date), y: .value(unit, p.value))
                    .foregroundStyle(by: .value("Series", p.series))
                    .symbolSize(28)
                    .accessibilityLabel("\(p.series), \(p.date.formatted(date: .abbreviated, time: .omitted))")
                    .accessibilityValue("\(Format.number(p.value, decimals: 1)) \(unit)")
            }
        }
        .chartForegroundStyleScale(range: [tone.accent, tone.ink2])
        .chartLegend(Set(points.map(\.series)).count > 1 ? .visible : .hidden)
        .chartYAxis {
            AxisMarks(position: .trailing) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel()
            }
        }
        .frame(minHeight: 160, maxHeight: 220)
    }
}

struct JournalRow: View {
    @Environment(\.surfaceTone) private var tone
    let entry: JournalEntry
    let onDelete: @MainActor () -> Void
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(primary).textStyle(.headline).foregroundStyle(tone.ink)
                Text(secondary).textStyle(.footnote).foregroundStyle(tone.ink2)
                if let note = entry.note, !note.isEmpty {
                    Text(note).textStyle(.footnote).foregroundStyle(tone.ink3).lineLimit(2)
                }
            }
            Spacer()
            Menu {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    Haptics.tap()
                    confirmDelete = true
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Options for \(entry.title)")
        }
        .padding(.vertical, Space.s)
        .alert("Delete this entry?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Haptics.warning()
                onDelete()
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("It's removed from this iPhone for good.")
        }
    }

    private var primary: String {
        switch entry.kind {
        case .lab:
            guard let v = entry.value else { return entry.title }
            let number = entry.lab == .bloodPressure && entry.secondValue != nil
                ? "\(Format.number(v))/\(Format.number(entry.secondValue ?? 0))"
                : Format.number(v, decimals: entry.lab?.decimals ?? 1)
            return "\(number) \(entry.unit ?? "")".trimmingCharacters(in: .whitespaces)
        case .symptom:
            return entry.title
        }
    }

    private var secondary: String {
        var parts = [entry.date.formatted(date: .abbreviated, time: .omitted)]
        if let severity = entry.severity { parts.append("\(severity) of 5") }
        if let source = entry.source, !source.isEmpty { parts.append(source) }
        if entry.kind == .lab, let low = entry.referenceLow, let high = entry.referenceHigh {
            parts.append("Report range \(Format.range(low, high, decimals: entry.lab?.decimals ?? 1))")
        }
        return parts.joined(separator: ", ")
    }
}

struct AddJournalEntrySheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let isDemo: Bool

    @State private var kind: JournalEntry.Kind = .lab
    @State private var date = Date.now
    @State private var lab: BodyLabKind = .hba1c
    @State private var customName = ""
    @State private var unit = "%"
    @State private var customUnit = ""
    @State private var value = ""
    @State private var secondValue = ""
    @State private var low = ""
    @State private var high = ""
    @State private var source = "Lab report"
    @State private var symptom: BodySymptomKind = .hunger
    @State private var severity = 2
    @State private var note = ""

    private let sources = ["Lab report", "Home monitor", "Clinician", "Other"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(JournalEntry.Kind.allCases) { Text($0 == .lab ? "Lab or reading" : "Symptom").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { Haptics.selection() }
                    DatePicker("When", selection: $date, in: ...Date.now)
                        .onChange(of: date) { Haptics.selection() }
                }
                if kind == .lab { labSections } else { symptomSections }
                Section {
                    HStack(alignment: .bottom, spacing: Space.xs) {
                        TextField("Note", text: $note, axis: .vertical)
                            .lineLimit(1...4)
                        VoiceInputButton(text: $note)
                            .accessibilityIdentifier("journal.note.mic")
                    }
                } footer: {
                    Text(BodyJournalCopy.notADiagnosis)
                }
            }
            .keyboardDoneButton()
            .navigationTitle("Journal entry")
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
                    .disabled(!canSave)
                    .accessibilityIdentifier("journal.save")
                }
            }
            .onChange(of: lab) { _, newLab in
                Haptics.selection()
                unit = newLab.units.first ?? ""
            }
        }
    }

    @ViewBuilder private var labSections: some View {
        Section {
            Picker("Test", selection: $lab) {
                ForEach(BodyLabKind.allCases) { Text($0.title).tag($0) }
            }
            if lab == .other {
                TextField("Name", text: $customName)
            }
            numberField(lab.hasSecondValue ? "Systolic" : "Value", text: $value)
            if lab.hasSecondValue {
                numberField("Diastolic", text: $secondValue)
            }
            if lab.units.count > 1 {
                // A binding, not onChange: picking a test also resets the unit and plays once.
                Picker("Unit", selection: Binding(get: { unit }, set: { Haptics.selection(); unit = $0 })) {
                    ForEach(lab.units, id: \.self) { Text($0).tag($0) }
                }
            } else if lab.units.isEmpty {
                TextField("Unit", text: $customUnit)
            } else {
                LabeledContent("Unit", value: lab.units[0])
            }
            Picker("From", selection: $source) {
                ForEach(sources, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: source) { Haptics.selection() }
        } header: {
            Text("Result")
        } footer: {
            Text("Copy the number and unit exactly as they appear on your report.")
        }
        if !lab.hasSecondValue {
            Section {
                numberField("Low", text: $low)
                numberField("High", text: $high)
            } header: {
                Text("Reference range")
            } footer: {
                Text("Optional. Use the range printed on your report, since labs differ.")
            }
        }
    }

    @ViewBuilder private var symptomSections: some View {
        Section {
            Picker("What", selection: $symptom) {
                ForEach(BodySymptomKind.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: symptom) { Haptics.selection() }
            if !symptom.isObservation {
                Stepper("Severity \(severity) of 5", value: $severity, in: 1...5)
                    .stepperFeedback(severity)
            }
        }
        if symptom.isUrgent {
            Section {
                Text(BodyJournalCopy.urgentCare)
                    .foregroundStyle(Palette.attention)
                    .accessibilityIdentifier("journal.urgentNotice")
            }
        }
    }

    private func numberField(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("Value", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 140)
                .accessibilityLabel(title)
        }
    }

    private func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return (try? Double(trimmed, format: .number)) ?? Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private var resolvedUnit: String { lab.units.isEmpty ? customUnit.trimmingCharacters(in: .whitespaces) : unit }

    private var canSave: Bool {
        switch kind {
        case .symptom:
            return true
        case .lab:
            guard parse(value) != nil else { return false }
            if lab.hasSecondValue, parse(secondValue) == nil { return false }
            if lab == .other, customName.trimmingCharacters(in: .whitespaces).isEmpty { return false }
            if !low.isEmpty, parse(low) == nil { return false }
            if !high.isEmpty, parse(high) == nil { return false }
            return true
        }
    }

    private func save() {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry: JournalEntry
        switch kind {
        case .lab:
            entry = JournalEntry(date: date, kind: .lab, lab: lab,
                                 customName: lab == .other ? customName.trimmingCharacters(in: .whitespaces) : nil,
                                 value: parse(value), secondValue: lab.hasSecondValue ? parse(secondValue) : nil,
                                 unit: resolvedUnit.isEmpty ? nil : resolvedUnit,
                                 referenceLow: lab.hasSecondValue ? nil : parse(low),
                                 referenceHigh: lab.hasSecondValue ? nil : parse(high),
                                 source: source, note: trimmedNote.isEmpty ? nil : trimmedNote, isDemo: isDemo)
        case .symptom:
            entry = JournalEntry(date: date, kind: .symptom, symptom: symptom,
                                 severity: symptom.isObservation ? nil : severity,
                                 note: trimmedNote.isEmpty ? nil : trimmedNote, isDemo: isDemo)
        }
        context.insert(entry)
        try? context.save()
        dismiss()
    }
}
