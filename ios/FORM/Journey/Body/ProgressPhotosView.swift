import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import ImageIO
import LocalAuthentication
import FormCore

/// Private progress photos: front, side, back and optional skin. Timeline per pose, a
/// side-by-side comparison slider, deletion and an optional Face ID lock. Photos are never
/// edited, enhanced or generated; date and weight are shown beside them, not drawn on them.
struct ProgressPhotosView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \ProgressPhoto.takenAt) private var photos: [ProgressPhoto]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @AppStorage("photos.lockEnabled") private var lockEnabled = false

    @State private var pose: ProgressPhoto.Pose = .front
    @State private var isUnlocked = false
    @State private var lockMessage: String?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var pending: PendingPhoto?
    @State private var selected: ProgressPhoto?
    @State private var beforeID: UUID?
    @State private var afterID: UUID?
    @State private var loadFailed = false
    @State private var lockRequested = false

    private var isLocked: Bool { lockEnabled && !isUnlocked }
    private var posePhotos: [ProgressPhoto] { photos.filter { $0.pose == pose } }
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    var body: some View {
        Group {
            if isLocked {
                lockedScreen
            } else {
                ScreenScroll {
                    summary
                } content: {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        timelinePanel
                        if posePhotos.count >= 2 { comparePanel }
                        privacyPanel
                    }
                }
            }
        }
        .navigationTitle("Progress photos")
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !isLocked { addMenu }
            }
        }
        // Hide photos in the app switcher when the lock is on.
        .overlay {
            if lockEnabled && scenePhase != .active { Palette.canvas.ignoresSafeArea() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { isUnlocked = false }
        }
        .onChange(of: pose, initial: true) { _, _ in resetComparison() }
        .onChange(of: posePhotos.count) { _, _ in resetComparison() }
        .onAppear { lockRequested = lockEnabled }
        .onChange(of: lockRequested) { _, wanted in
            guard wanted != lockEnabled else { return }
            if wanted {
                var error: NSError?
                guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
                    lockRequested = false
                    lockMessage = "Set a passcode in Settings to lock your photos."
                    return
                }
                Task {
                    await unlock()
                    if isUnlocked { lockEnabled = true } else { lockRequested = false }
                }
            } else {
                lockEnabled = false
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture(pose: pose) { image in
                if let data = image.jpegData(compressionQuality: 0.92) {
                    pending = PendingPhoto(data: data, preview: image, pose: pose, capturedAt: .now)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $pending) { photo in
            AddPhotoSheet(photo: photo, weightOn: weightNear, isDemo: model.isDemo, metric: metric)
                .formSheet()
        }
        .sheet(item: $selected) { photo in
            PhotoDetailSheet(photo: photo, metric: metric)
                .formSheetStyle()
        }
        .alert("Couldn't open that photo", isPresented: $loadFailed) {
            Button("OK", role: .cancel) { Haptics.tap() }
        }
    }

    // MARK: Lock

    private var lockedScreen: some View {
        VStack(spacing: Space.l) {
            Spacer()
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Palette.onCanvas)
                .accessibilityHidden(true)
            Text("Photos are locked").textStyle(.title).foregroundStyle(Palette.onCanvas)
            if let lockMessage {
                Text(lockMessage).textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                    .multilineTextAlignment(.center)
            }
            PrimaryButton(title: "Unlock") { Task { await unlock() } }
                .accessibilityIdentifier("photos.unlock")
            Spacer()
        }
        .padding(Space.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tone(.canvas)
        .background(Palette.canvas)
        .task { await unlock() }
    }

    private func unlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode on this iPhone, so there is nothing to unlock with.
            lockMessage = "Set a passcode in Settings to lock your photos."
            isUnlocked = true
            return
        }
        do {
            isUnlocked = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your progress photos")
            if isUnlocked { Haptics.success() }
            lockMessage = nil
        } catch {
            isUnlocked = false
            lockMessage = "Try again when you're ready."
        }
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            Numeral(value: "\(photos.count)", unit: photos.count == 1 ? "photo" : "photos", style: .numeralLarge)
            Text("Stored only on this iPhone, never edited.").textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
            Picker("Pose", selection: $pose) {
                ForEach(ProgressPhoto.Pose.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .readableSystemControls()
            .onChange(of: pose) { Haptics.selection() }
            .accessibilityIdentifier("photos.pose")
        }
    }

    private var addMenu: some View {
        Menu {
            if cameraAvailable {
                Button("Take photo", systemImage: "camera") {
                    Haptics.tap()
                    showCamera = true
                }
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Choose from library", systemImage: "photo.on.rectangle")
            }
        } label: {
            Image(systemName: "plus").foregroundStyle(Palette.onCanvas)
        }
        .accessibilityLabel("Add a progress photo")
        .accessibilityIdentifier("photos.add")
    }

    // MARK: Panels

    private var timelinePanel: some View {
        Panel(title: "\(pose.title) timeline", subtitle: posePhotos.isEmpty ? nil : "\(posePhotos.count) taken") {
            ContentStateView(state: posePhotos.isEmpty ? .empty : .loaded(posePhotos),
                             emptyTitle: "No \(pose.title.lowercased()) photos yet",
                             emptyMessage: "Same spot, same light and same time of day makes them easy to compare.") { items in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Space.m) {
                        ForEach(items.reversed()) { photo in
                            Button {
                                Haptics.tap()
                                selected = photo
                            } label: {
                                PhotoTile(photo: photo, metric: metric)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(pose.title) photo, \(photo.takenAt.formatted(date: .abbreviated, time: .omitted))")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var comparePanel: some View {
        let before = posePhotos.first { $0.id == beforeID } ?? posePhotos.first
        let after = posePhotos.first { $0.id == afterID } ?? posePhotos.last
        return Panel(title: "Compare", subtitle: "Drag to compare") {
            if let before, let after {
                PhotoComparison(before: before, after: after, metric: metric)
                HStack {
                    photoPicker("Before", selection: $beforeID)
                    Spacer()
                    photoPicker("After", selection: $afterID)
                }
            }
        }
    }

    /// A binding, not onChange: `resetComparison` also sets these and must stay silent.
    private func photoPicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: Binding(get: { selection.wrappedValue }, set: { Haptics.selection(); selection.wrappedValue = $0 })) {
            ForEach(posePhotos) { photo in
                Text(photo.takenAt.formatted(date: .abbreviated, time: .omitted)).tag(Optional(photo.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityLabel("\(title) photo")
    }

    private func resetComparison() {
        beforeID = posePhotos.first?.id
        afterID = posePhotos.last?.id
    }

    private var privacyPanel: some View {
        Panel(title: "Privacy") {
            // A binding, not onChange: onAppear and a failed unlock also set it and must stay silent.
            Toggle("Lock with Face ID", isOn: Binding(get: { lockRequested }, set: { Haptics.selection(); lockRequested = $0 }))
                .textStyle(.body)
                .accessibilityIdentifier("photos.lockToggle")
            if let lockMessage, !lockEnabled {
                Text(lockMessage).textStyle(.footnote).foregroundStyle(Palette.attention)
            }
            Text("Photos aren't added to your library or iCloud backup, and FORM never sends them anywhere.")
                .textStyle(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Adding

    private func load(_ item: PhotosPickerItem) async {
        defer { pickerItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let preview = await ProgressPhotoPreview.make(from: data) else {
            Haptics.error()
            loadFailed = true
            return
        }
        pending = PendingPhoto(data: data, preview: preview, pose: pose, capturedAt: ProgressPhotoFiles.captureDate(in: data))
    }

    /// The closest weigh-in within 3 days before or on the photo's day.
    private func weightNear(_ date: Date) -> Double? {
        let window = date.addingTimeInterval(-3 * 86_400)...date.addingTimeInterval(86_400)
        return weights.filter { $0.supersededBy == nil && window.contains($0.date) }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?.kg
    }
}

struct PendingPhoto: Identifiable {
    let id = UUID()
    let data: Data
    let preview: UIImage
    var pose: ProgressPhoto.Pose
    var capturedAt: Date?
}

enum ProgressPhotoPreview {
    /// Small preview of picked data without decoding the full image on the main actor.
    static func make(from data: Data) async -> sending UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Confirms pose and date before saving. The weight shown is looked up, never typed onto the image.
struct AddPhotoSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let photo: PendingPhoto
    let weightOn: @MainActor (Date) -> Double?
    let isDemo: Bool
    var metric = true

    @State private var pose: ProgressPhoto.Pose = .front
    @State private var date = Date.now
    @State private var isSaving = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: photo.preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 360)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                        .accessibilityLabel("Photo to save")
                }
                Section {
                    // Bindings, not onChange: onAppear sets both and must stay silent.
                    Picker("Pose", selection: Binding(get: { pose }, set: { Haptics.selection(); pose = $0 })) {
                        ForEach(ProgressPhoto.Pose.allCases) { Text($0.title).tag($0) }
                    }
                    DatePicker("Taken", selection: Binding(get: { date }, set: { Haptics.selection(); date = $0 }),
                               in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Weight that day",
                                   value: weightOn(date).map { AccountFormat.weight($0, metric: metric) } ?? "No weigh-in nearby")
                } footer: {
                    Text("Saved exactly as taken, without location data.")
                }
                if failed {
                    Section { Text("Couldn't save the photo. Try again.").foregroundStyle(Palette.attention) }
                }
            }
            .navigationTitle("New photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Haptics.press()
                        Task { await save() }
                    }
                        .disabled(isSaving)
                        .accessibilityIdentifier("photos.save")
                }
            }
        }
        .onAppear {
            pose = photo.pose
            date = photo.capturedAt ?? .now
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await ProgressPhotoFiles.save(photo.data)
            context.insert(ProgressPhoto(takenAt: date, pose: pose, fileName: saved.fileName,
                                         weightKg: weightOn(date), pixelWidth: saved.pixelWidth,
                                         pixelHeight: saved.pixelHeight, isDemo: isDemo))
            try context.save()
            Haptics.success()
            dismiss()
        } catch {
            Haptics.error()
            failed = true
        }
    }
}

/// Thumbnail with date and weight underneath, outside the image.
struct PhotoTile: View {
    @Environment(\.surfaceTone) private var tone
    let photo: ProgressPhoto
    var metric = true
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(tone.track)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 120, height: 160)
            .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
            Text(photo.takenAt.formatted(.dateTime.day().month(.abbreviated).year()))
                .textStyle(.footnote).foregroundStyle(tone.ink)
            Text(photo.weightKg.map { AccountFormat.weight($0, metric: metric) } ?? "No weigh-in")
                .textStyle(.footnote).foregroundStyle(tone.ink2)
        }
        .frame(width: 120)
        .task(id: photo.fileName) {
            image = await ProgressPhotoFiles.image(fileName: photo.fileName, maxPixel: 480)
        }
    }
}

