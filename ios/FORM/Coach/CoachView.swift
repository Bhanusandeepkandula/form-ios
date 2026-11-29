import SwiftUI
import SwiftData
import FormCore

/// The Coach tab. One of five states, checked in this order:
/// no backend in this build, signed out, AI sharing not allowed, offline, ready.
/// Offline and unreachable show today's numbers from FormCore, never a dead end.
struct CoachView: View {
    @Environment(AIServices.self) private var ai
    @Environment(AppModel.self) private var model
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \WeightLog.date) private var weightLogs: [WeightLog]

    let host: CoachHost

    @State private var showPrivacy = false
    @State private var showHistory = false
    @State private var showMemory = false
    #if DEBUG
    @State private var showDiagnostics = false
    #endif

    enum Phase: Equatable { case notConfigured, signedOut, needsConsent, offline, ready }

    private var phase: Phase {
        if !ai.isConfigured { return .notConfigured }
        if !ai.auth.isSignedIn { return .signedOut }
        if !ai.consent.allowsAI { return .needsConsent }
        if !ai.network.isOnline { return .offline }
        return .ready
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
                .sheet(isPresented: $showPrivacy) {
                    NavigationStack {
                        PrivacyCenterView(host: host.privacy)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) { Button("Done") { showPrivacy = false } }
                            }
                    }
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
        case .notConfigured:
            CoachFallbackView(snapshot: snapshot, reason: .notConfigured)
        case .signedOut:
            CoachSignInView()
        case .needsConsent:
            AIConsentView()
        case .offline:
            CoachFallbackView(snapshot: snapshot, reason: .offline)
        case .ready:
            CoachChatView(host: host, snapshot: snapshot)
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
                if ai.auth.isSignedIn {
                    Button("New conversation", systemImage: "square.and.pencil") { ai.coach.startNewConversation() }
                        .disabled(ai.coach.isStreaming || ai.coach.messages.isEmpty)
                }
                Button("Suggestion history", systemImage: "clock.arrow.circlepath") { showHistory = true }
                if ai.auth.isSignedIn {
                    Button("Coach memory", systemImage: "brain") { showMemory = true }
                }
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
