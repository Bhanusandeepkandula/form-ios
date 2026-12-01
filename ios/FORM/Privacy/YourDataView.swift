import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import FormCore

/// You > Settings > Your data: a backup file of everything entered in FORM, a daily spreadsheet,
/// and restoring a backup (merge or replace all). Always reads and writes the person's own
/// store, never sample data and never Apple Health.
struct YourDataView: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.modelContext) private var context

    @State private var includePhotos = false
    @State private var backupFile: URL?
    @State private var backupDocument: BackupDocument?
    @State private var csvFile: URL?
    @State private var working: Work?
    @State private var message: String?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pending: FormBackup?

    enum Work { case backup, csv, reading }

    /// The person's own store, even while sample data is on.
    private var personal: ModelContext { model.personalContext ?? context }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if model.isDemo {
                    Notice(text: "Sample data is on. Backups hold only your own entries, and a restore goes into your own data.",
                           isAttention: true)
                }
                backupPanel
                csvPanel
                restorePanel
                if let message {
                    Text(message).textStyle(.footnote).foregroundStyle(Palette.attention)
                        .accessibilityIdentifier("yourData.message")
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.l)
            .readableWidth()
        }
        .background(Palette.surface.ignoresSafeArea())
        .tone(.panel)
        .tint(Palette.panelAccent)
        .navigationTitle("Your data")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $showExporter, document: backupDocument,
                      contentType: .json, defaultFilename: backupFile?.lastPathComponent) { result in
            if case .success = result { Haptics.success() }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { read(url) }
        }
        .sheet(item: Binding(get: { pending.map(PendingBackup.init) }, set: { if $0 == nil { pending = nil } })) { item in
            NavigationStack {
                RestorePreviewSheet(backup: item.backup, isDemo: model.isDemo, context: personal)
            }
            .formSheetStyle(detents: [.large])
        }
        .accessibilityIdentifier("yourData.screen")
    }

    // MARK: Panels

    private var backupPanel: some View {
        Panel(title: "Backup", subtitle: "One file with everything you entered in FORM. Apple Health data stays in Health.") {
            VStack(alignment: .leading, spacing: Space.m) {
                Toggle(isOn: $includePhotos) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Include progress photos").textStyle(.body)
                        Text("Makes the file much larger. Night sound clips are never included.")
                            .textStyle(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: includePhotos) { Haptics.tap(); backupFile = nil; backupDocument = nil }
                .accessibilityIdentifier("yourData.includePhotos")

                if let backupFile {
                    ShareLink(item: backupFile) {
                        Label("Share backup", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                    .accessibilityIdentifier("yourData.backup.share")
                    SecondaryButton(title: "Save to Files", systemImage: "folder") { showExporter = true }
                        .accessibilityIdentifier("yourData.backup.save")
                } else {
                    PrimaryButton(title: working == .backup ? "Creating backup" : "Create backup", isEnabled: working == nil) {
                        createBackup()
                    }
                    .accessibilityIdentifier("yourData.backup.create")
                }
            }
        }
    }

    private var csvPanel: some View {
        Panel(title: "Daily summary", subtitle: "A spreadsheet with one row per day: steps, distance, active energy, water, food, weight and sleep.") {
            if let csvFile {
                ShareLink(item: csvFile) {
                    Label("Share spreadsheet", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
                }
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                .accessibilityIdentifier("yourData.csv.share")
            } else {
                SecondaryButton(title: working == .csv ? "Creating spreadsheet" : "Create spreadsheet", systemImage: "tablecells") {
                    guard working == nil else { return }
                    Task { await createCSV() }
                }
                .accessibilityIdentifier("yourData.csv.create")
            }
        }
    }

    private var restorePanel: some View {
        Panel(title: "Restore", subtitle: "Bring back a FORM backup file. You'll see what's in it before anything changes.") {
            SecondaryButton(title: "Choose backup file", systemImage: "doc") {
                message = nil
                showImporter = true
            }
            .accessibilityIdentifier("yourData.restore.choose")
        }
    }

    // MARK: Actions

    private func createBackup() {
        working = .backup
        message = nil
        let backup = DataBackupBuilder.make(context: personal, model: model, ai: ai, includePhotos: includePhotos)
        do {
            let url = try DataBackupBuilder.write(backup)
            backupDocument = BackupDocument(data: try Data(contentsOf: url))
            backupFile = url
            Haptics.success()
        } catch {
            message = "Couldn't create the backup. Check free space and try again."
            Haptics.error()
        }
        working = nil
    }

    private func createCSV() async {
        working = .csv
        message = nil
        do {
            csvFile = try await DataBackupBuilder.dailyCSV(context: personal, health: model.health)
            Haptics.success()
        } catch {
            message = "Couldn't create the spreadsheet. Check free space and try again."
            Haptics.error()
        }
        working = nil
    }

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            pending = try FormBackup.read(data)
            Haptics.tap()
        } catch let error as FormBackup.ReadError {
            message = error.message
            Haptics.error()
        } catch {
            message = "Couldn't open that file."
            Haptics.error()
        }
    }
}

