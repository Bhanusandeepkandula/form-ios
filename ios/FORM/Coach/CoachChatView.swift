import SwiftUI
import UIKit
import FormCore

/// The coach when it can reply: today's numbers, four suggested prompts, then the chat.
/// `.backend` talks to FORM's server (proposals included); `.direct` uses the person's own
/// OpenAI key from this iPhone and gives advice only.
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

    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    private var session: any CoachConversation {
        if case .direct = mode { return ai.directCoach }
        return ai.coach
    }

    private var isDirect: Bool {
        if case .direct = mode { return true }
        return false
    }

    /// The last reply failed because the coach couldn't be reached.
    private var unreachable: Bool {
        guard let last = session.messages.last, last.role == .assistant, last.status == .failed else { return false }
        return last.isConnectivityFailure == true
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    header
                    if session.messages.isEmpty {
                        PromptGrid(prompts: CoachPrompt.all) { send($0.text) }
                    }
                    ForEach(session.messages) { message in
                        MessageRow(message: message, host: host, isStreaming: session.isStreaming,
                                   onRetry: { retry(message.id) })
                            .id(message.id)
                    }
                    if unreachable {
                        UnreachableCard(snapshot: snapshot)
                    }
                    if !session.messages.isEmpty, session.messages.last?.status == .complete {
                        FollowUpChips(prompts: Array(CoachPrompt.all.prefix(3))) { send($0.text) }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.l)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .tone(.canvas)
            .background(Palette.canvas)
            .onChange(of: session.messages.last?.text) { scrollToBottom(proxy) }
            .onChange(of: session.messages.count) { scrollToBottom(proxy) }
            .bottomBar { composer }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DemoBanner()
            CoachTodayStrip(snapshot: snapshot)
            Label(isDirect ? "Written by AI. Advice only, your plan stays as you set it."
                           : "Written by AI from your logs. Nothing changes until you accept.",
                  systemImage: isDirect ? "info.circle" : "sparkles")
                .textStyle(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("coach.ready")
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            TextField("Ask your coach", text: $draft, axis: .vertical)
                .textStyle(.body)
                .lineLimit(1...5)
                .focused($composerFocused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .frame(minHeight: Size.minTouch)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.surface))
                .foregroundStyle(Palette.ink)
                .accessibilityIdentifier("coach.input")
            if session.isStreaming {
                GlassIconButton(systemImage: "stop.fill", accessibilityLabel: "Stop reply") { session.cancel() }
                    .accessibilityIdentifier("coach.stop")
            } else {
                GlassIconButton(systemImage: "arrow.up", accessibilityLabel: "Send") { send(draft) }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("coach.send")
            }
        }
        .tone(.canvas)
        .padding(.vertical, Space.xs)
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !session.isStreaming else { return }
        draft = ""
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
    let title: String
    let text: String

    static let all = [
        CoachPrompt(id: "eat", symbol: "fork.knife", title: "What should I eat now", text: "What should I eat now?"),
        CoachPrompt(id: "workout", symbol: "dumbbell", title: "Adjust today's workout",
                    text: "How should I adjust today's workout?"),
        CoachPrompt(id: "track", symbol: "chart.line.downtrend.xyaxis", title: "Am I on track", text: "Am I on track?"),
        CoachPrompt(id: "sleep", symbol: "moon.zzz", title: "Sleep tips", text: "Any sleep tips for tonight?"),
    ]
}

/// Four suggested prompts as tappable tiles, two per row.
private struct PromptGrid: View {
    let prompts: [CoachPrompt]
    let onPick: @MainActor (CoachPrompt) -> Void

