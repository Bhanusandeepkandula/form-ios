import SwiftUI
import SwiftData
import PhotosUI
import FormCore

/// The You tab: who you are, your streak, your goals, your journey and every setting.
/// Owns the tab's NavigationStack and the journey deep-link requests (weigh-in, weekly review).
struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightLog.date) private var logs: [WeightLog]
    @State private var path: [YouRoute] = []
    @State private var steps: [DatedValue] = []
    @State private var showAddWeight = false

    enum YouRoute: Hashable {
        case weight, measurements, photos, journal, review, history
        case health, reminders, openAIKey, aiSharing, privacy, account
    }

    @AppStorage(StepGoal.storageKey) private var stepGoal: Double = DailyInsights.defaultStepGoal
    private var latestKg: Double? { logs.last(where: { $0.supersededBy == nil })?.kg ?? model.profile?.weightKg }

    private var currentLogs: [WeightLog] { logs.filter { $0.supersededBy == nil } }

    /// Start from the profile (or the first weigh-in), now from the latest weigh-in. With no
    /// weight at all the figure stays neutral.
    private var figureStart: BodySize? {
        guard let kg = model.profile?.weightKg ?? currentLogs.first?.kg else { return nil }
        return BodySize(heightCm: model.profile?.heightCm, weightKg: kg)
    }

    private var figureNow: BodySize {
        BodySize(heightCm: model.profile?.heightCm, weightKg: currentLogs.last?.kg ?? figureStart?.weightKg)
    }

    var body: some View {
        NavigationStack(path: $path) {
            // One stack so every section sits the same `Space.xl` apart.
            ScreenScroll(funFact: .you) {
                VStack(alignment: .leading, spacing: Space.xl) {
                    DemoBanner()
                    YouHeader(steps: steps, figureStart: figureStart, figureNow: figureNow)
                    VStack(alignment: .leading, spacing: Space.m) {
                        StreakCalendar(steps: steps, goal: stepGoal)
                        streakCard
                    }
                    goals
                    journey
                    settings
                }
            } content: {
                EmptyView()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: YouRoute.self) { destination($0) }
            .accessibilityIdentifier("you.screen")
        }
        .task(id: model.isDemo) { await loadSteps() }
        .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
            switch request {
            case .weighIn:
                _ = PlatformRouter.shared.consumeRequest()
                showAddWeight = true
            case .weeklyReview:
                _ = PlatformRouter.shared.consumeRequest()
                path = [.review]
            case .notificationSettings:
                _ = PlatformRouter.shared.consumeRequest()
                path = [.reminders]
            default:
                break
            }
        }
        .sheet(isPresented: $showAddWeight) {
            AddWeightSheet(lastKg: latestKg, isDemo: model.isDemo, metric: model.profile?.prefersMetric ?? true)
                .formSheetStyle(detents: [.medium, .large])
        }
    }

    // MARK: Goals

    private var goals: some View {
        let milestone = model.plan?.milestones.first { $0.percent == model.profile?.milestonePercent } ?? model.plan?.milestones.first
        let metric = model.profile?.prefersMetric ?? true
        return VStack(alignment: .leading, spacing: Space.s) {
            Text("Goals").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.m) {
                GoalTile(value: Format.number(stepGoal), label: "Daily steps") { path.append(.history) }
                    .accessibilityIdentifier("you.goal.steps")
                GoalTile(value: milestone.map { AccountFormat.weight($0.targetKg, metric: metric) } ?? "–",
                         label: "First milestone") { path.append(.weight) }
                    .accessibilityIdentifier("you.goal.milestone")
            }
        }
    }

    /// One witty, honest line about the streak.
    private var streakCard: some View {
        let streak = HistoryStats.dayStreak(steps, now: .now, calendar: .current) { $0 >= stepGoal }
        let headline: String
        let detail: String
        if steps.isEmpty {
            headline = "Your streak starts with one walk"
            detail = "Connect Apple Health below so FORM can count your steps."
        } else if streak.current > 0 {
            headline = "\(streak.current) \(streak.current == 1 ? "day" : "days") in a row. Keep the chain."
            detail = "Longest so far \(streak.longest) \(streak.longest == 1 ? "day" : "days") at \(Format.number(stepGoal)) steps."
        } else {
            headline = "Fresh start today"
            detail = "Reach \(Format.number(stepGoal)) steps to light up a big dot."
        }
        return PastelCard(streak.current > 0 ? .pistachio : .lemon) {
            Text(headline).textStyle(.headline)
            Text(detail).textStyle(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("you.streakCard")
    }

    // MARK: Journey

    private var journey: some View {
        GroupedPanel("Journey") {
            YouLinkRow(symbol: "chart.line.downtrend.xyaxis", title: "Weight trend",
                       value: latestKg.map { AccountFormat.weight($0, metric: model.profile?.prefersMetric ?? true) }) { path.append(.weight) }
                .accessibilityIdentifier("you.journey.weight")
            YouLinkRow(symbol: "ruler", title: "Body measurements") { path.append(.measurements) }
                .accessibilityIdentifier("journey.body.measurements")
            YouLinkRow(symbol: "photo.on.rectangle", title: "Progress photos") { path.append(.photos) }
                .accessibilityIdentifier("journey.body.photos")
            YouLinkRow(symbol: "heart.text.square", title: "Health journal") { path.append(.journal) }
                .accessibilityIdentifier("journey.body.journal")
            YouLinkRow(symbol: "calendar.badge.checkmark", title: "Weekly review") { path.append(.review) }
                .accessibilityIdentifier("journey.body.review")
            YouLinkRow(symbol: "calendar", title: "History") { path.append(.history) }
                .accessibilityIdentifier("journey.history")
        }
    }

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            GroupedPanel("Appearance") {
                ThemeIconPicker(selection: Binding(get: { ThemeStore.shared.theme },
                                                   set: { theme in Task { await ThemeStore.shared.select(theme) } }))
                    .padding(.vertical, Space.m)
                    .accessibilityIdentifier("you.theme")
            }

            GroupedPanel("Settings") {
                YouLinkRow(symbol: "heart", title: "Apple Health") { path.append(.health) }
                    .accessibilityIdentifier("profile.health")
                YouLinkRow(symbol: "bell", title: "Reminders") { path.append(.reminders) }
                    .accessibilityIdentifier("profile.reminders")
                UnitsRow()
                SampleDataRow()
            }

            GroupedPanel("Coach") {
                YouLinkRow(symbol: "key", title: "OpenAI key", value: ai.openAI.maskedKey ?? "Add") { path.append(.openAIKey) }
                    .accessibilityIdentifier("profile.openAIKey")
                YouLinkRow(symbol: "sparkles", title: "AI sharing", value: ai.consent.allowsAI ? "On" : "Off") { path.append(.aiSharing) }
                    .accessibilityIdentifier("you.aiSharing")
            }

            GroupedPanel("Privacy and account") {
                YouLinkRow(symbol: "hand.raised", title: "Privacy centre") { path.append(.privacy) }
                    .accessibilityIdentifier("profile.privacy")
                YouLinkRow(symbol: "person.crop.circle", title: "Account") { path.append(.account) }
                    .accessibilityIdentifier("you.account")
            }

            GroupedPanel("About") {
                YouLinkRow(symbol: "info.circle", title: "Version", value: AccountView.version, showsChevron: false, action: nil)
                    .accessibilityIdentifier("profile.version")
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: YouRoute) -> some View {
        switch route {
        case .weight: JourneyView()
        case .measurements: BodyMeasurementsView()
        case .photos: ProgressPhotosView()
        case .journal: HealthJournalView()
        case .review: WeeklyReviewView()
        case .history: HistoryView()
        case .health: HealthSourcesView()
        case .reminders: NotificationPreferencesView()
        case .openAIKey: OpenAIKeySettingsView()
        case .aiSharing: ConsentSettingsView()
        case .privacy: PrivacyCenterView(host: .live(model: model, context: context))
        case .account: AccountView()
        }
    }

    // MARK: Data

    /// A year of daily steps for the streak calendar and the header total. Days without samples
    /// are absent, never zero.
    private func loadSteps() async {
        if model.isDemo {
            steps = HistoryDemo.steps(endingAt: .now)
            return
        }
        let start = Calendar.current.date(byAdding: .day, value: -365, to: .now) ?? .now
        steps = await model.health.dailySteps(from: start, through: .now)
    }
}

/// Avatar (photo, or initials), name, member since and total steps since then.
/// Tapping the avatar picks, takes or removes the profile photo.
private struct YouHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.surfaceTone) private var tone
    let steps: [DatedValue]
    let figureStart: BodySize?
    let figureNow: BodySize
    @State private var photo: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showLibrary = false
    @State private var showCamera = false
    @State private var photoFailed = false
    @State private var confirmRemove = false

    private var name: String {
        let n = model.profile?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return n.isEmpty ? "You" : n
    }

    private var initials: String? {
        let parts = (model.profile?.name ?? "").split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined().uppercased()
        return letters.isEmpty ? nil : letters
    }

    private var since: Date { min(model.profile?.startDate ?? .now, .now) }

    private var totalSteps: Double? {
        let start = Calendar.current.startOfDay(for: since)
        let days = steps.filter { $0.date >= start }
        return days.isEmpty ? nil : days.reduce(0) { $0 + $1.value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .bottom) {
                avatarMenu
                Spacer(minLength: Space.m)
                BodyFigure(start: figureStart, current: figureNow, metric: model.profile?.prefersMetric ?? true)
                    .frame(height: 88)
                    .accessibilityIdentifier("you.bodyFigure")
            }

            Text(name)
                .textStyle(.display)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)

            HStack(alignment: .top, spacing: Space.l) {
                stat("Since", since.formatted(.dateTime.month(.abbreviated).day().year()))
                Rectangle().fill(tone.ink2).frame(width: 1, height: 40).accessibilityHidden(true)
                stat("Total steps", totalSteps.map { Format.number($0) } ?? "–")
                Spacer(minLength: 0)
            }
            DashedHairline()
        }
        .accessibilityIdentifier("you.header")
        .task { photo = await ProfilePhoto.load() }
        .photosPicker(isPresented: $showLibrary, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await save(data)
                } else {
                    Haptics.error()
                    photoFailed = true
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onCapture: { data in
                showCamera = false
                Task { await save(data) }
            }, onCancel: {
                showCamera = false
            })
            .ignoresSafeArea()
        }
        .confirmationDialog("Remove your profile photo?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove photo", role: .destructive) {
                Haptics.warning()
                ProfilePhoto.delete()
                withAnimation(.easeInOut(duration: 0.25)) { photo = nil }
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        }
        .alert("That photo couldn't be used", isPresented: $photoFailed) {
            Button("OK", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Try another one.")
        }
    }

    private var avatarMenu: some View {
        Menu {
            Button("Choose from library", systemImage: "photo.on.rectangle") {
                Haptics.tap()
                showLibrary = true
            }
            if CameraPicker.isAvailable {
                Button("Take a photo", systemImage: "camera") {
                    Haptics.tap()
                    showCamera = true
                }
            }
            if photo != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive) {
                    Haptics.tap()
                    confirmRemove = true
                }
            }
        } label: {
            avatar
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Profile photo")
        .accessibilityValue(photo == nil ? "Not set" : "Set")
        .accessibilityHint("Choose, take or remove your photo")
        .accessibilityIdentifier("you.avatar")
    }

    private var avatar: some View {
        ZStack {
            Circle().fill(tone.unselected)
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if let initials {
                Text(initials).textStyle(.title).foregroundStyle(tone.ink)
                    .transition(.opacity)
            } else {
                Image(systemName: "person.fill").font(.title).foregroundStyle(tone.ink)
                    .transition(.opacity)
            }
        }
        .frame(width: 88, height: 88)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "camera.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(tone.unselected)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tone.ink))
                .accessibilityHidden(true)
        }
        .contentShape(Circle())
    }

    /// Downscales and stores off the main actor, then fades the new photo in.
    private func save(_ data: Data) async {
        do {
            let image = try await ProfilePhoto.save(data)
            withAnimation(.easeInOut(duration: 0.25)) { photo = image }
            Haptics.success()
        } catch {
            Haptics.error()
            photoFailed = true
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
            Text(value).textStyle(.numeralMedium).foregroundStyle(tone.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A goal on the canvas: big number, short label, opens its screen.
private struct GoalTile: View {
    @Environment(\.surfaceTone) private var tone
    let value: String
    let label: String
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .top) {
                    Text(value).textStyle(.numeralMedium).foregroundStyle(tone.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(tone.ink2)
                        .accessibilityHidden(true)
                }
                Text(label).textStyle(.subheadline).foregroundStyle(tone.ink2)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(tone.unselected))
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
