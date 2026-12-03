import SwiftUI
import SwiftData
import PhotosUI
import FormCore

/// What the scan flow needs from the app.
struct ScanHost {
    /// Called only when the user taps Save on the review screen.
    var save: @MainActor (ScannedMeal) -> Void
    /// False when the presenter shows its own success state after saving (the log sheet).
    var dismissesOnSave = true

    /// Stores the reviewed scan as an eaten, estimate-flagged `MealLog`. `MealLog` holds one
    /// kcal number, so the midpoint of the reviewed range is stored and `isEstimate` is set.
    @MainActor
    static func live(model: AppModel, context: ModelContext) -> ScanHost {
        .mealLog(model: model, context: context)
    }
}

/// Camera or library, then the review. Present it with `.formSheetStyle()`, or embed it in the
/// log sheet with `onClose` (Cancel then returns to the log sheet instead of closing it).
struct ScanFlowView: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.dismiss) private var dismiss
    let host: ScanHost
    var onClose: (@MainActor () -> Void)? = nil

    @State private var scan = ScanModel()
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showKeySettings = false

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            Haptics.tap()
                            scan.cancel()
                            if let onClose { onClose() } else { dismiss() }
                        } label: { Image(systemName: onClose == nil ? "xmark" : "chevron.left") }
                            .accessibilityLabel(onClose == nil ? "Close" : "Back")
                            .accessibilityIdentifier("scan.cancel")
                    }
                }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onCapture: { data in
                showCamera = false
                scan.process(data, using: ai)
            }, onCancel: {
                showCamera = false
            })
            .ignoresSafeArea()
        }
        // Up to 4 photos of the same meal, from different angles.
        .photosPicker(isPresented: $showLibrary, selection: $pickerItems, maxSelectionCount: 4, matching: .images)
        .sheet(isPresented: $showKeySettings) {
            NavigationStack {
                OpenAIKeySettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                Haptics.press()
                                showKeySettings = false
                            }
                        }
                    }
            }
            .formSheet()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var photos: [Data] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) { photos.append(data) }
                }
                if photos.isEmpty {
                    scan.fail("That photo couldn't be opened. Try another one.")
                } else {
                    scan.process(photos, using: ai)
                }
                pickerItems = []
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if ai.route == .needsKey && !ai.scansOnDevice {
            FoodStepScroll {
                LoggingArt(name: "scan-plate", symbol: "camera.viewfinder", size: 180)
                    .frame(maxWidth: .infinity)
                Text("Add your OpenAI key to scan").textStyle(.title).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("scan.keySetup")
                PrimaryButton(title: "Add key") { showKeySettings = true }
                    .accessibilityIdentifier("scan.addKey")
                Text("You can still log meals by hand.").textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
        } else if ai.route == .backend && !ai.auth.isSignedIn && !ai.scansOnDevice {
            CoachSignInView(purpose: .scan, onUseKey: { showKeySettings = true })
        } else if !ai.consent.allowsAI && !ai.scansOnDevice {
            AIConsentView(purpose: .scan)
        } else {
            switch scan.phase {
            case .choose:
                chooser(message: nil)
            case .failed(let message):
                chooser(message: message)
            case .working(let status):
                working(status)
            case .review(let result):
                ScanReviewView(result: result, preview: scan.preview, onSave: { meal in
                    host.save(meal)
                    if host.dismissesOnSave { dismiss() }
                }, onRetake: {
                    scan.reset()
                })
            }
        }
    }

    private func chooser(message: String?) -> some View {
        FoodStepScroll {
            DemoBanner()
            LoggingArt(name: "scan-plate", symbol: "camera.viewfinder", size: 200)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Snap your plate").textStyle(.largeTitle).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("FORM estimates each food as a range. You check every number before it's saved.")
                    .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            if let message {
                Notice(text: message, isAttention: true)
                    .accessibilityIdentifier("scan.error")
            }
            Text(CameraPicker.isAvailable
                 ? "Location data is removed before the photo is sent, and FORM doesn't save it to your library."
                 : "No camera on this device. Choose a photo instead.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        .bottomBar {
            VStack(spacing: Space.s) {
                PrimaryButton(title: "Take a photo", isEnabled: CameraPicker.isAvailable) { showCamera = true }
                    .accessibilityIdentifier("scan.camera")
                SecondaryButton(title: "Choose up to 4 photos", systemImage: "photo.on.rectangle") { showLibrary = true }
                    .accessibilityIdentifier("scan.library")
            }
            .tone(.panel)
        }
    }

    private func working(_ status: String) -> some View {
        FoodStepScroll {
            if let preview = scan.preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .accessibilityLabel("Your meal photo")
            } else {
                LoggingArt(name: "scan-plate", symbol: "camera.viewfinder", size: 180)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: Space.s) {
                ProgressView().tint(Palette.panelAccent)
                Text(status).textStyle(.headline).foregroundStyle(Palette.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("scan.working")
        }
        .bottomBar {
            PrimaryButton(title: "Stop", emphasis: .stop) { scan.cancel() }.tone(.panel)
        }
    }
}