/// Before on the left of the handle, after on the right. Both images are shown unaltered.
struct PhotoComparison: View {
    @Environment(\.surfaceTone) private var tone
    let before: ProgressPhoto
    let after: ProgressPhoto
    var metric = true
    @State private var beforeImage: UIImage?
    @State private var afterImage: UIImage?
    @State private var split: CGFloat = 0.5

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(tone.track)
                    if let afterImage {
                        Image(uiImage: afterImage).resizable().scaledToFit()
                            .frame(width: width, height: geo.size.height)
                    }
                    if let beforeImage {
                        Image(uiImage: beforeImage).resizable().scaledToFit()
                            .frame(width: width, height: geo.size.height)
                            .mask(alignment: .leading) { Rectangle().frame(width: width * split) }
                    }
                    Rectangle().fill(Color.white).frame(width: 2, height: geo.size.height)
                        .offset(x: width * split - 1)
                    Circle().fill(Color.white)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .overlay { Image(systemName: "arrow.left.and.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.black) }
                        .offset(x: width * split - Size.minTouch / 2)
                        .shadow(radius: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    split = min(max(value.location.x / max(width, 1), 0), 1)
                })
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel("Photo comparison")
            .accessibilityValue("\(Int((split * 100).rounded())) percent before")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: split = min(1, split + 0.1)
                case .decrement: split = max(0, split - 0.1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("photos.compare")
            .sensoryFeedback(.selection, trigger: Int((split * 10).rounded()))

            HStack {
                caption(for: before, label: "Before")
                Spacer()
                caption(for: after, label: "After").multilineTextAlignment(.trailing)
            }
        }
        .task(id: before.fileName) { beforeImage = await ProgressPhotoFiles.image(fileName: before.fileName, maxPixel: 1600) }
        .task(id: after.fileName) { afterImage = await ProgressPhotoFiles.image(fileName: after.fileName, maxPixel: 1600) }
    }

