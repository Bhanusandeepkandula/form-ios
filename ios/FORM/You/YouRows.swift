import SwiftUI
import FormCore

/// A settings row inside a `GroupedPanel`: symbol, title, optional value and a chevron.
/// With no action it is a plain read-only row.
struct YouLinkRow: View {
    @Environment(\.isEnabled) private var isEnabled
    let symbol: String
    let title: String
    /// An iOS Settings style coloured icon.
    var tint: Color? = nil
    var value: String? = nil
    var isDestructive = false
    var showsChevron = true
    let action: (@MainActor () -> Void)?

    var body: some View {
        if let action {
            Button {
                Haptics.tap()
                action()
            } label: { row }
                .buttonStyle(.plain)
        } else {
            row.accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        SettingsRow(symbol: symbol, title: title, tint: tint) {
            HStack(spacing: Space.xs) {
                if let value {
                    Text(value).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                }
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.inkTertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(isDestructive ? Palette.attention : (isEnabled ? Palette.ink : Palette.inkTertiary))
        .contentShape(Rectangle())
    }
}

/// One control, so it changes in place.
struct UnitsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsRow(symbol: "ruler.fill", title: "Units", tint: Color(.systemBlue)) {
            Picker("Units", selection: Binding(get: { model.profile?.prefersMetric ?? true },
                                               set: { metric in
                                                   Haptics.selection()
                                                   model.update { $0.prefersMetric = metric }
                                               })) {
                Text("cm · kg").tag(true)
                Text("ft · lb").tag(false)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Palette.panelAccent)
            .disabled(model.profile == nil)
        }
        .accessibilityIdentifier("profile.units")
    }
}

/// Which tracker Today opens on. "Last viewed" (stored as empty) reopens the last one on screen.
/// The tab the app opens on: Today, Overview, Recipes or You, or wherever you left it.
struct AppLandingRow: View {
    @AppStorage(MainTabView.landingKey) private var landing = ""

    var body: some View {
        SettingsRow(symbol: "house.fill", title: "App opens on", tint: Color(.systemIndigo)) {
            Picker("App opens on", selection: Binding(get: { landing }, set: { value in
                guard value != landing else { return }
                Haptics.selection()
                landing = value
            })) {
                Text("Last tab").tag("")
                ForEach([MainTabView.TabID.today, .overview, .recipes, .you], id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Palette.panelAccent)
        }
        .accessibilityIdentifier("you.appLanding")
    }
}

struct TodayLandingRow: View {
    @AppStorage(TrackerSelection.landingKey) private var landing = ""

    var body: some View {
        SettingsRow(symbol: "figure.walk", title: "Today opens on", tint: Color(.systemTeal)) {
            Picker("Today opens on", selection: Binding(get: { landing }, set: { value in
                guard value != landing else { return }
                Haptics.selection()
                landing = value
            })) {
                Text("Last viewed").tag("")
                ForEach(Tracker.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Palette.panelAccent)
        }
        .accessibilityIdentifier("you.todayLanding")
    }
}

/// Whether widgets can see FORM's data on this install. Widgets read a shared folder (the App
/// Group); a free Apple ID sideload can rename or drop it, and then widgets stay empty. Tapping
/// shows the details to send along.
struct WidgetStatusRow: View {
    @State private var showsDetails = false

