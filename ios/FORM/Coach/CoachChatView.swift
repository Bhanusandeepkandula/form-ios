import SwiftUI
import UIKit
import FormCore

/// The coach when it can reply. Empty: one hero, today's three numbers and four suggestions.
/// Then a plain transcript (the person's messages in bubbles, the coach's as text on the
/// canvas) above a pinned composer. `.backend` talks to FORM's server (proposals included);
/// `.direct` uses the person's own OpenAI key from this iPhone and gives advice only.
struct CoachChatView: View {
    enum Mode {
        case backend
        /// Carries today's app data, already filtered by the person's sharing choices.
        case direct(CoachContext)
    }

    @Environment(AIServices.self) private var ai
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let host: CoachHost
    let snapshot: TodaySnapshot
    var mode: Mode = .backend
    /// Opens the meal scan from the composer's "+" menu. No menu when nil.
    var onScan: (@MainActor () -> Void)? = nil

    @State private var draft = ""
    @State private var sendCount = 0
    @FocusState private var composerFocused: Bool

    private var session: any CoachConversation {
        if case .direct = mode { return ai.directCoach }
        return ai.coach
    }

    /// The last reply failed because the coach couldn't be reached.
    private var unreachable: Bool {
        guard let last = session.messages.last, last.role == .assistant, last.status == .failed else { return false }
        return last.isConnectivityFailure == true
    }

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Group {
            if session.messages.isEmpty {
                emptyState
            } else {
                transcript
            }
        }
        .tone(.canvas)
        .background(Palette.canvas)
        .bottomBar { composer }
        .sensoryFeedback(.impact(weight: .light), trigger: sendCount)
    }

    // MARK: Empty state

    private var emptyState: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: Space.l) {
                    Spacer(minLength: Space.l)
                    VStack(spacing: Space.s) {
                        CoachHeroSymbol()
                        Text("Ask your coach")
                            .textStyle(.title)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                    }
                    VStack(spacing: Space.xs) {
                        CoachTodayStrip(snapshot: snapshot)
                        DemoBanner()
                    }
                    Spacer(minLength: Space.l)
                    PromptGrid(prompts: CoachPrompt.all) { send($0.text) }
                }
                .padding(.horizontal, Space.gutter)
                .padding(.bottom, Space.s)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: Transcript

    private struct Row: Identifiable {
        let message: ChatMessage
        let layout: CoachGlance.RowLayout
        var id: UUID { message.id }
    }

    private var rows: [Row] {
        let messages = session.messages
        let items = messages.map { CoachGlance.TranscriptItem(isUser: $0.role == .user, date: $0.createdAt) }
        let layouts = CoachGlance.layout(items, now: .now, calendar: .current)
        return zip(messages, layouts).map { Row(message: $0, layout: $1) }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.l) {
                    let lastID = session.messages.last?.id
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: Space.m) {
                            if row.layout.showsDayDivider {
                                DayDivider(date: row.message.createdAt)
                            }
                            MessageRow(message: row.message, host: host, isStreaming: session.isStreaming,
                                       startsRun: row.layout.startsRun, isLatest: row.id == lastID,
                                       onRetry: { retry(row.message.id) })
                        }
                        .id(row.id)
                    }
                    if unreachable {
                        CoachTodayStrip(snapshot: snapshot, identifier: "coach.unreachable")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.s)
                .padding(.bottom, Space.m)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: session.messages.last?.text) { scrollToBottom(proxy) }
            .onChange(of: session.messages.count) { scrollToBottom(proxy) }
        }
    }

    // MARK: Composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            if let onScan {
                Menu {
                    Button("Scan a meal", systemImage: "camera.viewfinder", action: onScan)
                        .accessibilityIdentifier("coach.attach.scan")
                } label: {
                    Label("Add", systemImage: "plus")
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.onCanvas)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .modifier(ComposerGlassCircle())
                        .contentShape(Circle())
                }
                .accessibilityIdentifier("coach.attach")
            }

            HStack(alignment: .bottom, spacing: 0) {
                TextField("Message", text: $draft, axis: .vertical)
                    .textStyle(.body)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit { send(draft) }
                    .foregroundStyle(Palette.ink)
                    .tint(Palette.panelAccent)
                    .padding(.leading, Space.m)
                    .padding(.vertical, Space.s - 1)
                    .accessibilityLabel("Message the coach")
                    .accessibilityIdentifier("coach.input")
                sendButton
            }
            .frame(minHeight: Size.minTouch)
            .background(RoundedRectangle(cornerRadius: Size.minTouch / 2, style: .continuous).fill(Palette.surface))
        }
        .padding(.vertical, Space.xs)
    }

    private static let stopInputLabels: [String] = ["Stop", "Stop reply"]
    private static let sendInputLabels: [String] = ["Send"]

    /// Send, then Stop while a reply streams. The symbol morphs between the two.
    private var sendButton: some View {
        let streaming = session.isStreaming
        let enabled = streaming || canSend
        return Button {
            if streaming { session.cancel() } else { send(draft) }
        } label: {
            Label(streaming ? "Stop reply" : "Send", systemImage: streaming ? "stop.fill" : "arrow.up")
                .labelStyle(.iconOnly)
                .font(.body.weight(.bold))
                .foregroundStyle(enabled ? Palette.onPanelAccent : Palette.inkTertiary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .background(Circle().fill(enabled ? Palette.panelAccent : Palette.elevated))
                .frame(width: Size.minTouch, height: Size.minTouch)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: streaming)
        .animation(Motion.resolve(Motion.number, reduceMotion: reduceMotion), value: enabled)
        .accessibilityInputLabels(streaming ? Self.stopInputLabels : Self.sendInputLabels)
        .accessibilityIdentifier(streaming ? "coach.stop" : "coach.send")
    }

    // MARK: Actions

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !session.isStreaming else { return }
        draft = ""
        sendCount += 1
        switch mode {
        case .backend:
            Task {
                // A consent given a moment ago must reach the server before the message does.
                await ai.ensureConsentSynced()
                ai.coach.send(trimmed)
            }
        case .direct(let context):
            ai.directCoach.send(trimmed, context: context)
        }
    }

    private func retry(_ id: UUID) {
        switch mode {
        case .backend:
            Task {
                await ai.ensureConsentSynced()
                ai.coach.retry(id)
            }
        case .direct(let context):
            ai.directCoach.retry(id, context: context)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo("bottom", anchor: .bottom)
        } else {
            withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}

// MARK: - Prompts

struct CoachPrompt: Identifiable, Sendable {
    let id: String
    let symbol: String
    /// Four words at most.
    let title: String
    /// What's sent to the coach.
    let text: String

    static let all = [
        CoachPrompt(id: "eat", symbol: "fork.knife", title: "What to eat now", text: "What should I eat now?"),
        CoachPrompt(id: "workout", symbol: "dumbbell", title: "Adjust my workout",
                    text: "How should I adjust today's workout?"),
        CoachPrompt(id: "track", symbol: "chart.line.uptrend.xyaxis", title: "Am I on track", text: "Am I on track?"),
        CoachPrompt(id: "sleep", symbol: "moon.zzz", title: "Sleep tips", text: "Any sleep tips for tonight?"),
    ]
}

/// Four suggestions as chips, two per row (one per row at accessibility text sizes).
private struct PromptGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let prompts: [CoachPrompt]
    let onPick: @MainActor (CoachPrompt) -> Void

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: Space.xs) {
            ForEach(prompts) { prompt in
                Button { onPick(prompt) } label: {
                    Label {
                        Text(prompt.title)
                            .textStyle(.callout)
                            .foregroundStyle(Palette.onCanvas)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    } icon: {
                        Image(systemName: prompt.symbol)
                            .font(.body.weight(.semibold))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Palette.volt)
                    }
                    .padding(.horizontal, Space.s)
                    .padding(.vertical, Space.xs)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                        .fill(Palette.onCanvas.opacity(0.12)))
                    .contentShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(prompt.title)
                .accessibilityHint("Sends this to the coach")
                .accessibilityIdentifier("coach.prompt.\(prompt.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.suggestions")
    }
}

