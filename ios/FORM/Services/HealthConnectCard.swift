import SwiftUI

/// Shown where Apple Health data should be when none arrives: a Connect button that asks for
/// access and shows the real reason if the request fails, and a shortcut to the Health app's
/// FORM settings, where a denied read has to be turned on by hand (iOS never asks twice).
struct HealthConnectCard: View {
    let what: String
    let reload: @MainActor () async -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.surfaceTone) private var tone
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label("No \(what) from Apple Health yet", systemImage: "heart.text.square.fill")
                .textStyle(.headline)
                .foregroundStyle(tone.ink)
            Text("Allow FORM to read \(what) in Apple Health. If you allowed it before, turn it on in Health, Profile, Apps, FORM.")
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink2)
            if let problem, problem.contains("entitlement") {
                Text("This install can't open Apple Health: signing with a free Apple ID removes Health access. FORM reads steps, distance and floors from your iPhone's motion sensor instead. Allow Motion & Fitness when asked.")
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
                    .accessibilityIdentifier("health.connect.error")
            } else if let problem {
                Text(problem)
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.attention)
                    .accessibilityIdentifier("health.connect.error")
            }
            PrimaryButton(title: working ? "Connecting" : "Connect Apple Health", systemImage: "heart.fill") {
                Task {
                    working = true
                    problem = await model.health.connect()
                    working = false
                    if problem == nil { Haptics.success() } else { Haptics.error() }
                    await reload()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityIdentifier("health.connect")
            // A small link, for when access was turned off in Health before.
            Button {
                Haptics.tap()
                if let url = URL(string: "x-apple-health://") { openURL(url) }
            } label: {
                Label("Open Health", systemImage: "arrow.up.right")
                    .labelStyle(.titleAndIcon)
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("health.open")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
