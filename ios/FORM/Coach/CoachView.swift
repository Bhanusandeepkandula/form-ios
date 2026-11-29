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

    let host: CoachHost

    @State private var showPrivacy = false
    @State private var showHistory = false
    @State private var showMemory = false
    @State private var showKeySettings = false
    #if DEBUG
    @State private var showDiagnostics = false
    #endif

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
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar { toolbar }
                .navigationDestination(isPresented: $showHistory) { ProposalHistoryView() }
                .navigationDestination(isPresented: $showMemory) { MemoryView() }
                .sheet(isPresented: $showKeySettings) {
                    NavigationStack {
                        OpenAIKeySettingsView()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) { Button("Done") { showKeySettings = false } }
                            }
                    }
                    .formSheet()
                }
                .sheet(isPresented: $showPrivacy) {
                    NavigationStack {
                        PrivacyCenterView(host: host.privacy)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) { Button("Done") { showPrivacy = false } }
                            }
                    }
                    .formSheet()
                }
                #if DEBUG
                .sheet(isPresented: $showDiagnostics) { NavigationStack { APIDiagnosticsView() } }
                #endif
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
            CoachSignInView(onUseKey: { showKeySettings = true })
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
        ToolbarItem(placement: .topBarLeading) {
            Button { showPrivacy = true } label: { Image(systemName: "hand.raised") }
                .accessibilityLabel("Privacy")
                .accessibilityIdentifier("coach.privacy")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if phase == .ready || phase == .direct {
                    Button("New conversation", systemImage: "square.and.pencil") { conversation.startNewConversation() }
                        .disabled(conversation.isStreaming || conversation.messages.isEmpty)
                }
                if ai.route == .backend {
                    Button("Suggestion history", systemImage: "clock.arrow.circlepath") { showHistory = true }
                }
                if ai.route == .backend && ai.auth.isSignedIn {
                    Button("Coach memory", systemImage: "brain") { showMemory = true }
                }
                Button("OpenAI API key", systemImage: "key.fill") { showKeySettings = true }
                    .accessibilityIdentifier("coach.keySettings")
                #if DEBUG
                Button("API diagnostics", systemImage: "stethoscope") { showDiagnostics = true }
                #endif
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("Coach options")
            .accessibilityIdentifier("coach.menu")
        }
    }

    /// Everything the consent-gated sync depends on. A change re-runs the sync.
    private struct SyncKey: Equatable {
        var profile: Profile?
        var meals: [MealEntry]
        var steps: Double?
        var weightKg: Double?
        var consent: AIConsent
        var signedIn: Bool
        var online: Bool
    }

    /// Today's app data for the on-device coach, filtered by the person's sharing choices.
    private var directContext: CoachContext {
        CoachContext.make(model: model, consent: ai.consent.consent, mealsToday: todaysMeals, weighIns: weightLogs)
    }

    private var todaysWeight: WeightLog? {
        weightLogs.last { $0.supersededBy == nil && Calendar.current.isDateInToday($0.date) }
    }

    private var syncKey: SyncKey {
        SyncKey(profile: model.profile, meals: todaysMeals, steps: snapshot.stepsToday, weightKg: todaysWeight?.kg,
                consent: ai.consent.consent, signedIn: ai.auth.isSignedIn, online: ai.network.isOnline)
    }

    private func sync() async {
        let weight = todaysWeight.map { (kg: $0.kg, fromHealth: $0.sourceRaw == WeightLog.Source.healthKit.rawValue) }
        await ai.syncCoachData(profile: model.profile, mealsToday: todaysMeals, stepsToday: snapshot.stepsToday,
                               weightToday: weight, isDemo: model.isDemo)
    }
}