    private func caption(for photo: ProgressPhoto, label: String) -> some View {
        VStack(alignment: photo.id == before.id ? .leading : .trailing, spacing: 0) {
            Text(label).textStyle(.headline).foregroundStyle(tone.ink)
            Text(photo.takenAt.formatted(date: .abbreviated, time: .omitted)).textStyle(.footnote).foregroundStyle(tone.ink2)
            Text(photo.weightKg.map { AccountFormat.weight($0, metric: metric) } ?? "No weigh-in")
                .textStyle(.footnote).foregroundStyle(tone.ink2)
        }
    }
}

/// Full photo with its details and delete.
struct PhotoDetailSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let photo: ProgressPhoto
    var metric = true
    @State private var image: UIImage?
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated)
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .accessibilityLabel("\(photo.pose.title) photo")
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.takenAt.formatted(date: .long, time: .omitted)).textStyle(.headline)
                    Text(photo.weightKg.map { "\(AccountFormat.weight($0, metric: metric)) that day" } ?? "No weigh-in near this date")
                        .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
            .padding(Space.gutter)
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(photo.pose.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Haptics.tap()
                        confirmDelete = true
                    }
                    .tint(Palette.attention)
                    .accessibilityIdentifier("photos.delete")
                }
            }
            .alert("Delete this photo?", isPresented: $confirmDelete) {
                Button("Delete photo", role: .destructive) {
                    Haptics.warning()
                    delete()
                }
                Button("Cancel", role: .cancel) { Haptics.tap() }
            } message: {
                Text("It's removed from this iPhone for good.")
            }
        }
        .task { image = await ProgressPhotoFiles.image(fileName: photo.fileName, maxPixel: 2400) }
    }

    private func delete() {
        ProgressPhotoFiles.delete(fileName: photo.fileName)
        context.delete(photo)
        try? context.save()
        dismiss()
    }
}

