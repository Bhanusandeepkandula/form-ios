import SwiftUI

/// A full-screen goal setter (the GO Club pattern in FORM's own art and words): near-black at the
/// top fading to the theme canvas with a soft glow, a round glass back button and a glass Done
/// capsule, the illustration, the title, the goal as the one hero numeral, a minus | plus glass
/// capsule, `detail` (an optional line or text button), one short sourced note that follows the
/// value, then `extra` rows. Back and Done both save through `commit`.
///
/// Always drawn in the dark appearance: every theme's dark canvas carries white text at 4.5:1 or
/// better (DESIGN.md §2), and the near-black fade only darkens it, so text reads on all six themes.
struct GoalSetterScreen<Detail: View, Extra: View>: View {
    let title: String
    /// An asset name (`Objects/...`), drawn above the title.
    let image: String
    let value: String
    let unit: String?
    /// What VoiceOver reads for the value, with its unit spelled out.
    let spokenValue: String
    let note: String
    let canDecrease: Bool
    let canIncrease: Bool
    /// Accessibility identifier prefix: `<prefix>.back`, `.save`, `.value`, `.decrease`, `.increase`, `.note`.
    let idPrefix: String
    /// One step down (`false`) or up (`true`). The caller plays the per-step haptic.
    let change: @MainActor (_ up: Bool) -> Void
    let commit: @MainActor () -> Void
    @ViewBuilder var detail: Detail
    @ViewBuilder var extra: Extra

    var body: some View {
        GoalSetterContent(screen: self)
            .tone(.canvas)
            .environment(\.colorScheme, .dark)
    }
}

/// Reads the tone and appearance set by `GoalSetterScreen`.
private struct GoalSetterContent<Detail: View, Extra: View>: View {
    let screen: GoalSetterScreen<Detail, Extra>

    @Environment(\.dismiss) private var dismiss
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                Image(screen.image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: dynamicTypeSize.isAccessibilitySize ? 96 : 160)
                    .accessibilityHidden(true)
                VStack(spacing: Space.xs) {
                    Text(screen.title)
                        .textStyle(.largeTitle)
                        .foregroundStyle(tone.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Numeral(value: screen.value, unit: screen.unit, style: .numeralHero)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Goal")
                        .accessibilityValue(screen.spokenValue)
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: if screen.canIncrease { screen.change(true) }
                            case .decrement: if screen.canDecrease { screen.change(false) }
                            @unknown default: break
                            }
                        }
                        .accessibilityIdentifier("\(screen.idPrefix).value")
                }
                stepper
                screen.detail
                note
                screen.extra
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
        .background { GoalSetterBackground() }
    }

    // MARK: Parts

    private var topBar: some View {
        HStack {
            Button {
                Haptics.tap()
                close()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tone.ink)
                    .frame(width: Size.glassControl, height: Size.glassControl)
                    .glassBackground(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .accessibilityHint("Saves your goal")
            .accessibilityIdentifier("\(screen.idPrefix).back")
            Spacer(minLength: Space.s)
            Button {
                Haptics.press()
                close()
            } label: {
                Text("Done")
                    .textStyle(.headline)
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: Size.glassControl)
                    .glassBackground(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(screen.idPrefix).save")
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xs)
    }

    /// Minus | plus in one glass capsule. Hold a button to keep stepping.
    private var stepper: some View {
        HStack(spacing: 0) {
            stepButton(up: false)
            Rectangle()
                .fill(tone.hairline)
                .frame(width: 1, height: 28)
                .accessibilityHidden(true)
            stepButton(up: true)
        }
        .glassBackground(Capsule())
    }

    private func stepButton(up: Bool) -> some View {
        let enabled = up ? screen.canIncrease : screen.canDecrease
        return Button {
            screen.change(up)
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(enabled ? tone.ink : tone.ink2)
                .frame(minWidth: 72, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .accessibilityLabel(up ? "Increase goal" : "Decrease goal")
        .accessibilityIdentifier("\(screen.idPrefix).\(up ? "increase" : "decrease")")
    }

    private var note: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: "info.circle.fill")
                .font(.subheadline)
                .foregroundStyle(tone.ink)
                .accessibilityHidden(true)
            Text(screen.note)
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(screen.idPrefix).note")
    }

    private func close() {
        screen.commit()
        dismiss()
    }
}

/// Near-black at the top (the canvas under 94% black, so it keeps a hint of the theme) fading to
/// the canvas at the bottom, with a soft white glow low on the right that fades out well below
/// the note, so it never sits under text; half strength at Increase Contrast.
private struct GoalSetterBackground: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            ThemeCanvasBackground()
            LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0),
                                   .init(color: .black.opacity(0.94), location: 0.25),
                                   .init(color: .black.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            GeometryReader { geo in
                RadialGradient(colors: [.white.opacity(contrast == .increased ? 0.09 : 0.18), .white.opacity(0)],
                               center: UnitPoint(x: 0.85, y: 1.05), startRadius: 0,
                               endRadius: max(geo.size.width, 1) * 0.9)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
