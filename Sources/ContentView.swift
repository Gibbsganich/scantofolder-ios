import SwiftUI
import VisionKit

/// Ablauf: Scannen → Seiten aufbereiten (Texterkennung) → Zielordner wählen und speichern → neuer Scan
struct ContentView: View {
    @StateObject private var Folders = FolderStore.Shared

    @AppStorage(SettingsKey.AutoStartScan) private var AutoStartScan = true
    @AppStorage(SettingsKey.NewScanAfterSave) private var NewScanAfterSave = true
    @AppStorage(SettingsKey.RecognizeText) private var RecognizeText = true
    @AppStorage(SettingsKey.Quality) private var Quality: ImageQuality = .Medium

    @State private var Pages: [ScannedPage] = []
    @State private var ShowScanner = false
    @State private var ShowSettings = false
    @State private var ProcessingText: String?
    @State private var Toast: String?
    @State private var DidAutoStart = false
    @State private var ReviewId = UUID()

    var body: some View {
        ZStack {
            if Pages.isEmpty {
                StartView
            } else {
                ReviewView(
                    Pages: $Pages,
                    OnAddPages: { ShowScanner = true },
                    OnSaved: HandleSaved,
                    OnDiscard: { Pages = [] }
                )
                .id(ReviewId)
            }

            if let ProcessingText {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                    Text(ProcessingText)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .padding(28)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .fullScreenCover(isPresented: $ShowScanner) {
            DocumentScannerView(OnFinish: HandleScan, OnCancel: { ShowScanner = false })
                .ignoresSafeArea()
        }
        .sheet(isPresented: $ShowSettings) {
            SettingsView()
        }
        .task {
            guard !DidAutoStart else { return }
            DidAutoStart = true
            if AutoStartScan && Folders.RootUrl != nil && DocumentScannerView.IsSupported {
                try? await Task.sleep(nanoseconds: 400_000_000)
                ShowScanner = true
            }
        }
    }

    // MARK: Startbildschirm

    private var StartView: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer()
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 84, weight: .regular))
                    .foregroundStyle(.tint)
                Text("ScanToFolder")
                    .font(.largeTitle.bold())

                if Folders.RootUrl == nil {
                    VStack(spacing: 10) {
                        Text("Bitte zuerst den iCloud-Ordner wählen, in dem die Scans abgelegt werden.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Button("Ablageordner wählen") { ShowSettings = true }
                    }
                    .frame(maxWidth: 420)
                } else {
                    Label(Folders.RootName, systemImage: "icloud")
                        .foregroundStyle(.secondary)
                }

                Button {
                    ShowScanner = true
                } label: {
                    Label("Neuer Scan", systemImage: "camera.viewfinder")
                        .font(.title3.bold())
                        .frame(maxWidth: 320)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!DocumentScannerView.IsSupported)

                if !DocumentScannerView.IsSupported {
                    Text("Auf diesem Gerät steht der Dokumentenscanner nicht zur Verfügung.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        ShowSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Einstellungen")
                }
            }
            .overlay(alignment: .bottom) {
                if let Toast {
                    Label(Toast, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 30)
                        .padding(.horizontal)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    // MARK: Abläufe

    private func HandleScan(_ Scan: VNDocumentCameraScan) {
        ShowScanner = false
        let Count = Scan.pageCount
        let UseText = RecognizeText
        let UseQuality = Quality
        let StartIndex = Pages.count
        ProcessingText = "Seiten werden vorbereitet …"
        Task {
            var NewPages: [ScannedPage] = []
            for Index in 0..<Count {
                ProcessingText = UseText
                    ? "Texterkennung\nSeite \(StartIndex + Index + 1) von \(StartIndex + Count)"
                    : "Seite \(StartIndex + Index + 1) von \(StartIndex + Count)"
                let Page = await Task.detached(priority: .userInitiated) { () -> ScannedPage? in
                    autoreleasepool {
                        PageProcessor.Process(Scan.imageOfPage(at: Index), Quality: UseQuality, RecognizeText: UseText)
                    }
                }.value
                if let Page { NewPages.append(Page) }
            }
            if Pages.isEmpty { ReviewId = UUID() }
            Pages.append(contentsOf: NewPages)
            ProcessingText = nil
        }
    }

    private func HandleSaved(_ Message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Pages = []
        withAnimation { Toast = Message }
        Task {
            if NewScanAfterSave && DocumentScannerView.IsSupported {
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                ShowScanner = true
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            } else {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
            withAnimation { Toast = nil }
        }
    }
}