/// Slight press-down for chips; no scale with Reduce Motion.
private struct PressScaleStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Motion.tap, value: configuration.isPressed)
    }
}

// MARK: - Messages

private struct MessageRow: View {
    @Environment(AIServices.self) private var ai
    let message: ChatMessage
    let host: CoachHost
    let isStreaming: Bool
    /// First coach message in a run: shows the avatar.
    let startsRun: Bool
    /// The newest message: a finished reply shows Copy and Share under it.
    let isLatest: Bool
    let onRetry: @MainActor () -> Void

    var body: some View {
        switch message.role {
        case .user: userBubble
        case .assistant: coachReply
        }
    }

    /// Bubble on the right, at most 80 % of the width.
    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(message.text)
                .textStyle(.body)
                .foregroundStyle(Palette.onCanvas)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s - 2)
                .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.canvasTrack))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous))
                .contextMenu { MessageMenu(text: message.text) }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .containerRelativeFrame(.horizontal, alignment: .trailing) { length, _ in length * 0.8 }
            if let notice = message.safetyNotice {
                Notice(text: notice, isAttention: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You said, \(message.text)")
        .accessibilityAction(named: "Copy") { UIPasteboard.general.string = message.text }
    }

    /// Plain text on the canvas with a small avatar, like modern assistant apps.
    private var coachReply: some View {
        HStack(alignment: .top, spacing: Space.s) {
            CoachAvatar()
                .opacity(startsRun ? 1 : 0)
            VStack(alignment: .leading, spacing: Space.s) {
                if !message.text.isEmpty {
                    CoachReplyText(text: message.text)
                } else if message.status == .streaming {
                    TypingIndicator(status: message.toolStatus)
                }

                switch message.status {
                case .failed:
                    VStack(alignment: .leading, spacing: 0) {
                        Label(message.errorMessage ?? "The coach couldn't reply.", systemImage: "exclamationmark.triangle.fill")
                            .textStyle(.callout)
                            .foregroundStyle(Palette.attentionOnCanvas)
                        retryButton
                    }
                case .cancelled:
                    HStack(spacing: Space.s) {
                        Text("Stopped").textStyle(.footnote).foregroundStyle(.secondary)
                        retryButton
                    }
                case .complete:
                    if isLatest && !message.text.isEmpty {
                        ReplyActions(text: message.text)
                    }
                case .streaming:
                    if let tool = message.toolStatus, !message.text.isEmpty {
                        Text(tool).textStyle(.footnote).foregroundStyle(.secondary)
                    }
                }

                ForEach(message.proposalIDs, id: \.self) { id in
                    if let record = ai.coach.record(for: id) {
                        ProposalCardView(record: record,
                                         onAccept: { accept(id) },
                                         onReject: { Task { await ai.rejectProposal(id) } })
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var retryButton: some View {
        Button(action: onRetry) {
            Label("Try again", systemImage: "arrow.clockwise")
                .textStyle(.callout)
                .foregroundStyle(Palette.volt)
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isStreaming)
        .accessibilityIdentifier("coach.retry")
    }

    private func accept(_ id: String) {
        Task {
            let outcome = await ai.acceptProposal(id)
            if case .accepted(let proposal, let plan) = outcome {
                let report = host.applyProposal(proposal, plan)
                ai.coach.setStatus(id, .accepted, note: report.note)
            }
        }
    }
}

/// A coach reply as Markdown on the canvas. Its own view so a finished reply isn't re-parsed
/// while a newer one streams; new text fades in as it arrives.
private struct CoachReplyText: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String

    var body: some View {
        Text(CoachText.render(text))
            .textStyle(.body)
            .foregroundStyle(Palette.onCanvas)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: text)
            .contentShape(.contextMenuPreview, Rectangle())
            .contextMenu { MessageMenu(text: text) }
            .accessibilityAction(named: "Copy", copy)
    }

    private func copy() { UIPasteboard.general.string = text }
}

/// The composer's round control: Liquid Glass on iOS 26, a canvas track before.
private struct ComposerGlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.background(Circle().fill(Palette.canvasTrack))
        }
    }
}

