import SwiftUI
import UniformTypeIdentifiers
import MessageUI

/// Nach dem Scan: Vorschau, Dateiname, Zielordner wählen, Speichern oder Teilen
struct ReviewView: View {
    @Binding var Pages: [ScannedPage]
    let OnAddPages: () -> Void
    let OnSaved: (String) -> Void
    let OnDiscard: () -> Void
    var InitialFileName: String? = nil
    var OnAddFiles: () -> Void = {}

    @ObservedObject private var Folders = FolderStore.Shared
    @StateObject private var Tree = FolderTreeModel()

    @AppStorage(SettingsKey.FilePrefix) private var FilePrefix = "Scan"
    @AppStorage(SettingsKey.DateFirst) private var DateFirst = true
    @AppStorage(SettingsKey.ShowPreview) private var ShowPreview = true

    @State private var FileName = ""
    @State private var SelectedPath: String?
    @State private var SearchText = ""
    @State private var Busy = false
    @State private var ConfirmDiscard = false
    @State private var ShowNewFolder = false
    @State private var NewFolderName = ""
    @State private var ErrorText: String?
    @State private var PickRoot = false
    @State private var PreviewPage: ScannedPage?
    @State private var DidSetUp = false
    @State private var BusyText = "Wird gespeichert …"
    @State private var Mail: MailDraft?
    @State private var CloudStatus: String?

    private var Cloud: CloudSettings { CloudSettings.Shared }

