import SwiftUI
import VisionKit
import WexClient

/// Live camera scanning for the QR code `wex-server pair` prints. Reports the first code
/// that reads as a server link.
struct QRScannerView: UIViewControllerRepresentable {
    let found: (HostLink) -> Void

    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .fast,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(found: found)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let found: (HostLink) -> Void
        private var done = false

        init(found: @escaping (HostLink) -> Void) {
            self.found = found
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                guard case let .barcode(code) = item, let text = code.payloadStringValue,
                      let link = HostLink(scanned: text) else { continue }
                done = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                found(link)
                return
            }
        }
    }
}
