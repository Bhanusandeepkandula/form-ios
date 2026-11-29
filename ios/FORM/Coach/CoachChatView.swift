import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import FormCore

/// The coach when it can reply. Layout: the canvas carries the hello (illustration,
/// title, today's three numbers) and a white sheet rises with the conversation. The person's
/// messages are accent bubbles; the coach's are ink text with native cards (CoachBlockViews).
/// The composer (photo, text, send) is a bottom bar: above the tab bar with the keyboard down,
/// directly above the keyboard when it is up.
/// `.backend` talks to FORM's server (proposals included); `.direct` uses the person's own
/// OpenAI key and gives advice only. A meal photo runs the scan and comes back as a meal card.
struct CoachChatView: View {
    enum Mode {
        case backend
        /// Carries the context pack, already filtered by the person's sharing choices.
        case direct(CoachContext)
    }

    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let host: CoachHost
    let snapshot: TodaySnapshot
    var mode: Mode = .backend

    @State private var draft = ""
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var reviewing: ReviewItem?
    /// The newest message is on screen. Streaming text only follows the bottom while it is,
    /// so scrolling up to reread never gets yanked down; otherwise a jump button shows.
    @State private var atBottom = true
    @FocusState private var composerFocused: Bool

    private struct ReviewItem: Identifiable {
        let id = UUID()
        let meal: CoachBlock.Meal
    }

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
        VStack(spacing: 0) {
            if session.messages.isEmpty {
                hello.transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            sheet
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: session.messages.isEmpty)
        // Canvas above, white below: the composer and the tab bar sit on the same white as the
        // chat sheet instead of a band of canvas colour.
        .background {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    Palette.canvas.frame(height: geo.size.height * 0.5)
                    Palette.surface
                }
            }
            .ignoresSafeArea()
        }
        .tone(.canvas)
        .bottomBar { composer }
        // The bar sits on the white sheet (pre-iOS 26 `bottomBar` paints this tone behind it).
        .tone(.panel)
        // One haptic when a reply lands: a tap when it finishes, an error when it fails.
        .onChange(of: session.messages.last?.status) { old, new in
            guard old == .streaming else { return }
            if new == .complete { Haptics.tap() } else if new == .failed { Haptics.error() }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onCapture: { data in
                showCamera = false
                scan(data)
            }, onCancel: { showCamera = false })
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showLibrary, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { scan(data) }
                pickerItem = nil
            }
        }
        .sheet(item: $reviewing) { item in
            NavigationStack {
                ScanReviewView(result: CoachPhotoScan.scanResult(from: item.meal), preview: nil, onSave: { meal in
                    // Save already played press; a second haptic on the same tap would stack.
                    ScanHost.live(model: model, context: context).save(meal)
                    reviewing = nil
                }, onRetake: { reviewing = nil })
                .navigationTitle("Review meal")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { Haptics.tap(); reviewing = nil } }
                }
            }
            .formSheetStyle()
        }
    }

    // MARK: Hello (empty chat)

    private var hello: some View {
        VStack(spacing: Space.s) {
            if !composerFocused {
                Image("Scenes/coach-hello")
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .accessibilityHidden(true)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
            Text("Ask your coach")
                .textStyle(.title)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            CoachTodayStrip(snapshot: snapshot)
            DemoBanner()
        }
        .padding(.horizontal, Space.gutter)
        .padding(.bottom, Space.l)
        .readableWidth()
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: composerFocused)
    }

    // MARK: Sheet

    private var sheet: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if session.messages.isEmpty {
                        PromptGrid(prompts: CoachPrompt.all) { Haptics.selection(); send($0.text) }
                    } else {
                        transcript
                    }
                    if unreachable {
                        CoachTodayStrip(snapshot: snapshot, identifier: "coach.unreachable").tone(.canvas)
                            .padding(.vertical, Space.xs)
                            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.canvas))
                    }
                    Text("FORM's coach can be wrong and isn't medical advice.")
                        .textStyle(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("coach.disclaimer")
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.l)
                .padding(.bottom, Space.m)
                .readableWidth()
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(session.messages.isEmpty ? .top : .bottom)
            .dismissesKeyboardOnTap()
            .funFactFooter(.coach)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
                return visibleBottom >= geometry.contentSize.height - 120
            } action: { _, isAtBottom in
                atBottom = isAtBottom
            }
            // A new message (sent or arriving) always comes into view; streamed text and cards
            // follow without animation, and only while the bottom is already showing.
            .onChange(of: session.messages.count) { scrollToBottom(proxy) }
            .onChange(of: session.messages.last?.text) { if atBottom { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: session.messages.last?.cards.count) { if atBottom { scrollToBottom(proxy) } }
            // A finished reply adds its actions and next-question chips under the text.
            .onChange(of: session.messages.last?.status) { if atBottom { scrollToBottom(proxy) } }
            .onChange(of: composerFocused) { _, focused in if focused { scrollToBottom(proxy) } }
            .overlay(alignment: .bottom) {
                if !atBottom && !session.messages.isEmpty {
                    jumpToBottomButton { Haptics.tap(); scrollToBottom(proxy) }
                        .padding(.bottom, Space.s)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: atBottom)
        }
        .tone(.panel)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
                .fill(Palette.surface)
                .ignoresSafeArea(edges: .bottom)
        )
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous))
    }

    /// Round button that brings the newest message back, shown while scrolled up.
    private func jumpToBottomButton(_ action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Label("Jump to latest", systemImage: "arrow.down")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Size.minTouch, height: Size.minTouch)
                .background(Circle().fill(Palette.surface))
                .overlay(Circle().strokeBorder(Palette.hairline))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.scrollToBottom")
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
        LazyVStack(alignment: .leading, spacing: Space.l) {
            let lastID = session.messages.last?.id
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: Space.m) {
                    if row.layout.showsDayDivider {
                        DayDivider(date: row.message.createdAt)
                    }
                    MessageRow(message: row.message, host: host, isStreaming: session.isStreaming,
                               startsRun: row.layout.startsRun, isLatest: row.id == lastID,
                               onRetry: { retry(row.message.id) }, onReply: { send($0) },
                               onReviewMeal: { reviewing = ReviewItem(meal: $0) },
                               suggestions: row.id == lastID ? nextPrompts : [])
                }
                .id(row.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: session.messages.count)
    }

    /// Starter prompts not asked yet, offered as chips under the newest reply. Skipped when the
    /// reply brings its own quick replies or a plan change to decide on.
    private var nextPrompts: [CoachPrompt] {
        guard let last = session.messages.last, last.role == .assistant, last.status == .complete,
              last.proposalIDs.isEmpty else { return [] }
        let hasOwnReplies = last.cards.contains { block in
            switch block {
            case .choices, .followUps: true
            default: false
            }
        }
        guard !hasOwnReplies else { return [] }
        let asked = Set(session.messages.filter { $0.role == .user }.map(\.text))
        return Array(CoachPrompt.all.filter { !asked.contains($0.text) }.prefix(3))
    }

    // MARK: Composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            Menu {
                Button("Take a photo", systemImage: "camera") { Haptics.tap(); showCamera = true }
                    .disabled(!CameraPicker.isAvailable)
                    .accessibilityIdentifier("coach.attach.camera")
                Button("Choose a photo", systemImage: "photo.on.rectangle") { Haptics.tap(); showLibrary = true }
                    .accessibilityIdentifier("coach.attach.library")
            } label: {
                Label("Add a meal photo", systemImage: "camera.fill")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .background(Circle().fill(Palette.elevated))
                    .contentShape(Circle())
            }
            .disabled(session.isStreaming)
            .accessibilityHint("Scans the meal and shows an estimate to review")
            .accessibilityIdentifier("coach.attach")

            HStack(alignment: .bottom, spacing: 0) {
                TextField("Message", text: $draft, axis: .vertical)
                    .textStyle(.body)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit {
                        guard canSend else { return }
                        Haptics.press()
                        send(draft)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.leading, Space.m)
                    .padding(.vertical, Space.s - 1)
                    .accessibilityLabel("Message the coach")
                    .accessibilityIdentifier("coach.input")
                if !session.isStreaming {
                    VoiceInputButton(text: $draft)
                        .accessibilityIdentifier("coach.mic")
                }
                sendButton
            }
            .frame(minHeight: Size.minTouch)
            .background(RoundedRectangle(cornerRadius: Size.minTouch / 2, style: .continuous).fill(Palette.elevated))
        }
        .padding(.top, Space.xs)
        .readableWidth()
        .tone(.panel)
        .tint(Palette.panelAccent)
    }

    private static let stopInputLabels: [String] = ["Stop", "Stop reply"]
    private static let sendInputLabels: [String] = ["Send"]

    /// Send, then Stop while a reply streams. The symbol morphs between the two.
    private var sendButton: some View {
        let streaming = session.isStreaming
        let enabled = streaming || canSend
        return Button {
            Haptics.press()
            if streaming { session.cancel() } else { send(draft) }
        } label: {
            Label(streaming ? "Stop reply" : "Send", systemImage: streaming ? "stop.fill" : "arrow.up")
                .labelStyle(.iconOnly)
                .font(.body.weight(.bold))
                .foregroundStyle(enabled ? Palette.onPanelAccent : Palette.inkTertiary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .background(Circle().fill(enabled ? Palette.panelAccent : Palette.hairline))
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
        switch mode {
        case .backend:
            let lite = ai.openAI.isLite
            Task {
                // A consent given a moment ago must reach the server before the message does.
                await ai.ensureConsentSynced()
                ai.coach.send(trimmed, lite: lite)
            }
        case .direct(let context):
            ai.directCoach.send(trimmed, context: context)
        }
    }

    private func retry(_ id: UUID) {
        switch mode {
        case .backend:
            let lite = ai.openAI.isLite
            Task {
                await ai.ensureConsentSynced()
                ai.coach.retry(id, lite: lite)
            }
        case .direct(let context):
            ai.directCoach.retry(id, context: context)
        }
    }

    private func scan(_ photo: Data) {
        let services = ai
        session.scanPhoto(photo) { try await services.scanMealPhoto($0) }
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
    let pastel: Pastel
    /// Four words at most.
    let title: String
    /// What's sent to the coach.
    let text: String

    static let all = [
        CoachPrompt(id: "eat", symbol: "fork.knife", pastel: .peach, title: "What to eat now", text: "What should I eat now?"),
        CoachPrompt(id: "track", symbol: "chart.bar.fill", pastel: .sky, title: "How's my week", text: "How did my week go across steps, food, water, exercise and sleep?"),
        CoachPrompt(id: "workout", symbol: "flame.fill", pastel: .lemon, title: "Adjust my workout", text: "How should I adjust today's workout?"),
        CoachPrompt(id: "sleep", symbol: "moon.zzz.fill", pastel: .lilac, title: "Sleep tips", text: "Any sleep tips for tonight?"),
    ]
}

/// Four suggestions as big pastel tiles, two per row (one per row at accessibility text sizes).
/// Pastels keep ink text in both modes, like the tracker cards.
private struct PromptGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let prompts: [CoachPrompt]
    let onPick: @MainActor (CoachPrompt) -> Void

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Space.s), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: Space.s) {
            ForEach(prompts) { prompt in
                Button { onPick(prompt) } label: {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Image(systemName: prompt.symbol)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(.white.opacity(0.7)))
                        Spacer(minLength: 0)
                        Text(prompt.title)
                            .textStyle(.headline)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(prompt.pastel.color))
                    .environment(\.colorScheme, .light)
                    .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: ChatMessage
    let host: CoachHost
    let isStreaming: Bool
    /// First coach message in a run: shows the avatar.
    let startsRun: Bool
    /// The newest message: a finished reply shows Copy and Share, and its quick replies work.
    let isLatest: Bool
    let onRetry: @MainActor () -> Void
    let onReply: @MainActor (String) -> Void
    let onReviewMeal: @MainActor (CoachBlock.Meal) -> Void
    /// Chips for what to ask next, shown under the newest finished reply.
    var suggestions: [CoachPrompt] = []

    var body: some View {
        switch message.role {
        case .user: userBubble
        case .assistant: coachReply
        }
    }

    /// Accent bubble on the right, at most 80 % of the width.
    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Label {
                Text(message.text).textStyle(.body)
            } icon: {
                if message.isPhoto == true { Image(systemName: "camera.fill") }
            }
            .labelStyle(BubbleLabelStyle(showsIcon: message.isPhoto == true))
            .foregroundStyle(Palette.onPanelAccent)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s - 2)
            .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.panelAccent))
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
        .accessibilityLabel(message.isPhoto == true ? "You sent a meal photo" : "You said, \(message.text)")
        .accessibilityAction(named: "Copy") { UIPasteboard.general.string = message.text }
    }

    /// Ink text on the white sheet with a small avatar, then the cards.
    private var coachReply: some View {
        HStack(alignment: .top, spacing: Space.s) {
            CoachAvatar()
                .opacity(startsRun ? 1 : 0)
            VStack(alignment: .leading, spacing: Space.s) {
                if !message.text.isEmpty {
                    CoachReplyText(text: message.text,
                                   showsCursor: message.status == .streaming && message.toolStatus == nil)
                        .contentShape(.contextMenuPreview, Rectangle())
                        .contextMenu { MessageMenu(text: message.text) }
                        .accessibilityAction(named: "Copy") { UIPasteboard.general.string = message.text }
                }
                if message.status == .streaming, message.text.isEmpty || message.toolStatus != nil {
                    TypingIndicator(status: message.toolStatus)
                }

                if !message.cards.isEmpty {
                    CoachBlocksView(blocks: message.cards, isLatest: isLatest && !isStreaming,
                                    onReply: onReply, onReviewMeal: onReviewMeal)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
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
                    HStack(alignment: .center, spacing: Space.s) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Palette.attention)
                        Text(errorText)
                            .textStyle(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if message.isPhoto != true { retryButton }
                    }
                    .padding(.leading, Space.s)
                    .padding(.vertical, Space.xxs)
                    .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
                case .cancelled:
                    HStack(spacing: Space.s) {
                        Text("Stopped").textStyle(.footnote).foregroundStyle(.secondary)
                        retryButton
                    }
                case .complete:
                    if isLatest && !message.text.isEmpty {
                        ReplyActions(text: message.text)
                    }
                    if isLatest && !isStreaming && !suggestions.isEmpty {
                        NextPrompts(prompts: suggestions, onPick: onReply)
                    }
                case .streaming:
                    EmptyView()
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: message.cards.count)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// The failure line. "Try again." is dropped where the Retry button already says it.
    private var errorText: String {
        let text = message.errorMessage ?? "The coach couldn't reply."
        guard message.isPhoto != true, text.hasSuffix(" Try again.") else { return text }
        return String(text.dropLast(" Try again.".count))
    }

    private var retryButton: some View {
        Button {
            Haptics.tap()
            onRetry()
        } label: {
            Label("Retry", systemImage: "arrow.clockwise")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.s)
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isStreaming)
        .accessibilityIdentifier("coach.retry")
    }

    /// The Accept button plays the press; success once the change is applied, error if it is not.
    private func accept(_ id: String) {
        Task {
            let outcome = await ai.acceptProposal(id)
            if case .accepted(let proposal, let plan) = outcome {
                let report = host.applyProposal(proposal, plan)
                ai.coach.setStatus(id, .accepted, note: report.note)
                Haptics.success()
            } else {
                Haptics.error()
            }
        }
    }
}

