import SwiftUI
import AuthenticationServices
import FormCore

// MARK: - Shared hero layout

/// The coach's large animated symbol. Breathes while shown; still with Reduce Motion.
struct CoachHeroSymbol: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    var symbol = "sparkles"

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Palette.volt)
            .symbolEffect(.breathe, isActive: !reduceMotion)
            .frame(minHeight: size * 1.3)
            .accessibilityHidden(true)
    }
}

/// One centred hero (symbol, title, an optional single line) with its actions underneath, on
/// the blue canvas. Every coach state that isn't the chat uses it, so they read the same.
struct CoachHeroLayout<Footer: View>: View {
    var symbol = "sparkles"
    let title: String
    var line: String? = nil
    var identifier: String? = nil
    @ViewBuilder var footer: Footer

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: Space.l) {
                    Spacer(minLength: Space.l)
                    VStack(spacing: Space.s) {
                        CoachHeroSymbol(symbol: symbol)
                        Text(title)
                            .textStyle(.title)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        if let line {
                            Text(line)
                                .textStyle(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(identifier ?? "")
                    Spacer(minLength: Space.l)
                    VStack(spacing: Space.s) { footer }
                }
                .padding(.horizontal, Space.gutter)
                .padding(.bottom, Space.l)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .tone(.canvas)
        .background(Palette.canvas)
    }
}

// MARK: - Signed out

/// Signed-out state for the coach and food scanning.
struct CoachSignInView: View {
    @Environment(AIServices.self) private var ai
    var purpose: AIConsentView.Purpose = .coach
    /// Opens the OpenAI key settings, for builds that can't use Sign in with Apple.
    var onUseKey: (@MainActor () -> Void)? = nil

    var body: some View {
        CoachHeroLayout(symbol: purpose == .coach ? "sparkles" : "camera.viewfinder",
                        title: purpose == .coach ? "Sign in to use the coach" : "Sign in to scan food",
                        line: "Private Apple ID. No name, no email.",
                        identifier: "coach.signedOut") {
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

            if let onUseKey {
                SecondaryButton(title: "Use my OpenAI key", systemImage: "key.fill", action: onUseKey)
                    .accessibilityIdentifier("coach.useKey")
            }

            #if DEBUG
            Button("Use a test account") { Task { await ai.auth.debugSignIn() } }
                .textStyle(.callout)
                .foregroundStyle(Palette.onCanvas.opacity(0.8))
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("coach.debugSignIn")
            #endif

            if ai.auth.state == .signingIn {
                ProgressView().tint(Palette.onCanvas)
            }
            if let error = ai.auth.lastError {
                Notice(text: error, isAttention: true)
            }
        }
    }
}

// MARK: - Fallback

/// Deterministic fallback when the coach can't run: one line and today's numbers straight
/// from FormCore. Works with no network and no account.
struct CoachFallbackView: View {
    let snapshot: TodaySnapshot
    let reason: Reason
    var retry: (@MainActor () -> Void)? = nil

    enum Reason { case offline, unreachable, notConfigured }

    private var title: String {
        switch reason {
        case .offline: "You're offline"
        case .unreachable: "Coach can't be reached"
        case .notConfigured: "Coach isn't set up here"
        }
    }

    private var symbol: String {
        switch reason {
        case .offline: "wifi.slash"
        case .unreachable: "icloud.slash"
        case .notConfigured: "sparkles"
        }
    }

    var body: some View {
        CoachHeroLayout(symbol: symbol, title: title, identifier: "coach.fallback") {
            CoachTodayStrip(snapshot: snapshot, size: .large)
            DemoBanner()
            if let retry, reason != .notConfigured {
                SecondaryButton(title: "Try again", systemImage: "arrow.clockwise", action: retry)
                    .accessibilityIdentifier("coach.fallback.retry")
            }
        }
    }
}

// MARK: - Today strip

/// Today in three numbers: energy left, protein left, steps. Calculated on this iPhone.
struct CoachTodayStrip: View {
    enum Scale { case compact, large }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let snapshot: TodaySnapshot
    var size: Scale = .compact
    var identifier = "coach.today"

    var body: some View {
        let vertical = dynamicTypeSize.isAccessibilitySize
        let layout = vertical ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            item(energy)
            if !vertical { divider }
            item(protein)
            if !vertical { divider }
            item(steps)
        }
        .padding(.vertical, size == .large ? Space.m : Space.xs)
        .background {
            if size == .large {
                RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.canvasTrack.opacity(0.55))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private struct Item {
        let symbol: String
        let tint: Color
        let value: String
        var unit: String? = nil
        let label: String
        var isAttention = false
    }

    private var energy: Item {
        guard let range = snapshot.calories else {
            return Item(symbol: "flame.fill", tint: Palette.seriesEnergy, value: "–", label: "kcal left")
        }
        switch CoachGlance.energyLeft(eaten: snapshot.eatenKcal, range: range) {
        case .over(let over):
            return Item(symbol: "flame.fill", tint: Palette.attentionOnCanvas, value: Format.number(over),
                        label: "kcal over", isAttention: true)
        case .left(let left):
            return Item(symbol: "flame.fill", tint: Palette.seriesEnergy, value: Format.number(left), label: "kcal left")
        case .reached:
            return Item(symbol: "flame.fill", tint: Palette.seriesEnergy, value: "0", label: "kcal left")
        }
    }

    private var protein: Item {
        guard let range = snapshot.protein else {
            return Item(symbol: "circle.hexagongrid.fill", tint: Palette.seriesProtein, value: "–", label: "protein left")
        }
        switch CoachGlance.proteinLeft(eaten: snapshot.eatenProteinG, range: range) {
        case .left(let left):
            return Item(symbol: "circle.hexagongrid.fill", tint: Palette.seriesProtein, value: Format.number(left),
                        unit: "g", label: "protein left")
        case .reached, .over:
            return Item(symbol: "checkmark.circle.fill", tint: Palette.seriesProtein,
                        value: Format.number(snapshot.eatenProteinG), unit: "g", label: "protein met")
        }
    }

    private var steps: Item {
        Item(symbol: "figure.walk", tint: Palette.seriesMove, value: snapshot.stepsToday.map { Format.compact($0) } ?? "–",
             label: "steps")
    }

    private var divider: some View {
        Rectangle()
            .fill(Palette.onCanvas.opacity(0.2))
            .frame(width: 1, height: size == .large ? 40 : 28)
            .accessibilityHidden(true)
    }

    private func item(_ item: Item) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Image(systemName: item.symbol)
                    .font(.footnote.weight(.bold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(item.tint)
                Numeral(value: item.value, unit: item.unit,
                        style: size == .large ? .numeralMedium
                                              : TextStyle(textStyle: .headline, weight: .semibold, design: .rounded,
                                                          monospacedDigits: true),
                        color: item.isAttention ? Palette.attentionOnCanvas : Palette.onCanvas)
            }
            Text(item.label)
                .textStyle(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.value) \(item.unit ?? "") \(item.label)")
    }
}

// MARK: - Text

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
