import SwiftUI
import SwiftData
import FormCore

/// The Coach tab. The route comes first (`AIServices.route`): FORM's server, the person's own
/// OpenAI key, or neither. Then, in order: key setup (neither), signed out (server only), AI
/// sharing not allowed, offline, ready. Offline and unreachable show today's numbers from
/// FormCore, never a dead end.
struct CoachView: View {
    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \WeightLog.date) private var weightLogs: [WeightLog]
    // The context pack covers 28 days; older logs are never read here.
    @Query private var water: [WaterLog]
    @Query private var workouts: [WorkoutSessionRecord]
    @Query private var sleep: [SleepEntry]

    let host: CoachHost
    /// Set when Coach is shown as its own full-screen chat (from the round Coach button).
    var onClose: (@MainActor () -> Void)? = nil

    init(host: CoachHost, onClose: (@MainActor () -> Void)? = nil) {
        self.host = host
        self.onClose = onClose
        let since = Calendar.current.date(byAdding: .day, value: -29, to: .now) ?? .distantPast
        _water = Query(filter: #Predicate<WaterLog> { $0.date >= since })
        _workouts = Query(filter: #Predicate<WorkoutSessionRecord> { $0.startedAt >= since })
        _sleep = Query(filter: #Predicate<SleepEntry> { $0.night >= since })
    }

    @Environment(\.modelContext) private var context

    @State private var sheet: CoachSheet?
    @State private var route: CoachRoute?
    @State private var confirmDelete = false

    /// One presentation at a time.
    enum CoachSheet: String, Identifiable {
        /// `diagnostics` is reachable only from the debug menu.
        case chats, keySettings, privacy, diagnostics
        var id: String { rawValue }
    }

    /// Pages pushed from the options menu.
    enum CoachRoute: Hashable { case memory, history }

    enum Phase: Equatable { case keySetup, signedOut, needsConsent, offline, ready, direct }

    private var phase: Phase {
        switch ai.route {
        case .needsKey:
            return .keySetup
        case .backend:
            if !ai.auth.isSignedIn { return .signedOut }
            if !ai.consent.allowsAI { return .needsConsent }
            if !ai.network.isOnline { return .offline }
            return .ready
        case .direct:
            if !ai.consent.allowsAI { return .needsConsent }
            if !ai.network.isOnline { return .offline }
            return .direct
        }
    }

    private var isChat: Bool { phase == .ready || phase == .direct }

    private var conversation: any CoachConversation {
        if ai.route == .direct { return ai.directCoach }
        return ai.coach
    }

    private var todaysMeals: [MealEntry] {
        allMeals.filter { Calendar.current.isDateInToday($0.day) }.map(\.entry)
    }

    private var snapshot: TodaySnapshot {
        TodaySnapshot(plan: model.plan, meals: todaysMeals,
                      stepsToday: model.stepsWeek.first { Calendar.current.isDateInToday($0.date) }?.value)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Coach")
                .navigationBarTitleDisplayMode(.inline)
                .canvasNavigationBar()
                .toolbar { toolbar }
                .navigationDestination(item: $route) { route in
                    switch route {
                    case .memory: MemoryView()
                    case .history: ProposalHistoryView()
                    }
                }
                .sheet(item: $sheet) { sheet in
                    sheetContent(sheet)
                }
                .confirmationDialog("Delete this chat?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete chat", role: .destructive) {
                        Haptics.warning()
                        deleteCurrentChat()
                    }
                        .accessibilityIdentifier("coach.clear.confirm")
                } message: {
                    Text("It's removed from this iPhone.")
                }
        }
        .task(id: syncKey) {
            try? await Task.sleep(for: .seconds(2)) // settle while the user is still typing or logging
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .keySetup:
            CoachKeySetupView()
        case .signedOut:
            CoachSignInView(onUseKey: { sheet = .keySettings })
        case .needsConsent:
            AIConsentView()
        case .offline:
            CoachFallbackView(snapshot: snapshot, reason: .offline)
        case .ready:
            CoachChatView(host: host, snapshot: snapshot, mode: .backend)
        case .direct:
            CoachChatView(host: host, snapshot: snapshot, mode: .direct(directContext))
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Haptics.tap()
                    onClose()
                } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(Palette.onCanvas)
                }
                .accessibilityLabel("Close coach")
                .accessibilityIdentifier("coach.close")
            }
        }
        if isChat {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Haptics.tap()
                    sheet = .chats
                } label: {
                    Label("Chats", systemImage: "bubble.left.and.bubble.right")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Palette.onCanvas)
                }
                .accessibilityLabel("Chats")
                .accessibilityIdentifier("coach.chats")
            }
        }
        ToolbarItem(placement: .principal) {
            HStack(spacing: Space.xs) {
                Text("Coach")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                if isChat {
                    CoachModePill(isDirect: phase == .direct)
                }
            }
        }
        if isChat {
            ToolbarItem(placement: .topBarTrailing) {
                let isNew = conversation.messages.isEmpty
                Button {
                    Haptics.press()
                    conversation.startNewConversation()
                } label: {
                    Label("New chat", systemImage: "square.and.pencil")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(isNew ? Palette.onCanvasSecondary : Palette.onCanvas)
                }
                .disabled(isNew)
                .accessibilityLabel("New chat")
                .accessibilityIdentifier("coach.newChat")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if ai.route == .backend && ai.auth.isSignedIn {
                    Button("Memory", systemImage: "brain") { Haptics.tap(); route = .memory }
                        .accessibilityIdentifier("coach.memory")
                }
                if ai.route == .backend {
                    Button("History", systemImage: "clock.arrow.circlepath") { Haptics.tap(); route = .history }
                        .accessibilityIdentifier("coach.history")
                }
                Button("Privacy", systemImage: "hand.raised") { Haptics.tap(); sheet = .privacy }
                    .accessibilityIdentifier("coach.privacy")
                Button("OpenAI key", systemImage: "key") { Haptics.tap(); sheet = .keySettings }
                    .accessibilityIdentifier("coach.keySettings")
                #if DEBUG
                Button("API diagnostics", systemImage: "stethoscope") { Haptics.tap(); sheet = .diagnostics }
                #endif
                if isChat {
                    Divider()
                    Button("Delete this chat", systemImage: "trash", role: .destructive) { Haptics.tap(); confirmDelete = true }
                        .disabled(conversation.isStreaming || conversation.chats.currentID == nil)
                        .accessibilityIdentifier("coach.clear")
                }
            } label: {
                // Glass toolbar buttons carry unenclosed symbols (DESIGN.md §4). The title stays
                // for VoiceOver and Voice Control.
                Label("Coach options", systemImage: menuSymbol)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Palette.onCanvas)
            }
            .accessibilityLabel("Coach options")
            .accessibilityIdentifier("coach.menu")
        }
    }

    private var menuSymbol: String {
        if #available(iOS 26.0, *) { return "ellipsis" }
        return "ellipsis.circle"
    }

    @ViewBuilder
    private func sheetContent(_ sheet: CoachSheet) -> some View {
        switch sheet {
        case .chats:
            NavigationStack {
                CoachChatsView(store: conversation.chats,
                               onOpen: { conversation.openChat($0) },
                               onDelete: { conversation.deleteChat($0) })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done", action: dismissSheet) }
                    }
            }
            .formSheet()
        case .keySettings:
            NavigationStack {
                OpenAIKeySettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done", action: dismissSheet) }
                    }
            }
            .formSheet()
        case .privacy:
            NavigationStack {
                PrivacyCenterView(host: host.privacy)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done", action: dismissSheet) }
                    }
            }
            .formSheet()
        case .diagnostics:
            #if DEBUG
            NavigationStack { APIDiagnosticsView() }
            #else
            EmptyView()
            #endif
        }
    }

    private func dismissSheet() {
        Haptics.press()
        sheet = nil
    }

    private func deleteCurrentChat() {
        guard let id = conversation.chats.currentID else { return }
        conversation.deleteChat(id)
    }

    /// Everything the consent-gated sync depends on. A change re-runs the sync.
    private struct SyncKey: Equatable {
        var profile: Profile?
        var meals: [MealEntry]
        var steps: Double?
        var weightKg: Double?
        var waterMl: Double
        var exerciseMinutes: Double
        var sleepMinutes: Double?
        var consent: AIConsent
        var signedIn: Bool
        var online: Bool
    }

    /// The context pack for the on-device coach, filtered by the person's sharing choices.
    private var directContext: CoachContext {
        CoachContext.make(model: model, consent: ai.consent.consent, meals: allMeals, weighIns: weightLogs, water: water,
                          workouts: workouts, sleep: sleep)
    }

    /// Today's water, completed exercise and last night's sleep, for the server's daily summary.
    private var todayTotals: (water: Double, exercise: Double, sleep: Double?) {
        let calendar = Calendar.current, demo = model.isDemo
        let drunk = water.filter { $0.isDemo == demo && calendar.isDateInToday($0.date) }.map(\.ml).reduce(0, +)
        let exercise = workouts.filter { $0.isDemo == demo && $0.status == .completed && calendar.isDateInToday($0.startedAt) }
            .compactMap { w in w.endedAt.map { max(0, $0.timeIntervalSince(w.startedAt) - w.pausedSeconds) / 60 } }.reduce(0, +)
        let night = sleep.filter { $0.isDemo == demo && calendar.isDateInToday($0.night) }.compactMap(\.asleepMinutes).max()
        return (drunk, exercise, night)
    }

    private var todaysWeight: WeightLog? {
        weightLogs.last { $0.supersededBy == nil && Calendar.current.isDateInToday($0.date) }
    }

    private var syncKey: SyncKey {
        let totals = todayTotals
        return SyncKey(profile: model.profile, meals: todaysMeals, steps: snapshot.stepsToday, weightKg: todaysWeight?.kg,
                       waterMl: totals.water, exerciseMinutes: totals.exercise, sleepMinutes: totals.sleep,
                       consent: ai.consent.consent, signedIn: ai.auth.isSignedIn, online: ai.network.isOnline)
    }

    private func sync() async {
        let weight = todaysWeight.map { (kg: $0.kg, fromHealth: $0.sourceRaw == WeightLog.Source.healthKit.rawValue) }
        let totals = todayTotals
        await ai.syncCoachData(profile: model.profile, mealsToday: todaysMeals, stepsToday: snapshot.stepsToday,
                               weightToday: weight, waterMl: totals.water, exerciseMinutes: totals.exercise,
                               sleepMinutes: totals.sleep, isDemo: model.isDemo)
    }
}

/// Which coach is answering. Tap for the one-line rule that comes with it.
private struct CoachModePill: View {
    let isDirect: Bool
    @State private var showInfo = false

    private var title: String { isDirect ? "Your key" : "FORM" }
    private var detail: String {
        isDirect ? "Advice only, your plan stays as you set it." : "Nothing changes until you accept."
    }

    var body: some View {
        Button {
            Haptics.tap()
            showInfo = true
        } label: {
            Text(title)
                .textStyle(.caption)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Palette.onCanvas)
                .padding(.horizontal, Space.xs)
                .padding(.vertical, 3)
                // Outline, not a fill: the text sits on the canvas itself so it keeps full contrast.
                .background(Capsule().strokeBorder(Palette.onCanvas.opacity(0.5)))
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showInfo) {
            Label(detail, systemImage: isDirect ? "key" : "sparkles")
                .textStyle(.callout)
                .foregroundStyle(Palette.ink)
                .padding(Space.m)
                .frame(idealWidth: 280)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel("\(title). \(detail)")
        .accessibilityHint("Shows what this mode means")
        .accessibilityIdentifier("coach.ready")
    }
}
