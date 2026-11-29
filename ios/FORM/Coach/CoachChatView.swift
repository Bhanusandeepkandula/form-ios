import SwiftUI
import FormCore

/// Streaming chat with cancel, retry, suggestion chips and inline proposals.
struct CoachChatView: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let host: CoachHost
    let snapshot: TodaySnapshot

    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    private var session: CoachSession { ai.coach }

    private let suggestions = [
        "How am I doing today?",
        "Swap tonight's dinner for something cheaper",
        "I slept four hours, what should I change?",
        "I missed yesterday's workout",
    ]

    /// The last reply failed because the backend was unreachable.
    private var backendUnreachable: Bool {
        guard let last = session.messages.last, last.role == .assistant, last.status == .failed else { return false }
        return last.isConnectivityFailure == true
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    header
                    ForEach(session.messages) { message in
                        MessageRow(message: message, host: host, onRetry: { retry(message.id) })
                            .id(message.id)
                    }
                    if backendUnreachable {
                        UnreachableCard(snapshot: snapshot)
                    }
                    if session.messages.isEmpty || session.messages.last?.status == .complete {
                        SuggestionChips(suggestions: session.messages.isEmpty ? suggestions : Array(suggestions.prefix(2))) { text in
                            send(text)
                        }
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
        VStack(alignment: .leading, spacing: Space.xs) {
            DemoBanner()
            Text("Replies are written by AI. Numbers come from your logs and FORM's estimates, and nothing changes until you accept.")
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
        Task {
            // A consent given a moment ago must reach the server before the message does.
            await ai.ensureConsentSynced()
            session.send(trimmed)
        }
    }

    private func retry(_ id: UUID) {
        Task {
            await ai.ensureConsentSynced()
            session.retry(id)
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

private struct MessageRow: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.surfaceTone) private var tone
    let message: ChatMessage
    let host: CoachHost
    let onRetry: @MainActor () -> Void

    var body: some View {
        switch message.role {
        case .user: userBubble
        case .assistant: assistantReply
        }
    }

    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(message.text)
                .textStyle(.body)
                .foregroundStyle(tone.ink)
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(tone.unselected))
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

    private var assistantReply: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !message.text.isEmpty {
                Text(CoachText.render(message.text))
                    .textStyle(.body)
                    .foregroundStyle(tone.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if message.status == .streaming {
                HStack(spacing: Space.xs) {
                    ProgressView().tint(tone.ink2).controlSize(.small)
                    Text(message.toolStatus ?? (message.text.isEmpty ? "Thinking" : "Writing"))
                        .textStyle(.footnote)
                        .foregroundStyle(tone.ink2)
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(message.proposalIDs, id: \.self) { id in
                if let record = ai.coach.record(for: id) {
                    ProposalCardView(record: record,
                                     onAccept: { accept(id) },
                                     onReject: { Task { await ai.rejectProposal(id) } })
                }
            }
            switch message.status {
            case .failed:
                VStack(alignment: .leading, spacing: Space.xs) {
                    Notice(text: message.errorMessage ?? "The coach couldn't reply.", isAttention: true)
                    retryButton
                }
            case .cancelled:
                HStack(spacing: Space.s) {
                    Text("Stopped").textStyle(.footnote).foregroundStyle(tone.ink2)
                    retryButton
                }
            default:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var retryButton: some View {
        Button(action: onRetry) {
            Label("Try again", systemImage: "arrow.clockwise")
                .textStyle(.callout)
                .foregroundStyle(tone.ink)
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ai.coach.isStreaming)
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

private struct SuggestionChips: View {
    let suggestions: [String]
    let onPick: @MainActor (String) -> Void

    var body: some View {
        FlowLayout(spacing: Space.xs) {
            ForEach(suggestions, id: \.self) { text in
                ChoiceChip(title: text, isSelected: false) { onPick(text) }
                    .accessibilityHint("Sends this to the coach")
            }
        }
        .padding(.top, Space.xs)
        .accessibilityIdentifier("coach.suggestions")
    }
}

/// Shown under a failed reply when the server can't be reached: the deterministic numbers.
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