    var body: some View {
        NavigationStack {
            List {
                DocumentSection

                if Folders.RootUrl == nil {
                    Section {
                        Text("Es ist noch kein Ablageordner gewählt. Wähle einen Ordner in iCloud Drive – seine Unterordner erscheinen dann hier.")
                            .foregroundStyle(.secondary)
                        Button("Ablageordner wählen") { PickRoot = true }
                    }
                } else if !SearchText.isEmpty {
                    SearchSection
                } else {
                    let Recents = Folders.ExistingRecents()
                    if !Recents.isEmpty {
                        Section("Zuletzt verwendet") {
                            ForEach(Recents) { Item in
                                FolderButton(Item, Subtitle: Item.ParentPath.isEmpty ? nil : Folders.DisplayPath(Item.ParentPath))
                            }
                        }
                    }
                    Section("Ordner") {
                        ForEach(Tree.VisibleRows(RootName: Folders.RootName)) { Row in
                            TreeRow(Row)
                        }
                    }
                }

                if Folders.RootUrl != nil {
                    SearchFieldSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Scan ablegen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { TopBar }
            .safeAreaInset(edge: .bottom) { BottomBar }
            .disabled(Busy)
            .onAppear(perform: SetUp)
            .onChange(of: Folders.RootUrl) { _, NewRoot in
                Tree.Configure(Root: NewRoot)
                SelectedPath = NewRoot == nil ? nil : ""
                Tree.LoadIfNeeded("")
            }
            .onChange(of: SearchText) { _, NewText in
                if !NewText.isEmpty { Tree.BuildIndexIfNeeded() }
            }
            .confirmationDialog("Scan verwerfen?", isPresented: $ConfirmDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { OnDiscard() }
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Neuer Ordner", isPresented: $ShowNewFolder) {
                TextField("Name", text: $NewFolderName)
                Button("Anlegen") { CreateFolder() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Wird angelegt in: \(Folders.DisplayPath(SelectedPath ?? ""))")
            }
            .alert("Fehler", isPresented: Binding(get: { ErrorText != nil }, set: { if !$0 { ErrorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ErrorText ?? "")
            }
            .fileImporter(isPresented: $PickRoot, allowedContentTypes: [.folder]) { Result in
                if case .success(let Url) = Result {
                    do { try Folders.SetRoot(Url) } catch { ErrorText = error.localizedDescription }
                }
            }
            .sheet(item: $Mail) { Draft in
                MailComposeView(Draft: Draft) { Mail = nil }
                    .ignoresSafeArea()
            }
            .sheet(item: $PreviewPage) { Page in
                PagePreview(Page: Page)
            }
            .overlay {
                if Busy {
                    ProgressView(BusyText)
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    // MARK: Dokument

    private var DocumentSection: some View {
        Section {
            if ShowPreview {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(Pages.enumerated()), id: \.element.id) { Index, Page in
                        VStack(spacing: 4) {
                            Image(uiImage: Page.Thumbnail)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 120)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                            Text("\(Index + 1)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .onTapGesture { PreviewPage = Page }
                        .contextMenu {
                            Button("Ansehen", systemImage: "eye") { PreviewPage = Page }
                            if Pages.count > 1 {
                                Button("Seite löschen", systemImage: "trash", role: .destructive) {
                                    Pages.removeAll { $0.id == Page.id }
                                }
                            }
                        }
                    }
                    Menu {
                        Button("Seiten scannen", systemImage: "camera.viewfinder", action: OnAddPages)
                        Button("PDF oder Bild hinzufügen", systemImage: "doc.badge.plus", action: OnAddFiles)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.title2)
                            Text("Seiten")
                                .font(.caption)
                        }
                        .frame(width: 80, height: 120)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
            }

            HStack {
                Image(systemName: "doc.richtext")
                    .foregroundStyle(.secondary)
                TextField("Dateiname", text: $FileName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                Text(".pdf")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(Pages.count == 1 ? "1 Seite" : "\(Pages.count) Seiten")
        } footer: {
            if !Pages.contains(where: { $0.HasText }) {
                Text("Kein Text erkannt – das PDF ist nicht durchsuchbar.")
            }
        }
    }

    // MARK: Ordner

    @ViewBuilder
    private func TreeRow(_ Row: FolderTreeModel.Row) -> some View {
        let Path = Row.Item.RelativePath
        let IsSelected = SelectedPath == Path
        HStack(spacing: 6) {
            if Row.Depth > 0 {
                Color.clear.frame(width: CGFloat(Row.Depth) * 18, height: 1)
            }
            Group {
                switch Tree.HasChildren(Path) {
                case .some(true):
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { Tree.Toggle(Path) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .rotationEffect(.degrees(Tree.Expanded.contains(Path) ? 90 : 0))
                            .frame(width: 28, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                case .some(false):
                    Color.clear.frame(width: 28, height: 32)
                case .none:
                    ProgressView().controlSize(.mini).frame(width: 28, height: 32)
                }
            }
            Image(systemName: Path.isEmpty ? "icloud.fill" : (IsSelected ? "folder.fill" : "folder"))
                .foregroundStyle(.tint)
            Text(Row.Item.Name)
                .fontWeight(IsSelected ? .semibold : .regular)
                .lineLimit(1)
            Spacer(minLength: 8)
            if IsSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .fontWeight(.semibold)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { SelectedPath = Path }
        .listRowBackground(IsSelected ? Color.accentColor.opacity(0.12) : nil)
        .onAppear { Tree.LoadIfNeeded(Path) }
    }

    private func FolderButton(_ Item: FolderItem, Subtitle: String?) -> some View {
        let IsSelected = SelectedPath == Item.RelativePath
        return HStack {
            Image(systemName: IsSelected ? "folder.fill" : "folder")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(Item.Name)
                    .fontWeight(IsSelected ? .semibold : .regular)
                if let Subtitle {
                    Text(Subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            Spacer()
            if IsSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .fontWeight(.semibold)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            SelectedPath = Item.RelativePath
            Tree.Reveal(Item.RelativePath)
        }
        .listRowBackground(IsSelected ? Color.accentColor.opacity(0.12) : nil)
    }

    /// Suchfeld am Ende der Ordnerliste
    private var SearchFieldSection: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Ordner suchen", text: $SearchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !SearchText.isEmpty {
                    Button {
                        SearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Suche löschen")
                }
            }
        }
    }

    @ViewBuilder
    private var SearchSection: some View {
        if let All = Tree.AllFolders {
            let Matches = All.filter { $0.Name.localizedStandardContains(SearchText) }.prefix(200)
            Section(Matches.isEmpty ? "Keine Treffer" : "Treffer") {
                ForEach(Array(Matches)) { Item in
                    FolderButton(Item, Subtitle: Folders.DisplayPath(Item.ParentPath))
                }
            }
        } else {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Ordner werden durchsucht …")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Leisten

    @ToolbarContentBuilder
    private var TopBar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Verwerfen", role: .destructive) { ConfirmDiscard = true }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                NewFolderName = ""
                ShowNewFolder = true
            } label: {
                Image(systemName: "folder.badge.plus")
            }
            .accessibilityLabel("Neuer Ordner")
            .disabled(Folders.RootUrl == nil)

            Menu {
                Button("Seiten scannen", systemImage: "camera.viewfinder", action: OnAddPages)
                Button("PDF oder Bild hinzufügen", systemImage: "doc.badge.plus", action: OnAddFiles)
            } label: {
                Image(systemName: "doc.badge.plus")
            }
            .accessibilityLabel("Seiten hinzufügen")
        }
    }

    private var BottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: SelectedPath == nil ? "folder.badge.questionmark" : "folder.fill")
                    .foregroundStyle(.tint)
                Text(SelectedPath.map { Folders.DisplayPath($0) } ?? "Bitte Zielordner wählen")
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .foregroundStyle(SelectedPath == nil ? Color.secondary : Color.primary)
                Spacer(minLength: 0)
            }
            if let CloudStatus {
                Label(CloudStatus, systemImage: "checkmark.icloud")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                SmallButton("E-Mail", Symbol: "envelope", Action: SendEmail)
                SmallButton("Cloud", Symbol: "icloud.and.arrow.up", Action: UploadToCloud)
                SmallButton("Teilen", Symbol: "square.and.arrow.up", Action: Share)
            }
            .controlSize(.regular)
            HStack {
                Button(action: Save) {
                    Label("Speichern", systemImage: "tray.and.arrow.down.fill")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(SelectedPath == nil || Folders.RootUrl == nil)
            }
            .controlSize(.large)
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func SmallButton(_ Title: String, Symbol: String, Action: @escaping () -> Void) -> some View {
        Button(action: Action) {
            VStack(spacing: 3) {
                Image(systemName: Symbol)
                    .font(.body)
                Text(Title)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
        }
        .buttonStyle(.bordered)
    }

    // MARK: Aktionen

    /// Erstellt das PDF im Hintergrund
    private func MakePdf() async -> (Data: Data, Name: String) {
        let PagesCopy = Pages
        let Name = FileNamer.Clean(FileName)
        let Pdf = await Task.detached(priority: .userInitiated) {
            PdfBuilder.Build(Pages: PagesCopy, Title: Name)
        }.value
        return (Pdf, Name)
    }

    private func SendEmail() {
        BusyText = "PDF wird erstellt …"
        Busy = true
        Task {
            let Pdf = await MakePdf()
            Busy = false
            let FileName = Pdf.Name + ".pdf"
            let PageText = Pages.count == 1 ? "1 Seite" : "\(Pages.count) Seiten"
            if MFMailComposeViewController.canSendMail() {
                Mail = MailDraft(
                    Recipient: Cloud.EmailAddress.trimmingCharacters(in: .whitespaces),
                    Subject: Cloud.MailSubject(FileName: Pdf.Name),
                    Body: "Anbei der Scan „\(FileName)“ (\(PageText)).",
                    Attachment: Pdf.Data,
                    FileName: FileName
                )
            } else {
                // Kein Konto in Apple Mail: Anhänge gehen nur über das Teilen-Menü (z. B. Outlook)
                if let Url = WriteTemporary(Pdf.Data, Name: Pdf.Name) {
                    SharePresenter.Present([Url])
                } else {
                    ErrorText = "Das PDF konnte nicht erstellt werden."
                }
            }
        }
    }

    private func UploadToCloud() {
        BusyText = "Wird hochgeladen …"
        Busy = true
        Task {
            let Pdf = await MakePdf()
            let FileName = Pdf.Name + ".pdf"
            do {
                try await CloudUploader.Upload(Pdf.Data, FileName: FileName, Prefs: Cloud)
                Busy = false
                if Cloud.FinishAfterUpload {
                    OnSaved("„\(FileName)“ in der Cloud gespeichert")
                } else {
                    CloudStatus = "In der Cloud gespeichert: \(FileName)"
                }
            } catch {
                Busy = false
                ErrorText = error.localizedDescription
            }
        }
    }

    private func WriteTemporary(_ Pdf: Data, Name: String) -> URL? {
        let Folder = FileManager.default.temporaryDirectory.appendingPathComponent("Teilen", isDirectory: true)
        try? FileManager.default.removeItem(at: Folder)
        try? FileManager.default.createDirectory(at: Folder, withIntermediateDirectories: true)
        let File = Folder.appendingPathComponent(Name + ".pdf")
        do {
            try Pdf.write(to: File, options: .atomic)
            return File
        } catch {
            return nil
        }
    }

    private func SetUp() {
        guard !DidSetUp else { return }
        DidSetUp = true
        FileName = InitialFileName.map { FileNamer.Clean($0) } ?? FileNamer.Make(Prefix: FilePrefix, DateFirst: DateFirst)
        Tree.Configure(Root: Folders.RootUrl)
        guard Folders.RootUrl != nil else { return }
        Tree.LoadIfNeeded("")
        if let Last = Folders.ExistingRecents(Limit: 1).first {
            SelectedPath = Last.RelativePath
            Tree.Reveal(Last.RelativePath)
        } else {
            SelectedPath = ""
        }
    }

    private func Save() {
        guard let Path = SelectedPath, let Folder = Folders.Url(for: Path) else { return }
        let PagesCopy = Pages
        let Name = FileNamer.Clean(FileName)
        BusyText = "Wird gespeichert …"
        Busy = true
        Task {
            do {
                let Saved = try await Task.detached(priority: .userInitiated) { () throws -> URL in
                    let Data = PdfBuilder.Build(Pages: PagesCopy, Title: Name)
                    return try FolderStore.Write(Data, FileName: Name, Into: Folder)
                }.value
                Folders.AddRecent(Path)
                Busy = false
                OnSaved("„\(Saved.lastPathComponent)“ gespeichert in \(Path.isEmpty ? Folders.RootName : (Path as NSString).lastPathComponent)")
            } catch {
                Busy = false
                ErrorText = error.localizedDescription
            }
        }
    }

    private func Share() {
        BusyText = "PDF wird erstellt …"
        Busy = true
        Task {
            let Pdf = await MakePdf()
            Busy = false
            if let Url = WriteTemporary(Pdf.Data, Name: Pdf.Name) {
                SharePresenter.Present([Url])
            } else {
                ErrorText = "Das PDF konnte nicht erstellt werden."
            }
        }
    }

    private func CreateFolder() {
        let Name = NewFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ParentPath = SelectedPath ?? ""
        guard !Name.isEmpty, let Parent = Folders.Url(for: ParentPath) else { return }
        do {
            let Created = try FolderStore.CreateFolder(Named: Name, In: Parent)
            let NewPath = ParentPath.isEmpty ? Created : ParentPath + "/" + Created
            Tree.Reload(ParentPath)
            Tree.Expanded.insert(ParentPath)
            Tree.Reveal(NewPath)
            SelectedPath = NewPath
            SearchText = ""
        } catch {
            ErrorText = error.localizedDescription
        }
    }
}

/// Große Ansicht einer Seite
private struct PagePreview: View {
    let Page: ScannedPage
    @Environment(\.dismiss) private var Dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                if let Image = Page.LargeImage() {
                    SwiftUI.Image(uiImage: Image)
                        .resizable()
                        .scaledToFit()
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Page.HasText ? "Seite (Text erkannt)" : "Seite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { Dismiss() }
                }
            }
        }
    }
}

/// Öffnet das übliche Teilen-Menü von iOS
enum SharePresenter {
    @MainActor
    static func Present(_ Items: [Any]) {
        let Scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let Root = Scene?.keyWindow?.rootViewController else { return }
        var Top = Root
        while let Presented = Top.presentedViewController { Top = Presented }
        let Controller = UIActivityViewController(activityItems: Items, applicationActivities: nil)
        if let Popover = Controller.popoverPresentationController {
            Popover.sourceView = Top.view
            Popover.sourceRect = CGRect(x: Top.view.bounds.midX, y: Top.view.bounds.maxY - 70, width: 1, height: 1)
            Popover.permittedArrowDirections = [.down]
        }
        Top.present(Controller, animated: true)
    }
}

/// Inhalt einer E-Mail mit dem PDF als Anhang
struct MailDraft: Identifiable {
    let id = UUID()
    let Recipient: String
    let Subject: String
    let Body: String
    let Attachment: Data
    let FileName: String
}

struct MailComposeView: UIViewControllerRepresentable {
    let Draft: MailDraft
    let OnFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(OnFinish: OnFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let Controller = MFMailComposeViewController()
        Controller.mailComposeDelegate = context.coordinator
        if !Draft.Recipient.isEmpty { Controller.setToRecipients([Draft.Recipient]) }
        Controller.setSubject(Draft.Subject)
        Controller.setMessageBody(Draft.Body, isHTML: false)
        Controller.addAttachmentData(Draft.Attachment, mimeType: "application/pdf", fileName: Draft.FileName)
        return Controller
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) { }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let OnFinish: () -> Void

        init(OnFinish: @escaping () -> Void) {
            self.OnFinish = OnFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            OnFinish()
        }
    }
}
