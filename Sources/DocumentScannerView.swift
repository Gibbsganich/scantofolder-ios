import SwiftUI
import VisionKit

/// Apples Dokumentenscanner (Kanten erkennen, automatisch auslösen, mehrere Seiten)
struct DocumentScannerView: UIViewControllerRepresentable {
    let OnFinish: (VNDocumentCameraScan) -> Void
    let OnCancel: () -> Void

    static var IsSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator(Parent: self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let Controller = VNDocumentCameraViewController()
        Controller.delegate = context.coordinator
        return Controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let Parent: DocumentScannerView

        init(Parent: DocumentScannerView) { self.Parent = Parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount == 0 { Parent.OnCancel() } else { Parent.OnFinish(scan) }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            Parent.OnCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            Parent.OnCancel()
        }
    }
}
