import SwiftUI
import SwiftData
import Charts
import FormCore

/// Tape measurements and measured body fat, with change since the first measurement.
struct BodyMeasurementsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMeasurement.date) private var sessions: [BodyMeasurement]
    @Query(sort: \WeightLog.date) private var weightLogs: [WeightLog]
    @AppStorage("body.lengthUnit") private var unitRaw = BodyLengthUnit.centimeters.rawValue
    @State private var site: BodySite = .waist
    @State private var showAdd = false

    private var unit: BodyLengthUnit { BodyLengthUnit(rawValue: unitRaw) ?? .centimeters }

    private func points(_ site: BodySite) -> [BodyPoint] {
        sessions.compactMap { s in s.value(for: site).map { BodyPoint(date: s.date, value: $0, provenance: s.provenance) } }
    }

    private var latestWaist: Double? { BodyMath.measured(points(.waist)).last?.value }
    private var waistToHeight: WaistToHeight? { BodyMath.waistToHeight(waistCm: latestWaist, heightCm: model.profile?.heightCm) }
    private var waistChange: BodyChange? { BodyMath.change(points(.waist), site: .waist, calendar: .current) }
    private var siteChange: BodyChange? { BodyMath.change(points(site), site: site, calendar: .current) }

    // MARK: Body model

    private var currentWeights: [WeightLog] { weightLogs.filter { $0.supersededBy == nil } }
    private var startKg: Double? { model.profile?.weightKg ?? currentWeights.first?.kg }

    /// First (start) or latest (now) measured value of a site.
    private func measured(_ site: BodySite, first: Bool) -> Double? {
        let series = BodyMath.measured(points(site))
        return first ? series.first?.value : series.last?.value
    }

    private func modelBody(first: Bool) -> MannequinBody {
        MannequinBody(size: BodySize(heightCm: model.profile?.heightCm,
                                     weightKg: first ? startKg : (currentWeights.last?.kg ?? startKg),
                                     chestCm: measured(.chest, first: first),
                                     waistCm: measured(.waist, first: first),
                                     hipsCm: measured(.hips, first: first)),
                      armCm: measured(.arm, first: first))
    }

    /// Start is the onboarding weight (or first weigh-in) and each site's first measurement.
    private var startBody: MannequinBody? {
        startKg == nil && sessions.isEmpty ? nil : modelBody(first: true)
    }

    private var modelDescription: String {
        guard let latest = measured(site, first: false) else {
            return "Body model. No \(site.title.lowercased()) yet."
        }
        var text = "Body model. \(site.title) \(Format.number(display(latest, site), decimals: 1)) \(symbol(site))"
        if let c = siteChange {
            if c.isWithinNoise {
                text += ", about the same since you started"
            } else {
                text += ", \(c.delta < 0 ? "down" : "up") \(Format.number(abs(display(c.delta, site)), decimals: 1)) \(symbol(site)) since you started"
            }
        }
        return text + "."
    }

    /// Display value: lengths in the chosen unit, body fat in percent.
    private func display(_ value: Double, _ site: BodySite) -> Double { site.isLength ? unit.fromCentimeters(value) : value }
    private func symbol(_ site: BodySite) -> String { site.isLength ? unit.symbol : "%" }

    var body: some View {
        ScreenScroll {
            summary
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                trendPanel
                historyPanel
            }
        }
        .navigationTitle("Measurements")
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    showAdd = true
                } label: { Image(systemName: "plus") }
                    .canvasBarButton()
                    .accessibilityLabel("Add measurements")
                    .accessibilityIdentifier("measurements.add")
            }
        }
        .sheet(isPresented: $showAdd) {
            AddMeasurementSheet(unit: unit, isDemo: model.isDemo)
                .formSheet()
        }
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            Mannequin3DView(start: startBody, current: modelBody(first: false), highlight: site,
                            accessibilityText: modelDescription)
                .frame(maxWidth: .infinity)
                .frame(height: 320)
                .accessibilityIdentifier("measurements.model")
            HStack(alignment: .top, spacing: Space.m) {
                BigStat(label: "Waist", value: latestWaist.map { display($0, .waist) }, decimals: 1, unit: unit.symbol)
                BigStat(label: "Waist to height", value: waistToHeight?.ratio, decimals: 2)
                BigStat(label: "Since you started", value: waistChange.map { display($0.delta, .waist) }, decimals: 1, unit: unit.symbol)
            }
            if waistToHeight != nil {
                Text("Under 0.5 is the healthy range (NICE guidance).").textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            } else if model.profile?.heightCm == nil {
                Text("Add your height in Account to see waist to height.").textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            }
        }
    }

    // MARK: Panels

    private var trendPanel: some View {
        Panel(title: site.title, subtitle: changeSubtitle) {
            FlowLayout {
                ForEach(BodySite.allCases) { s in
                    ChoiceChip(title: s.title, isSelected: s == site) { withAnimation(Motion.tap) { site = s } }
                        .accessibilityIdentifier("measurements.site.\(s.rawValue)")
                }
            }
            let series = BodyMath.measured(points(site))
            ContentStateView(state: series.count < 2 ? .empty : .loaded(series),
                             emptyTitle: series.isEmpty ? "No \(site.title.lowercased()) yet" : "One more starts a line",
                             emptyMessage: site == .bodyFat ? "Add body fat only from a scan, smart scale or calipers."
                                                            : "Measure at the same spot and time of day.") { values in
                MeasurementChart(points: values.map { DatedValue(date: $0.date, value: display($0.value, site)) },
                                 unit: symbol(site))
                    .accessibilityIdentifier("measurements.chart")
            }
        }
    }

    private var changeSubtitle: String? {
        guard let c = siteChange else { return nil }
        if c.isWithinNoise { return "About the same as your first measurement" }
        let amount = Format.number(abs(display(c.delta, site)), decimals: 1)
        let direction = c.delta < 0 ? "down" : "up"
        return "\(amount) \(symbol(site)) \(direction) since \(c.baseline.date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var historyPanel: some View {
        Panel(title: "History") {
            ContentStateView(state: sessions.isEmpty ? .empty : .loaded(Array(sessions.reversed())),
                             emptyTitle: "No measurements yet",
                             emptyMessage: "Tap plus to add your waist. Other sites are optional.") { items in
                VStack(spacing: 0) {
                    ForEach(items) { session in
                        MeasurementRow(session: session, unit: unit) { delete(session) }
                        if session.id != items.last?.id { Divider().overlay(Palette.hairline) }
                    }
                }
            }
            Picker("Units", selection: $unitRaw) {
                Text("cm").tag(BodyLengthUnit.centimeters.rawValue)
                Text("in").tag(BodyLengthUnit.inches.rawValue)
            }
            .pickerStyle(.segmented)
            .onChange(of: unitRaw) { Haptics.selection() }
            .accessibilityIdentifier("measurements.unit")
        }
    }

    private func delete(_ session: BodyMeasurement) {
        withAnimation(Motion.fill) {
            context.delete(session)
            try? context.save()
        }
    }
}