/// System camera with a pose guide on top. The guide is an overlay only; it is not saved.
struct CameraCapture: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let pose: ProgressPhoto.Pose
    let onCapture: @MainActor (UIImage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture, dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        let host = UIHostingController(rootView: PoseGuide(pose: pose))
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.frame = picker.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picker.cameraOverlayView = host.view
        context.coordinator.overlay = host
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: @MainActor (UIImage) -> Void
        let dismiss: @MainActor () -> Void
        var overlay: UIViewController?

        init(onCapture: @escaping @MainActor (UIImage) -> Void, dismiss: @escaping @MainActor () -> Void) {
            self.onCapture = onCapture
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { onCapture(image) }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

/// Outline to stand inside, so each photo is framed the same way.
struct PoseGuide: View {
    let pose: ProgressPhoto.Pose

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let bodyWidth = w * (pose == .side ? 0.32 : 0.52)
            let dash = StrokeStyle(lineWidth: 2, dash: [8, 6])
            ZStack {
                if pose == .skin {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.85), style: dash)
                        .frame(width: w * 0.7, height: w * 0.7)
                } else {
                    Ellipse()
                        .stroke(Color.white.opacity(0.85), style: dash)
                        .frame(width: w * 0.2, height: w * 0.25)
                        .position(x: w / 2, y: h * 0.2)
                    RoundedRectangle(cornerRadius: bodyWidth / 2.5, style: .continuous)
                        .stroke(Color.white.opacity(0.85), style: dash)
                        .frame(width: bodyWidth, height: h * 0.5)
                        .position(x: w / 2, y: h * 0.52)
                    Rectangle().fill(Color.white.opacity(0.35))
                        .frame(width: 1, height: h * 0.75)
                        .position(x: w / 2, y: h * 0.45)
                }
                Text(instruction)
                    .textStyle(.headline)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .position(x: w / 2, y: h * 0.07)
            }
        }
        .accessibilityHidden(true)
    }

    private var instruction: String {
        switch pose {
        case .front: "Face the camera, arms relaxed"
        case .side: "Turn sideways, arms relaxed"
        case .back: "Face away, arms relaxed"
        case .skin: "Fill the square, even light"
        }
    }
}
