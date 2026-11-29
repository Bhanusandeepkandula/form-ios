import SwiftUI

/// Full-screen ask shown by the Coach tab and food scanning before anything goes to AI.
/// Nothing is pre-selected; the user turns on each kind of data themselves.
struct AIConsentView: View {
    @Environment(AIServices.self) private var ai
    var purpose: Purpose = .coach

    enum Purpose { case coach, scan }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                DemoBanner()
                Text(purpose == .coach ? "Before the coach starts" : "Before you scan food")
                    .textStyle(.title)
                    .foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                Text(ai.route == .direct
                     ? "Coach replies and photo estimates are written by OpenAI. This iPhone sends only what you allow, with your key."
                     : "Coach replies and photo estimates are written by OpenAI. FORM's server passes on only what you allow.")
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.onCanvasSecondary)
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                Panel(title: "Always sent while it's on") {
                    Text("What you type to the coach and the food photos you scan.")
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.ink)
                }
                Panel(title: "Choose what else to share", subtitle: "Each one stays off unless you turn it on.") {
                    VStack(spacing: 0) {
                        ForEach(Array(AIConsent.Category.allCases.enumerated()), id: \.element) { index, category in
                            if index > 0 { Divider().overlay(Palette.hairline) }
                            ConsentToggleRow(category: category, identifierPrefix: "consent")
                        }
                    }
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    Notice(text: "Never used for ads or sold. Turn it off any time in Privacy.")
                    PrimaryButton(title: purpose == .coach ? "Turn on the coach" : "Turn on photo estimates") {
                        ai.consent.setCoachSharing(true)
                    }
                    .accessibilityIdentifier("consent.enable")
                }
            }
        }
    }
}

/// One category switch with its one-line explanation. Reads the panel tone itself.
struct ConsentToggleRow: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.surfaceTone) private var tone
    let category: AIConsent.Category
    var identifierPrefix = "privacy.consent"

    var body: some View {
        Toggle(isOn: Binding(get: { ai.consent.isOn(category) }, set: { ai.consent.set(category, $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).textStyle(.headline).foregroundStyle(tone.ink)
                Text(category.explanation).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
        }
        .tint(tone.accent)
        .frame(minHeight: Size.choiceRow)
        .onChange(of: ai.consent.isOn(category)) { Haptics.selection() }
        .accessibilityIdentifier("\(identifierPrefix).\(category.rawValue)")
    }
}

/// Privacy settings for AI sharing (inside the privacy screen's navigation).
struct ConsentSettingsView: View {
    @Environment(AIServices.self) private var ai

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { ai.consent.consent.coachSharing }, set: { ai.consent.setCoachSharing($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Coach and food scanning").textStyle(.body)
                        Text(ai.route == .direct
                             ? "Sends what you type and the photos you scan to OpenAI with your own key."
                             : "Sends what you type and the photos you scan to OpenAI through FORM's server.")
                            .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                .accessibilityIdentifier("privacy.consent.coach")
                .onChange(of: ai.consent.consent.coachSharing) { Haptics.selection() }
            } footer: {
                Text("Turning this off stops all sharing straight away and deletes the daily summaries stored on FORM's server.")
            }

            Section {
                ForEach(AIConsent.Category.allCases) { category in
                    Toggle(isOn: Binding(get: { ai.consent.isOn(category) }, set: { ai.consent.set(category, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title).textStyle(.body)
                            Text(category.explanation).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .accessibilityIdentifier("privacy.consent.\(category.rawValue)")
                    .onChange(of: ai.consent.isOn(category)) { Haptics.selection() }
                }
            } header: {
                Text("Also share")
            } footer: {
                Text("Used only while the coach is on. FORM sends short daily summaries, never raw Apple Health records. Turning off both summary switches deletes the summaries stored on FORM's server.")
            }

            if let date = ai.consent.consent.updatedAt {
                Section {
                    LabeledContent("Last changed", value: date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        .navigationTitle("AI sharing")
        .navigationBarTitleDisplayMode(.inline)
    }
}
