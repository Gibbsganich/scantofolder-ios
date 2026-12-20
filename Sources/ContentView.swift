import SwiftUI
import VisionKit
import UniformTypeIdentifiers

/// Ablauf: Scannen → Seiten aufbereiten (Texterkennung) → Zielordner wählen und speichern → neuer Scan.
/// Übergebene PDF- oder Bilddateien überspringen das Scannen und führen direkt zur Ablage.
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
    @State private var SuggestedName: String?
    @State private var IsImport = false
    @State private var IncomingSeen = false
    @State private var PendingUrls: [URL] = []
    @State private var AskIncoming = false
    @State private var ImportProblem: String?

    var body: some View {
        ZStack {
            if Pages.isEmpty {
                StartView
            } else {
                ReviewView(
                    Pages: $Pages,
                    OnAddPages: { ShowScanner = true },
                    OnSaved: HandleSaved,
                    OnDiscard: { Pages = [] },
                    InitialFileName: SuggestedName,
                    OnAddFiles: { PickFiles(Append: true) }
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
        .onOpenURL { Url in
            HandleIncoming([Url])
        }
        .confirmationDialog("Es ist noch ein Dokument offen", isPresented: $AskIncoming, titleVisibility: .visible) {
            Button("Als Seiten anhängen") { ImportFiles(PendingUrls, Append: true) }
            Button("Offenes Dokument verwerfen", role: .destructive) { ImportFiles(PendingUrls, Append: false) }
            Button("Abbrechen", role: .cancel) { PendingUrls = [] }
        } message: {
            Text("Soll die übergebene Datei an das offene Dokument angehängt werden?")
        }
        .alert("Hinweis", isPresented: Binding(get: { ImportProblem != nil }, set: { if !$0 { ImportProblem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ImportProblem ?? "")
        }
        .task {
            guard !DidAutoStart else { return }
            DidAutoStart = true
            if AutoStartScan && Folders.RootUrl != nil && DocumentScannerView.IsSupported {
                try? await Task.sleep(nanoseconds: 600_000_000)
                // Nicht, wenn die App zum Öffnen einer Datei gestartet wurde
                if !IncomingSeen && Pages.isEmpty && ProcessingText == nil {
                    ShowScanner = true
                }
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

                Button {
                    PickFiles(Append: false)
                } label: {
                    Label("PDF oder Bild öffnen", systemImage: "doc.badge.arrow.up")
                        .frame(maxWidth: 320)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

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
        if Pages.isEmpty {
            IsImport = false
            SuggestedName = nil
        }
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
        let WasImport = IsImport
        Pages = []
        IsImport = false
        SuggestedName = nil
        withAnimation { Toast = Message }
        Task {
            if NewScanAfterSave && !WasImport && DocumentScannerView.IsSupported {
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                ShowScanner = true
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            } else {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
            withAnimation { Toast = nil }
        }
    }

    // MARK: Übergebene Dateien

    private func PickFiles(Append: Bool) {
        FilePicker.Present(Types: DocumentImporter.AllowedTypes) { Urls in
            guard !Urls.isEmpty else { return }
            ImportFiles(Urls, Append: Append)
        }
    }

    /// Datei aus „Teilen“ bzw. „Öffnen in“ einer anderen App
    private func HandleIncoming(_ Urls: [URL]) {
        IncomingSeen = true
        ShowScanner = false
        if Pages.isEmpty && ProcessingText == nil {
            ImportFiles(Urls, Append: false)
        } else {
            PendingUrls = Urls
            AskIncoming = true
        }
    }

    private func ImportFiles(_ Urls: [URL], Append: Bool) {
        PendingUrls = []
        let UseText = RecognizeText
        let UseQuality = Quality
        ProcessingText = "Datei wird übernommen …"
        Task {
            var NewPages: [ScannedPage] = []
            var Problems: [String] = []
            var FirstName: String?
            for (Index, Url) in Urls.enumerated() {
                if Urls.count > 1 {
                    ProcessingText = "Datei \(Index + 1) von \(Urls.count) wird übernommen …"
                }
                let Loaded = await Task.detached(priority: .userInitiated) {
                    DocumentImporter.Load(Url, Quality: UseQuality, RecognizeText: UseText)
                }.value
                NewPages.append(contentsOf: Loaded.Pages)
                Problems.append(contentsOf: Loaded.Problems)
                if FirstName == nil { FirstName = Loaded.FirstName }
            }
            ProcessingText = nil
            if !Problems.isEmpty { ImportProblem = Problems.joined(separator: "\n") }
            guard !NewPages.isEmpty else { return }
            if !Append || Pages.isEmpty {
                Pages = []
                IsImport = true
                SuggestedName = Urls.count == 1 ? FirstName : nil
                ReviewId = UUID()
            }
            Pages.append(contentsOf: NewPages)
        }
    }
}

/// Dateiauswahl von iOS („Dateien“), mehrere PDF-/Bilddateien möglich
enum FilePicker {
    private final class Delegate: NSObject, UIDocumentPickerDelegate {
        let Completion: ([URL]) -> Void
        init(Completion: @escaping ([URL]) -> Void) { self.Completion = Completion }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            Completion(urls)
            FilePicker.Current = nil
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            FilePicker.Current = nil
        }
    }

    private static var Current: Delegate?

    @MainActor
    static func Present(Types: [UTType], Completion: @escaping ([URL]) -> Void) {
        let Scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let Root = Scene?.keyWindow?.rootViewController else { return }
        var Top = Root
        while let Presented = Top.presentedViewController { Top = Presented }
        let Picker = UIDocumentPickerViewController(forOpeningContentTypes: Types, asCopy: true)
        Picker.allowsMultipleSelection = true
        let Handler = Delegate(Completion: Completion)
        Current = Handler
        Picker.delegate = Handler
        Top.present(Picker, animated: true)
    }
}