/// The coach's small mark beside the first message of a run.
private struct CoachAvatar: View {
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 26

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: size * 0.5, weight: .bold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Palette.volt)
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.canvasTrack))
            .accessibilityHidden(true)
    }
}

/// Long-press menu on any message.
private struct MessageMenu: View {
    let text: String

    var body: some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
        ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
    }
}

/// Three dots taking turns while the coach thinks; still with Reduce Motion.
private struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var status: String?

    var body: some View {
        HStack(spacing: Space.xs) {
            if reduceMotion {
                dots(active: nil)
            } else {
                PhaseAnimator([0, 1, 2]) { phase in
                    dots(active: phase)
                } animation: { _ in
                    .easeInOut(duration: 0.32)
                }
            }
            if let status {
                Text(status).textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 26, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status ?? "Coach is typing")
    }

    private func dots(active: Int?) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Palette.onCanvas)
                    .frame(width: 7, height: 7)
                    .opacity(active == nil || active == index ? 0.95 : 0.35)
                    .scaleEffect(active == index ? 1.2 : 1)
            }
        }
    }
}

/// Copy and Share under the newest finished reply.
private struct ReplyActions: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: copy) {
                Label(copied ? "Copied" : "Copy reply", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .labelStyle(.iconOnly)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .sensoryFeedback(.success, trigger: copied) { _, new in new }
            .accessibilityIdentifier("coach.copy")

            ShareLink(item: text) {
                Label("Share reply", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("coach.share")
        }
        .buttonStyle(.plain)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.leading, -Space.s)
        .padding(.top, -Space.xs)
        .task(id: copied) {
            // Structured: cancelled with the view, so a vanished row never writes back.
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            copied = false
        }
    }

    private func copy() {
        UIPasteboard.general.string = text
        copied = true
    }
}

/// "Today", "Yesterday" or a short date, only where the day changes.
private struct DayDivider: View {
    let date: Date

    private var title: String {
        switch CoachGlance.dayTitle(for: date, now: .now, calendar: .current) {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .date(let day): day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    var body: some View {
        Text(title)
            .textStyle(.caption)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xxs)
            .accessibilityAddTraits(.isHeader)
    }
}
