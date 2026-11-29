import SwiftUI
import SwiftData
import PhotosUI
import FormCore

/// What the scan flow needs from the app.
struct ScanHost {
    /// Called only when the user taps Save on the review screen.
    var save: @MainActor (ScannedMeal) -> Void

    /// Stores the reviewed scan as an eaten, estimate-flagged `MealLog`. `MealLog` holds one
    /// kcal number, so the midpoint of the reviewed range is stored and `isEstimate` is set.
    @MainActor
    static func live(model: AppModel, context: ModelContext) -> ScanHost {
        ScanHost { meal in
            let all = (try? context.fetch(FetchDescriptor<MealLog>())) ?? []
            let slot = (all.filter { Calendar.current.isDateInToday($0.day) }.map(\.slot).max() ?? -1) + 1
            context.insert(MealLog(day: .now, slot: slot, name: meal.name, status: .eaten,
                                   kcal: meal.kcalMidpoint, proteinG: (meal.proteinG ?? 0).rounded(),
                                   isEstimate: true, isDemo: model.isDemo))
            try? context.save()
        }
    }
}

/// Camera or library, then the review. Present it as a sheet from Today or Nutrition.
struct ScanFlowView: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.dismiss) private var dismiss
    let host: ScanHost

    @State private var scan = ScanModel()
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showKeySettings = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Scan a meal")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scan.cancel(); dismiss() }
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
        .photosPicker(isPresented: $showLibrary, selection: $pickerItem, matching: .images)
        .sheet(isPresented: $showKeySettings) {
            NavigationStack {
                OpenAIKeySettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showKeySettings = false } }
                    }
            }
            .formSheet()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    scan.process(data, using: ai)
                } else {
                    scan.fail("That photo couldn't be opened. Try another one.")
                }
                pickerItem = nil
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if ai.route == .needsKey {
            ScreenScroll {
                VStack(alignment: .leading, spacing: Space.m) {
                    SymbolTile(symbol: "camera.viewfinder", size: 72)
                    Text("Add your OpenAI key to scan").textStyle(.title).accessibilityAddTraits(.isHeader)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scan.keySetup")
            } content: {
                PrimaryButton(title: "Add key") { showKeySettings = true }
                    .accessibilityIdentifier("scan.addKey")
                Notice(text: "You can still log meals by hand.")
            }
        } else if ai.route == .backend && !ai.auth.isSignedIn {
            CoachSignInView(purpose: .scan, onUseKey: { showKeySettings = true })
        } else if !ai.consent.allowsAI {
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
                    dismiss()
                }, onRetake: {
                    scan.reset()
                })
            }
        }
    }

    private func chooser(message: String?) -> some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.s) {
                DemoBanner()
                Text("Photograph your plate").textStyle(.title).accessibilityAddTraits(.isHeader)
                Text("FORM estimates each food as a range. You check and edit everything before it's saved.")
                    .textStyle(.callout).foregroundStyle(.secondary)
            }
        } content: {
            if let message {
                Notice(text: message, isAttention: true)
                    .accessibilityIdentifier("scan.error")
            }
            VStack(spacing: Space.s) {
                PrimaryButton(title: "Take a photo", isEnabled: CameraPicker.isAvailable) { showCamera = true }
                    .accessibilityIdentifier("scan.camera")
                SecondaryButton(title: "Choose from library", systemImage: "photo.on.rectangle") { showLibrary = true }
                    .accessibilityIdentifier("scan.library")
            }
            if !CameraPicker.isAvailable {
                Text("No camera on this device. Choose a photo instead.")
                    .textStyle(.footnote).foregroundStyle(.secondary)
            }
            Notice(text: "Location data is removed before the photo is sent, and FORM doesn't save it to your library.")
        }
    }

    private func working(_ status: String) -> some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.m) {
                if let preview = scan.preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                        .accessibilityLabel("Your meal photo")
                }
                HStack(spacing: Space.s) {
                    ProgressView().tint(Palette.onCanvas)
                    Text(status).textStyle(.headline)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("scan.working")
            }
        } content: {
            SecondaryButton(title: "Stop") { scan.cancel() }
        }
    }
}