    var body: some View {
        TileGrid {
            ForEach(prompts) { prompt in
                Button { onPick(prompt) } label: {
                    VStack(alignment: .leading, spacing: Space.s) {
                        SymbolTile(symbol: prompt.symbol, size: 34)
                        Text(prompt.title)
                            .textStyle(.headline)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.surface))
                    .tone(.panel)
                    .contentShape(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(prompt.title)
                .accessibilityHint("Sends this to the coach")
                .accessibilityIdentifier("coach.prompt.\(prompt.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.suggestions")
    }
}

/// Short follow-ups under the latest reply.
private struct FollowUpChips: View {
    let prompts: [CoachPrompt]
    let onPick: @MainActor (CoachPrompt) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(prompts) { prompt in
                    Button { onPick(prompt) } label: {
                        Label(prompt.title, systemImage: prompt.symbol)
                            .textStyle(.callout)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Palette.onCanvas)
                            .padding(.horizontal, Space.m)
                            .frame(minHeight: Size.minTouch)
                            .background(Capsule().fill(Palette.onCanvas.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Sends this to the coach")
                    .accessibilityIdentifier("coach.followUp.\(prompt.id)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.suggestions")
    }
}

// MARK: - Today strip

/// Energy, protein and steps in one row, the coach's hero.
struct CoachTodayStrip: View {
    let snapshot: TodaySnapshot

    var body: some View {
        HStack(spacing: Space.xs) {
            Metric(symbol: "flame.fill", tint: Palette.seriesEnergy, value: Format.number(snapshot.eatenKcal), unit: "kcal",
                   label: snapshot.calories.map { "of \(Format.range($0.lower, $0.upper))" } ?? "eaten",
                   progress: snapshot.calories.map { snapshot.eatenKcal / max($0.upper, 1) })
            Metric(symbol: "circle.hexagongrid.fill", tint: Palette.seriesProtein, value: Format.number(snapshot.eatenProteinG),
                   unit: "g", label: snapshot.protein.map { "of \(Format.range($0.lower, $0.upper)) protein" } ?? "protein",
                   progress: snapshot.protein.map { snapshot.eatenProteinG / max($0.lower, 1) })
            Metric(symbol: "figure.walk", tint: Palette.seriesMove,
                   value: snapshot.stepsToday.map { Format.compact($0) } ?? "–", unit: nil, label: "steps", progress: nil)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.today")
    }

    private struct Metric: View {
        let symbol: String
        let tint: Color
        let value: String
        let unit: String?
        let label: String
        let progress: Double?

        var body: some View {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint)
                Numeral(value: value, unit: unit, style: .numeralMedium, color: Palette.onCanvas)
                Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvas.opacity(0.8)).lineLimit(1)
                    .minimumScaleFactor(0.8)
                GeometryReader { geo in
                    Capsule().fill(Palette.onCanvas.opacity(0.16))
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint).frame(width: geo.size.width * min(max(progress ?? 0, 0), 1))
                        }
                }
                .frame(height: 4)
                .opacity(progress == nil ? 0 : 1)
                .animation(Motion.fill, value: progress)
            }
            .padding(Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.canvasTrack.opacity(0.55)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(value) \(unit ?? "") \(label)")
        }
    }
}

// MARK: - Messages

private struct MessageRow: View {
    @Environment(AIServices.self) private var ai
    let message: ChatMessage
    let host: CoachHost
    let isStreaming: Bool
    let onRetry: @MainActor () -> Void

    var body: some View {
        switch message.role {
        case .user: userBubble
        case .assistant: assistantReply
        }
    }

    /// Cobalt bubble on the right.
    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(message.text)
                .textStyle(.body)
                .foregroundStyle(Palette.onCanvas)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .background(UnevenRoundedRectangle(topLeadingRadius: Radius.well + 4, bottomLeadingRadius: Radius.well + 4,
                                                   bottomTrailingRadius: 6, topTrailingRadius: Radius.well + 4,
                                                   style: .continuous).fill(Palette.canvasTrack))
                .frame(maxWidth: 320, alignment: .trailing)
                .textSelection(.enabled)
            if let notice = message.safetyNotice {
                Notice(text: notice, isAttention: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You said, \(message.text)")
    }

    /// White panel on the left, then any proposal cards (they are panels themselves).
    private var assistantReply: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.s) {
                if !message.text.isEmpty {
                    ReplyText(text: message.text, isStreaming: message.status == .streaming)
                } else if message.status == .streaming {
                    HStack(spacing: Space.xs) {
                        ProgressView().tint(Palette.inkSecondary).controlSize(.small)
                        Text(message.toolStatus ?? "Thinking").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                switch message.status {
                case .failed:
                    Notice(text: message.errorMessage ?? "The coach couldn't reply.", isAttention: true)
                    retryButton
                case .cancelled:
                    HStack(spacing: Space.s) {
                        Text("Stopped").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                        retryButton
                    }
                case .complete:
                    CopyButton(text: message.text)
                case .streaming:
                    if let tool = message.toolStatus, !message.text.isEmpty {
                        Text(tool).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .tone(.panel)
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UnevenRoundedRectangle(topLeadingRadius: Radius.well + 4, bottomLeadingRadius: 6,
                                               bottomTrailingRadius: Radius.well + 4, topTrailingRadius: Radius.well + 4,
                                               style: .continuous).fill(Palette.surface))
            .contextMenu {
                if !message.text.isEmpty {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var retryButton: some View {
        Button(action: onRetry) {
            Label("Try again", systemImage: "arrow.clockwise")
                .textStyle(.callout)
                .foregroundStyle(Palette.panelAccent)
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

/// Coach Markdown with a blinking caret while the reply streams (steady with Reduce Motion).
private struct ReplyText: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let isStreaming: Bool

    var body: some View {
        if isStreaming && !reduceMotion {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let on = Int(context.date.timeIntervalSinceReferenceDate * 2).isMultiple(of: 2)
                styled(caretVisible: on)
            }
        } else {
            styled(caretVisible: isStreaming)
        }
    }

    private func styled(caretVisible: Bool) -> some View {
        let body = Text(CoachText.render(text))
        let caret = Text(verbatim: isStreaming ? "\u{258D}" : "").foregroundStyle(caretVisible ? Palette.panelAccent : Color.clear)
        return Text("\(body)\(caret)")
            .textStyle(.body)
            .foregroundStyle(Palette.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(CoachText.render(text)))
    }
}

private struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                .textStyle(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .accessibilityLabel(copied ? "Copied" : "Copy reply")
        .accessibilityIdentifier("coach.copy")
    }
}

/// Shown under a failed reply when the coach can't be reached: the deterministic numbers.
private struct UnreachableCard: View {
    let snapshot: TodaySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("While the coach is away").textStyle(.headline)
            Text(snapshot.line).textStyle(.body).foregroundStyle(.secondary)
            if snapshot.estimatedKcal > 0 {
                HStack(spacing: Space.xs) {
                    ProvenanceTag(provenance: .estimated)
                    Text("Includes estimated meals.").textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .tone(.panel)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        .accessibilityIdentifier("coach.unreachable")
    }
}