struct MeasurementRow: View {
    @Environment(\.surfaceTone) private var tone
    let session: BodyMeasurement
    let unit: BodyLengthUnit
    let onDelete: @MainActor () -> Void
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.date.formatted(date: .abbreviated, time: .omitted)).textStyle(.headline).foregroundStyle(tone.ink)
                Text(summary).textStyle(.footnote).foregroundStyle(tone.ink2)
                if let method = session.bodyFatMethod, session.bodyFatPercent != nil {
                    Text("Body fat by \(method.title.lowercased())").textStyle(.footnote).foregroundStyle(tone.ink3)
                }
            }
            Spacer()
            ProvenanceTag(provenance: session.provenance)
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
            .accessibilityLabel("Options for \(session.date.formatted(date: .abbreviated, time: .omitted))")
        }
        .padding(.vertical, Space.s)
        .alert("Delete these measurements?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Haptics.warning()
                onDelete()
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("They're removed from this iPhone for good.")
        }
    }

    private var summary: String {
        BodySite.allCases.compactMap { site -> String? in
            guard let v = session.value(for: site) else { return nil }
            let shown = site.isLength ? unit.fromCentimeters(v) : v
            return "\(site.title) \(Format.number(shown, decimals: 1)) \(site.isLength ? unit.symbol : "%")"
        }
        .joined(separator: ", ")
    }
}

struct MeasurementChart: View {
    @Environment(\.surfaceTone) private var tone
    let points: [DatedValue]
    let unit: String
    @State private var selection: Date?

    private var selected: DatedValue? {
        guard let selection else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    private var domain: ClosedRange<Double> {
        let lo = (points.map(\.value).min() ?? 0) - 2, hi = (points.map(\.value).max() ?? 1) + 2
        return lo.rounded(.down)...hi.rounded(.up)
    }

    var body: some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value(unit, p.value))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(tone.accent)
                PointMark(x: .value("Date", p.date), y: .value(unit, p.value))
                    .symbolSize(30)
                    .foregroundStyle(tone.accent)
                    .accessibilityLabel(p.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue("\(Format.number(p.value, decimals: 1)) \(unit), measured")
            }
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(tone.hairline)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(Format.number(s.value, decimals: 1)) \(unit)")
                            .textStyle(.caption)
                            .foregroundStyle(tone.onAccent)
                            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                            .background(Capsule().fill(tone.accent))
                    }
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .trailing) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel()
            }
        }
        .chartXSelection(value: $selection)
        .sensoryFeedback(.selection, trigger: selection)
        .frame(minHeight: 200, maxHeight: 280)
    }
}

