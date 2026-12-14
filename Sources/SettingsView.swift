import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject private var Folders = FolderStore.Shared
    @Environment(\.dismiss) private var Dismiss

    @AppStorage(SettingsKey.FilePrefix) private var FilePrefix = "Scan"
    @AppStorage(SettingsKey.DateFirst) private var DateFirst = true
    @AppStorage(SettingsKey.RecognizeText) private var RecognizeText = true
    @AppStorage(SettingsKey.Quality) private var Quality: ImageQuality = .Medium
    @AppStorage(SettingsKey.AutoStartScan) private var AutoStartScan = true
    @AppStorage(SettingsKey.NewScanAfterSave) private var NewScanAfterSave = true

    @State private var PickRoot = false
    @State private var ErrorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Image(systemName: "icloud")
                            .foregroundStyle(.tint)
                        Text(Folders.RootUrl == nil ? "Nicht gewählt" : Folders.RootName)
                            .foregroundStyle(Folders.RootUrl == nil ? Color.secondary : Color.primary)
                    }
                    Button(Folders.RootUrl == nil ? "Ordner wählen …" : "Anderen Ordner wählen …") {
                        PickRoot = true
                    }
                } header: {
                    Text("Ablageordner")
                } footer: {
                    Text("Wähle in „Dateien“ einen Ordner in iCloud Drive. Nach jedem Scan werden dieser Ordner und alle Unterordner zur Auswahl angezeigt.")
                }

                Section {
                    TextField("Bezeichnung", text: $FilePrefix)
                    Toggle("Datum voranstellen", isOn: $DateFirst)
                    LabeledContent("Beispiel", value: FileNamer.Make(Prefix: FilePrefix, DateFirst: DateFirst) + ".pdf")
                } header: {
                    Text("Dateiname")
                } footer: {
                    Text("Der Name kann vor dem Speichern jederzeit geändert werden.")
                }

                Section {
                    Toggle("Texterkennung (durchsuchbares PDF)", isOn: $RecognizeText)
                    Picker("Bildqualität", selection: $Quality) {
                        ForEach(ImageQuality.allCases) { Item in
                            Text(Item.Title).tag(Item)
                        }
                    }
                    Toggle("Scanner beim Start öffnen", isOn: $AutoStartScan)
                    Toggle("Nach dem Speichern neuer Scan", isOn: $NewScanAfterSave)
                } header: {
                    Text("Scannen")
                } footer: {
                    Text("Bildqualität „Mittel“ ergibt meist 150–400 KB pro Seite.")
                }

                Section {
                    LabeledContent("Version", value: AppInfo.Version)
                    Text("© 2026 Bernd Schieferdecker")
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("Scans und Texterkennung werden ausschließlich auf diesem Gerät verarbeitet.")
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { Dismiss() }
                }
            }
            .fileImporter(isPresented: $PickRoot, allowedContentTypes: [.folder]) { Result in
                if case .success(let Url) = Result {
                    do { try Folders.SetRoot(Url) } catch { ErrorText = error.localizedDescription }
                }
            }
            .alert("Fehler", isPresented: Binding(get: { ErrorText != nil }, set: { if !$0 { ErrorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(ErrorText ?? "")
            }
        }
    }
}