/// The photo bubble shows a camera symbol before its text; plain bubbles show text only.
private struct BubbleLabelStyle: LabelStyle {
    let showsIcon: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xs) {
            if showsIcon { configuration.icon }
            configuration.title
        }
    }
}

/// The coach's small mark beside the first message of a run.
private struct CoachAvatar: View {
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 28

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Palette.onPanelAccent)
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.panelAccent))
            .accessibilityHidden(true)
    }
}

/// Long-press menu on any message.
private struct MessageMenu: View {
    let text: String

    var body: some View {
        Button("Copy", systemImage: "doc.on.doc") {
            Haptics.tap()
            UIPasteboard.general.string = text
        }
        ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
    }
}

/// Three soft dots breathing in turn while the coach thinks (or what it's checking); still
/// with Reduce Motion.
private struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var status: String?

    var body: some View {
        HStack(spacing: Space.xs) {
            Image("Scenes/coach-thinking")
                .resizable()
                .scaledToFit()
                .frame(height: 44)
                .accessibilityHidden(true)
            if reduceMotion {
                dots(active: nil)
            } else {
                PhaseAnimator([0, 1, 2]) { phase in
                    dots(active: phase)
                } animation: { _ in
                    .easeInOut(duration: 0.45)
                }
            }
            if let status {
                Text(status).textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status ?? "Coach is typing")
        .accessibilityIdentifier("coach.typing")
    }

    private func dots(active: Int?) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Palette.panelAccent)
                    .frame(width: 7, height: 7)
                    .opacity(active == nil || active == index ? 0.9 : 0.3)
            }
        }
    }
}

/// What to ask next, as chips under the newest reply. A tap sends the prompt.
private struct NextPrompts: View {
    let prompts: [CoachPrompt]
    let onPick: @MainActor (String) -> Void

    var body: some View {
        FlowLayout(spacing: Space.xs) {
            ForEach(prompts) { prompt in
                ChoiceChip(title: prompt.title, isSelected: false) { onPick(prompt.text) }
                    .accessibilityHint("Sends this to the coach")
                    .accessibilityIdentifier("coach.next.\(prompt.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ask next")
        .accessibilityIdentifier("coach.next")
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
            .accessibilityIdentifier("coach.copy")

            ShareLink(item: text) {
                Label("Share reply", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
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
        Haptics.tap()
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
            .textStyle(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xxs)
            .accessibilityAddTraits(.isHeader)
    }
}