/// New measuring session. Every field is optional; at least one is needed.
struct AddMeasurementSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let unit: BodyLengthUnit
    let isDemo: Bool

    @State private var date = Date.now
    @State private var entryUnit: BodyLengthUnit = .centimeters
    @State private var waist = ""
    @State private var chest = ""
    @State private var arm = ""
    @State private var hips = ""
    @State private var bodyFat = ""
    @State private var method: BodyFatMethod = .bioimpedanceScale
    @FocusState private var focus: BodySite?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("When", selection: $date, in: ...Date.now)
                        .onChange(of: date) { Haptics.selection() }
                    // A binding, not onChange: onAppear sets the unit and must stay silent.
                    Picker("Units", selection: Binding(get: { entryUnit }, set: { Haptics.selection(); entryUnit = $0 })) {
                        Text("cm").tag(BodyLengthUnit.centimeters)
                        Text("in").tag(BodyLengthUnit.inches)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    field(.waist, text: $waist)
                    field(.chest, text: $chest)
                    field(.arm, text: $arm)
                    field(.hips, text: $hips)
                } header: {
                    Text("Tape")
                } footer: {
                    Text("Waist at the navel after a normal breath out. Same time of day each time.")
                }
                Section {
                    field(.bodyFat, text: $bodyFat)
                    if !bodyFat.isEmpty {
                        Picker("Measured by", selection: $method) {
                            ForEach(BodyFatMethod.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .onChange(of: method) { Haptics.selection() }
                    }
                } header: {
                    Text("Body fat")
                } footer: {
                    Text("Only if it was measured. FORM doesn't estimate body fat.")
                }
            }
            .keyboardDoneButton(previous: moveFocus(-1), next: moveFocus(1))
            .navigationTitle("Measurements")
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
                    .accessibilityIdentifier("measurements.save")
                }
            }
        }
        .onAppear { entryUnit = unit }
    }

    private func field(_ site: BodySite, text: Binding<String>) -> some View {
        let invalid = !text.wrappedValue.isEmpty && canonical(text.wrappedValue, site) == nil
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(site.title)
                Spacer()
                TextField(site.isLength ? entryUnit.symbol : "%", text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
                    .focused($focus, equals: site)
                    .accessibilityLabel("\(site.title) in \(site.isLength ? (entryUnit == .centimeters ? "centimetres" : "inches") : "percent")")
                    .accessibilityIdentifier("measurements.field.\(site.rawValue)")
            }
            if invalid {
                Text("That looks off. Check the number and unit.").textStyle(.footnote).foregroundStyle(Palette.attention)
            }
        }
    }

    private func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return (try? Double(trimmed, format: .number)) ?? Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private func canonical(_ text: String, _ site: BodySite) -> Double? {
        parse(text).flatMap { BodyMath.canonical($0, site: site, unit: entryUnit) }
    }

    /// The keyboard's previous/next action from the focused field, nil at either end.
    private func moveFocus(_ delta: Int) -> (@MainActor () -> Void)? {
        let order = entries.map { $0.0 }
        guard let focus, let i = order.firstIndex(of: focus), order.indices.contains(i + delta) else { return nil }
        let target = order[i + delta]
        return { self.focus = target }
    }

    private var entries: [(BodySite, String)] { [(.waist, waist), (.chest, chest), (.arm, arm), (.hips, hips), (.bodyFat, bodyFat)] }

    private var canSave: Bool {
        let filled = entries.filter { !$0.1.isEmpty }
        return !filled.isEmpty && filled.allSatisfy { canonical($0.1, $0.0) != nil }
    }

    private func save() {
        let fat = canonical(bodyFat, .bodyFat)
        let session = BodyMeasurement(date: date,
                                      waistCm: canonical(waist, .waist), chestCm: canonical(chest, .chest),
                                      armCm: canonical(arm, .arm), hipsCm: canonical(hips, .hips),
                                      bodyFatPercent: fat, bodyFatMethod: fat == nil ? nil : method,
                                      enteredUnit: entryUnit, provenance: .measured,
                                      source: isDemo ? .demo : .manual, isDemo: isDemo)
        context.insert(session)
        try? context.save()
        dismiss()
    }
}
