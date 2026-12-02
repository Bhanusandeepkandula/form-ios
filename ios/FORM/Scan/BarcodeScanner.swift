import SwiftUI
import VisionKit

/// Reads the barcode on a pack with VisionKit, on the iPhone. The first code read closes it;
/// FORM then looks the code up in its offline food database (Open Food Facts India).
struct BarcodeScannerView: View {
    let onCode: @MainActor (String) -> Void
    let onCancel: @MainActor () -> Void

    private var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        ZStack(alignment: .bottom) {
            if canScan {
                BarcodeDataScanner(onCode: onCode).ignoresSafeArea()
                Text("Point at the barcode on the pack")
                    .textStyle(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.m)
                    .padding(.vertical, Space.s)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .padding(.bottom, Space.xl)
                    .accessibilityIdentifier("barcode.hint")
            } else {
                ContentUnavailableView("Barcode scanning isn't available", systemImage: "barcode.viewfinder",
                                       description: Text("Allow the camera for FORM in Settings, or search for the food by name."))
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                Haptics.tap()
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(canScan ? .white : Palette.ink)
                    .frame(width: Size.glassControl, height: Size.glassControl)
                    .controlGlass(Circle())
            }
            .buttonStyle(.plain)
            .padding(Space.gutter)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("barcode.close")
        }
        .background(canScan ? Color.black : Palette.surface)
    }
}

private struct BarcodeDataScanner: UIViewControllerRepresentable {
    let onCode: @MainActor (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                                qualityLevel: .balanced, recognizesMultipleItems: false,
                                                isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: @MainActor (String) -> Void
        private var done = false

        init(onCode: @escaping @MainActor (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue, !code.isEmpty {
                    done = true
                    dataScanner.stopScanning()
                    Haptics.success()
                    onCode(code)
                    return
                }
            }
        }
    }
}