/// Wraps the backup for `.sheet(item:)`.
private struct PendingBackup: Identifiable {
    let backup: FormBackup
    var id: Date { backup.header.exportedAt }
}

/// The backup file for "Save to Files".
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// What a backup holds, then merge or replace all, then what happened.
private struct RestorePreviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AIServices.self) private var ai
    @Environment(\.dismiss) private var dismiss
    let backup: FormBackup
    let isDemo: Bool
    let context: ModelContext

    @State private var confirmReplace = false
    @State private var applying = false
    @State private var result: DataBackupImporter.Result?

    private var preview: DataBackupPreview { backup.preview }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let result {
                    summary(result)
                } else {
                    contents
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.m)
        }
        .background(Palette.surface.ignoresSafeArea())
        .tone(.panel)
        .navigationTitle(result == nil ? "Restore backup" : "Restored")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(result == nil ? "Cancel" : "Done") { Haptics.tap(); dismiss() }
                    .disabled(applying)
                    .accessibilityIdentifier("restore.close")
            }
        }
        .interactiveDismissDisabled(applying)
        .alert("Replace all your data?", isPresented: $confirmReplace) {
            Button("Replace all", role: .destructive) { run(.replace) }
                .accessibilityIdentifier("restore.replace.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything you entered in FORM on this iPhone is replaced by this backup. Apple Health data isn't touched. This can't be undone.")
        }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Made \(backup.header.exportedAt.formatted(date: .abbreviated, time: .shortened))")
                .textStyle(.callout).foregroundStyle(.secondary)
            if isDemo {
                Notice(text: "Sample data is on. The restore goes into your own data, which shows when you turn sample data off.",
                       isAttention: true)
            }
            Panel(title: "In this backup", subtitle: range) {
                VStack(spacing: 0) {
                    ForEach(preview.lines) { line in
                        HStack {
                            Text(line.title).textStyle(.body)
                            Spacer()
                            Text(Format.number(Double(line.count))).textStyle(.body).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                    if preview.lines.isEmpty {
                        Text("This backup is empty.").textStyle(.body).foregroundStyle(.secondary)
                    }
                }
            }
            if !backup.header.includesPhotos, !backup.photos.isEmpty {
                Notice(text: "Progress photos weren't included in this backup, so they won't come back.")
            }
            VStack(spacing: Space.s) {
                PrimaryButton(title: applying ? "Restoring" : "Merge", isEnabled: !applying && preview.total > 0, haptic: false) { run(.merge) }
                    .accessibilityIdentifier("restore.merge")
                Text("Adds what's new and skips anything already on this iPhone. Your settings stay as they are.")
                    .textStyle(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SecondaryButton(title: "Replace all") {
                    guard !applying else { return }
                    Haptics.warning()
                    confirmReplace = true
                }
                .accessibilityIdentifier("restore.replace")
            }
        }
    }

    private var range: String? {
        guard let first = preview.first, let last = preview.last else { return nil }
        let a = first.formatted(date: .abbreviated, time: .omitted), b = last.formatted(date: .abbreviated, time: .omitted)
        return a == b ? a : "\(a)–\(b)"
    }

    private func summary(_ r: DataBackupImporter.Result) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Panel(title: "Restore finished") {
                VStack(alignment: .leading, spacing: Space.xs) {
                    row("Entries added", r.added)
                    row("Already here, skipped", r.skipped)
                    row("Settings restored", r.settings)
                    if r.photosMissing > 0 { row("Photos not in the file", r.photosMissing) }
                }
            }
            Text("Entries keep their original dates. Nothing was written to Apple Health.")
                .textStyle(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("restore.summary")
    }

    private func row(_ title: String, _ value: Int) -> some View {
        HStack {
            Text(title).textStyle(.body)
            Spacer()
            Text(Format.number(Double(value))).textStyle(.body).monospacedDigit()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func run(_ mode: DataBackupImporter.Mode) {
        guard !applying else { return }
        applying = true
        Haptics.press()
        Task {
            let r = await DataBackupImporter.apply(backup, mode: mode, context: context, model: model, ai: ai)
            if !model.isDemo {
                PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
            }
            result = r
            applying = false
            Haptics.success()
        }
    }
}