    var body: some View {
        let ok = SharedFiles.isGroupAvailable
        Button {
            Haptics.tap()
            showsDetails = true
        } label: {
            SettingsRow(symbol: "square.grid.2x2.fill", title: "Widgets", tint: Color(.systemPurple)) {
                Label(ok ? "Connected" : "Not connected", systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .textStyle(.subheadline)
                    .foregroundStyle(ok ? Palette.success : Palette.attention)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("you.widgetStatus")
        .alert(ok ? "Widgets are connected" : "Widgets can't see FORM's data", isPresented: $showsDetails) {
            Button("OK", role: .cancel) { Haptics.tap() }
        } message: {
            Text(Self.details(ok: ok))
        }
    }

    static func details(ok: Bool) -> String {
        let groups = AppGroup.provisionedGroups()
        let lines = [
            "Group in use: \(AppGroup.identifier)",
            "Groups this install was signed with: \(groups.isEmpty ? "none" : groups.joined(separator: ", "))",
            ok ? "Widgets read today's numbers from here. If one looks empty, remove it and add it again."
               : "The sideload removed the shared folder, so widgets can't read your numbers. Send a screenshot of this.",
        ]
        return lines.joined(separator: "\n\n")
    }
}

/// Sample data on or off, in place. Turning it off asks first, since it removes the sample logs.
struct SampleDataRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.surfaceTone) private var tone
    @State private var confirmOff = false

    var body: some View {
        Toggle(isOn: Binding(get: { model.isDemo }, set: { on in
            Haptics.selection()
            if on { model.setSampleData(true) } else { confirmOff = true }
        })) {
            HStack(spacing: Space.s) {
                IconChip(symbol: "testtube.2", tint: Color(.systemGray))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sample data").textStyle(.body).foregroundStyle(tone.ink)
                    Text("Two months of example data to explore every screen. Your own data is kept and comes back when you turn it off.")
                        .textStyle(.footnote)
                        .foregroundStyle(tone.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Palette.panelAccent)
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
        .accessibilityIdentifier("you.sampleData")
        .alert("Remove sample data?", isPresented: $confirmOff) {
            Button("Remove sample data", role: .destructive) {
                Haptics.warning()
                model.setSampleData(false)
            }
            .accessibilityIdentifier("you.sampleData.confirmOff")
            Button("Keep it on", role: .cancel) { Haptics.tap() }
        } message: {
            Text(model.usesSampleProfile
                 ? "The sample logs are removed and you set up your own profile."
                 : "The sample logs are removed and your own data shows again.")
        }
    }
}

/// Apple Health: connect, the apps and devices that wrote the data FORM reads, and how to
/// change permissions (iOS asks only once).
struct HealthSourcesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var sources: [String]?
    @State private var connecting = false

    var body: some View {
        ScreenScroll(funFact: .you) {
            Text("FORM reads Apple Health and saves only what you log (water, meals, workouts, sleep), if you allow it. Everything stays on this iPhone.")
                .textStyle(.body)
                .foregroundStyle(Palette.onCanvas)
                .fixedSize(horizontal: false, vertical: true)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                GroupedPanel("Connection") {
                    YouLinkRow(symbol: "heart", title: connecting ? "Connecting…" : (model.profile?.healthKitRequested == true ? "Ask again" : "Connect Apple Health"),
                               showsChevron: false) { connect() }
                        .disabled(connecting || model.isDemo)
                        .accessibilityIdentifier("health.connect")
                    YouLinkRow(symbol: "arrow.up.forward.app", title: "Open the Health app", showsChevron: false) {
                        if let url = URL(string: "x-apple-health://") { openURL(url) }
                    }
                    .accessibilityIdentifier("health.openHealth")
                    Text("To change what FORM reads, open Health, tap your picture, then Privacy, Apps, FORM.")
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.vertical, Space.s)
                        .fixedSize(horizontal: false, vertical: true)
                }

                GroupedPanel("Sources") {
                    if model.isDemo {
                        Text("Sample data, no apps connected.").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                            .padding(.vertical, Space.s)
                    } else if let sources {
                        if sources.isEmpty {
                            Text("No apps have shared data with FORM yet.").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                                .padding(.vertical, Space.s)
                        } else {
                            ForEach(sources, id: \.self) { name in
                                YouLinkRow(symbol: "app.connected.to.app.below.fill", title: name, showsChevron: false, action: nil)
                            }
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 52)
                    }
                }
                .accessibilityIdentifier("health.sources")
            }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .task { if !model.isDemo { sources = await HealthConnect.sourceNames() } }
    }

    private func connect() {
        connecting = true
        Task {
            await HealthConnect.authorize()
            model.update { $0.healthKitRequested = true }
            sources = await HealthConnect.sourceNames()
            await model.refreshActivity()
            Haptics.success()
            connecting = false
        }
    }
}
