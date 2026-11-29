import SwiftUI
import AuthenticationServices
import FormCore

/// Signed-out state for the coach and food scanning.
struct CoachSignInView: View {
    @Environment(AIServices.self) private var ai
    var purpose: AIConsentView.Purpose = .coach
    /// Opens the OpenAI key settings, for builds that can't use Sign in with Apple.
    var onUseKey: (@MainActor () -> Void)? = nil

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                DemoBanner()
                Text(purpose == .coach ? "Sign in to use the coach" : "Sign in to scan food")
                    .textStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                Text("FORM gets a private Apple ID for your account. No name, no email.")
                    .textStyle(.callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("coach.signedOut")
        } content: {
            Panel(title: "How the coach works") {
                CoachPromiseList()
            }
            SignInWithAppleButton(.signIn) { request in
                ai.auth.prepare(request)
            } onCompletion: { result in
                ai.auth.handle(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 52)
            .clipShape(Capsule())
            .disabled(ai.auth.state == .signingIn)
            .accessibilityIdentifier("coach.signIn")

            #if DEBUG
            SecondaryButton(title: "Use a test account") {
                Task { await ai.auth.debugSignIn() }
            }
            .accessibilityIdentifier("coach.debugSignIn")
            #endif

            if let onUseKey {
                SecondaryButton(title: "Use my OpenAI key", systemImage: "key.fill", action: onUseKey)
                    .accessibilityIdentifier("coach.useKey")
            }

            if ai.auth.state == .signingIn {
                ProgressView().tint(Palette.onCanvas).frame(maxWidth: .infinity)
            }
            if let error = ai.auth.lastError {
                Notice(text: error, isAttention: true)
            }
        }
    }
}

struct CoachPromiseList: View {
    private let lines = [
        "Uses your real logs and FORM's own calculations, never invented numbers.",
        "Suggests changes. Nothing changes until you accept.",
        "Sees only the data you choose to share.",
        "Never diagnoses or pushes extreme loss.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                if index > 0 { Divider().overlay(Palette.hairline) }
                Text(line).textStyle(.body)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, Space.xxs)
            }
        }
    }
}

/// Deterministic fallback when the coach can't run: today's numbers straight from FormCore
/// and one plain message. Works with no network and no account.
struct CoachFallbackView: View {
    let snapshot: TodaySnapshot
    let reason: Reason
    var retry: (@MainActor () -> Void)? = nil

    enum Reason { case offline, unreachable, notConfigured }

    private var message: String {
        switch reason {
        case .offline: "You're offline. The coach needs a connection, your logs and numbers don't."
        case .unreachable: "The coach can't be reached right now. Your logs and numbers still work."
        case .notConfigured: "The coach isn't connected in this build. Your logs and numbers still work."
        }
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.l) {
                DemoBanner()
                Text(message)
                    .textStyle(.headline)
                    .accessibilityIdentifier("coach.fallback")
                TodayNumbers(snapshot: snapshot)
            }
        } content: {
            Panel(title: "From your plan", subtitle: "Calculated on this iPhone") {
                Text(snapshot.line).textStyle(.body)
                if snapshot.estimatedKcal > 0 {
                    HStack(spacing: Space.xs) {
                        ProvenanceTag(provenance: .estimated)
                        Text("\(Format.number(snapshot.estimatedKcal)) kcal of today's total is estimated.")
                            .textStyle(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if let retry, reason != .notConfigured {
                SecondaryButton(title: "Try again", systemImage: "arrow.clockwise", action: retry)
                    .accessibilityIdentifier("coach.fallback.retry")
            }
        }
    }
}

/// Today's energy and protein gauges, the same components as the Today tab.
struct TodayNumbers: View {
    let snapshot: TodaySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let calories = snapshot.calories {
                RulerGauge(title: "Energy", value: snapshot.eatenKcal, estimatedPortion: snapshot.estimatedKcal,
                           planned: snapshot.plannedKcal, target: calories, unit: "kcal")
            }
            if let protein = snapshot.protein {
                RulerGauge(title: "Protein", value: snapshot.eatenProteinG, planned: snapshot.plannedProteinG,
                           target: protein, unit: "g")
            }
            if snapshot.calories == nil {
                Notice(text: snapshot.blocker ?? "Finish your profile to see targets.")
            }
        }
    }
}

/// Renders coach text: inline Markdown only (bold, italics, code), with links removed so a
/// reply can never carry a tappable phishing link.
enum CoachText {
    static func render(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        let prepared = CoachMarkdown.prepare(text) // bullets and headings, which inline parsing skips
        var attributed = (try? AttributedString(markdown: prepared, options: options)) ?? AttributedString(text)
        let linked = attributed.runs.filter { $0.link != nil }.map(\.range)
        for range in linked { attributed[range].link = nil }
        return attributed
    }
}
