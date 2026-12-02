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
    @State private var showStepGoal = false
    @State private var showEditProfile = false

    enum YouRoute: Hashable {
        case weight, measurements, photos, journal, review, history
        case health, reminders, recipePreferences, openAIKey, aiSharing, privacy, account, yourData, dataSources
    }

    @AppStorage(StepGoal.storageKey) private var stepGoal: Double = DailyInsights.defaultStepGoal
    private var latestKg: Double? { logs.last(where: { $0.supersededBy == nil })?.kg ?? model.profile?.weightKg }


    var body: some View {
        NavigationStack(path: $path) {
            // One stack so every section sits the same `Space.xl` apart.
            ScreenScroll(funFact: .you) {
                VStack(alignment: .leading, spacing: Space.l) {
                    DemoBanner()
                    YouHeader(steps: steps) { showEditProfile = true }
                    streakCard
                    goals
                    journey
                    settings
                    Text("FORM \(AccountView.version)")
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.onCanvasSecondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("profile.version")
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
        .fullScreenCover(isPresented: $showStepGoal) { StepGoalSetter().swipeDownToDismiss() }
        .sheet(isPresented: $showEditProfile) {
            if let profile = model.profile {
                NavigationStack { EditProfileSheet(profile: profile) }
                    .formSheetStyle()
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
                GoalTile(symbol: "shoeprints.fill", pastel: .mint, value: Format.number(stepGoal),
                         label: "Daily steps") { showStepGoal = true }
                    .accessibilityIdentifier("you.goal.steps")
                GoalTile(symbol: "flag.checkered", pastel: .peach,
                         value: milestone.map { AccountFormat.weight($0.targetKg, metric: metric) } ?? "–",
                         label: "First milestone") { path.append(.weight) }
                    .accessibilityIdentifier("you.goal.milestone")
            }
        }
    }

    private var streak: (current: Int, longest: Int) {
        let s = HistoryStats.dayStreak(steps, now: .now, calendar: .current) { $0 >= stepGoal }
        return (s.current, s.longest)
    }

    /// One witty, honest line about the streak.
    private var streakCard: some View {
        let streak = self.streak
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
        let metric = model.profile?.prefersMetric ?? true
        return VStack(alignment: .leading, spacing: Space.s) {
            Text("Journey").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)], spacing: Space.s) {
                JourneyTile(symbol: "chart.line.downtrend.xyaxis", pastel: .sky, title: "Weight trend",
                            value: latestKg.map { AccountFormat.weight($0, metric: metric) }) { path.append(.weight) }
                    .accessibilityIdentifier("you.journey.weight")
                JourneyTile(symbol: "ruler.fill", pastel: .lilac, title: "Measurements") { path.append(.measurements) }
                    .accessibilityIdentifier("journey.body.measurements")
                JourneyTile(symbol: "photo.on.rectangle.angled", pastel: .blush, title: "Progress photos") { path.append(.photos) }
                    .accessibilityIdentifier("journey.body.photos")
                JourneyTile(symbol: "heart.text.square.fill", pastel: .pistachio, title: "Health journal") { path.append(.journal) }
                    .accessibilityIdentifier("journey.body.journal")
                JourneyTile(symbol: "calendar.badge.checkmark", pastel: .lemon, title: "Weekly review") { path.append(.review) }
                    .accessibilityIdentifier("journey.body.review")
                JourneyTile(symbol: "clock.arrow.circlepath", pastel: .peach, title: "History") { path.append(.history) }
                    .accessibilityIdentifier("journey.history")
            }
        }
    }

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            GroupedPanel("Appearance") {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Theme").textStyle(.body).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    ThemeSwatchPicker(selection: Binding(get: { ThemeStore.shared.theme },
                                                         set: { theme in Task { await ThemeStore.shared.select(theme) } }))
                }
                .padding(.vertical, Space.m)
                .accessibilityIdentifier("you.theme")
                AccentSettings()
                AppIconLinkRow()
            }

            GroupedPanel("Settings") {
                YouLinkRow(symbol: "heart.fill", title: "Apple Health", tint: Color(.systemRed)) { path.append(.health) }
                    .accessibilityIdentifier("profile.health")
                YouLinkRow(symbol: "bell.fill", title: "Reminders", tint: Color(.systemOrange)) { path.append(.reminders) }
                    .accessibilityIdentifier("profile.reminders")
                YouLinkRow(symbol: "fork.knife", title: "Recipe preferences", tint: Color(.systemGreen)) { path.append(.recipePreferences) }
                    .accessibilityIdentifier("you.recipePreferences")
                UnitsRow()
                AppLandingRow()
                TodayLandingRow()
                WidgetStatusRow()
                SampleDataRow()
            }

            GroupedPanel("Your data") {
                YouLinkRow(symbol: "arrow.up.arrow.down", title: "Export and import", tint: Color(.systemBlue)) { path.append(.yourData) }
                    .accessibilityIdentifier("you.yourData")
            }

            GroupedPanel("Coach") {
                YouLinkRow(symbol: "key.fill", title: "OpenAI key", tint: Color(.darkGray), value: ai.openAI.maskedKey ?? "Add") { path.append(.openAIKey) }
                    .accessibilityIdentifier("profile.openAIKey")
                YouLinkRow(symbol: "sparkles", title: "AI sharing", tint: Color(.systemPurple), value: ai.consent.allowsAI ? "On" : "Off") { path.append(.aiSharing) }
                    .accessibilityIdentifier("you.aiSharing")
            }

            GroupedPanel("Privacy and account") {
                YouLinkRow(symbol: "hand.raised.fill", title: "Privacy centre", tint: Color(.systemBlue)) { path.append(.privacy) }
                    .accessibilityIdentifier("profile.privacy")
                YouLinkRow(symbol: "person.crop.circle.fill", title: "Account", tint: Color(.systemGray)) { path.append(.account) }
                    .accessibilityIdentifier("you.account")
                YouLinkRow(symbol: "books.vertical.fill", title: "Data sources", tint: Color(.systemGreen)) { path.append(.dataSources) }
                    .accessibilityIdentifier("you.dataSources")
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
        case .recipePreferences: RecipePreferencesView()
        case .openAIKey: OpenAIKeySettingsView()
        case .aiSharing: ConsentSettingsView()
        case .privacy: PrivacyCenterView(host: .live(model: model, context: context))
        case .account: AccountView()
        case .yourData: YourDataView()
        case .dataSources: DataSourcesView()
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
    let onEdit: @MainActor () -> Void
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

    /// "Since Oct 2026 · 371k steps"
    private var factLine: String {
        let date = "Since " + since.formatted(.dateTime.month(.abbreviated).year())
        guard let totalSteps else { return date }
        return date + " · " + Format.compact(totalSteps) + " steps"
    }

    var body: some View {
        // Minimal: the photo, the name over one quiet line, a small Edit.
        HStack(alignment: .center, spacing: Space.s) {
            avatarMenu
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .textStyle(.sectionTitle)
                    .foregroundStyle(tone.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(factLine)
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.xs)
            Button {
                Haptics.tap()
                onEdit()
            } label: {
                Text("Edit")
                    .textStyle(.subheadline)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 34)
                    .controlGlass(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit profile")
            .accessibilityIdentifier("you.editProfile")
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
        .alert("Remove your profile photo?", isPresented: $confirmRemove) {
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
                Text(initials).textStyle(.headline).foregroundStyle(tone.ink)
                    .transition(.opacity)
            } else {
                Image(systemName: "person.fill").font(.title3).foregroundStyle(tone.ink)
                    .transition(.opacity)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "camera.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Palette.panelAccent)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white))
                .offset(x: 2, y: 2)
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
}

/// A goal as a pastel card, like the Overview cards: its symbol in ink, the big number and a
/// short label. Opens its screen.
private struct GoalTile: View {
    let symbol: String
    let pastel: Pastel
    let value: String
    let label: String
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            PastelCard(pastel) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    TileTop(symbol: symbol)
                    Text(value).textStyle(.numeralMedium).foregroundStyle(.primary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(label).textStyle(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// A place in your journey as a pastel card, like the Overview cards: its symbol in ink, the
/// name and, when there is one, the latest value.
private struct JourneyTile: View {
    let symbol: String
    let pastel: Pastel
    let title: String
    var value: String? = nil
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            PastelCard(pastel) {
                VStack(alignment: .leading, spacing: Space.s) {
                    TileTop(symbol: symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).textStyle(.headline).foregroundStyle(.primary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if let value {
                            Text(value).textStyle(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// The top row of a pastel tile: its symbol in ink, and the chevron.
private struct TileTop: View {
    let symbol: String

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
            Spacer(minLength: Space.xs)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}
