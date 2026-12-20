import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @ObservedObject private var Folders = FolderStore.Shared
    @Environment(\.dismiss) private var Dismiss

    @AppStorage(SettingsKey.FilePrefix) private var FilePrefix = "Scan"
    @AppStorage(SettingsKey.DateFirst) private var DateFirst = true
    @AppStorage(SettingsKey.RecognizeText) private var RecognizeText = true
    @AppStorage(SettingsKey.Quality) private var Quality: ImageQuality = .Medium
    @AppStorage(SettingsKey.AutoStartScan) private var AutoStartScan = true
    @AppStorage(SettingsKey.NewScanAfterSave) private var NewScanAfterSave = true
    @AppStorage(SettingsKey.ShowPreview) private var ShowPreview = true

    @Bindable private var Cloud = CloudSettings.Shared

    @State private var PickRoot = false
    @State private var LinkCopied = false

    /// Beispieladresse im Hinweis unter „Cloud“; Antippen kopiert sie in die Zwischenablage.
    private static let ExampleLink = "https://cloud.de/remote.php/dav/files/Name/Ordner"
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
                    Toggle("Vorschau anzeigen", isOn: $ShowPreview)
                } header: {
                    Text("Scannen")
                } footer: {
                    Text("Bildqualität „Mittel“ ergibt meist 150–400 KB pro Seite. Ohne Vorschau zeigt die Ablage nur den Dateinamen und bietet mehr Platz für die Ordner.")
                }

                Section {
                    TextField("Empfänger", text: $Cloud.EmailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Betreff (Präfix)", text: $Cloud.EmailSubject)
                } header: {
                    Text("E-Mail")
                } footer: {
                    Text("Das PDF wird als Anhang in eine neue E-Mail eingefügt. Ist in Apple Mail kein Konto eingerichtet, öffnet sich stattdessen das Teilen-Menü (z. B. für Outlook).")
                }

                Section {
                    Picker("Zugang", selection: $Cloud.CloudMode) {
                        ForEach(CloudModeKind.allCases) { Kind in
                            Text(Kind.DisplayName).tag(Kind)
                        }
                    }
                    if Cloud.CloudMode == .Share {
                        TextField("Freigabe-Link", text: $Cloud.ShareLink)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Passwort der Freigabe (falls gesetzt)", text: $Cloud.SharePassword)
                    } else {
                        TextField("Ordner-Adresse (WebDAV)", text: $Cloud.CloudUrl, axis: .vertical)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Benutzername", text: $Cloud.CloudUser)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("App-Passwort", text: $Cloud.CloudPassword)
                    }
                    Toggle("Nach Upload neuer Scan", isOn: $Cloud.FinishAfterUpload)
                } header: {
                    Text("Cloud")
                } footer: {
                    CloudFooter
                }

                Section {
                    LabeledContent("Version", value: AppInfo.Version)
                    Text("© 2026 Bernd Schieferdecker")
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("Scans und Texterkennung werden ausschließlich auf diesem Gerät verarbeitet. Passwörter liegen im Schlüsselbund.")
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

    /// Hinweis unter dem Abschnitt „Cloud“. Der Beispiel-Link öffnet keinen Browser, sondern wird kopiert.
    @ViewBuilder
    private var CloudFooter: some View {
        if Cloud.CloudMode == .Share {
            Text("Ordner in der Cloud per Link freigeben mit der Berechtigung „Dateiablage (nur Hochladen)“.")
        } else {
            Text(CloudHint)
                .environment(\.openURL, OpenURLAction { Url in
                    UIPasteboard.general.string = Url.absoluteString
                    LinkCopied = true
                    return .handled
                })
        }
    }

    /// Hinweistext mit dem Beispiel-Link (nur einmal, als antippbarer Link).
    private var CloudHint: AttributedString {
        var Hint = AttributedString("Vollständige WebDAV-Adresse des Zielordners, z. B. ")
        var Link = AttributedString(Self.ExampleLink)
        Link.link = URL(string: Self.ExampleLink)
        Hint += Link
        Hint += AttributedString((LinkCopied ? " (kopiert)" : "") + ". App-Passwort unter Nextcloud so erzeugen: Persönliche Einstellungen → Sicherheit.")
        return Hint
    }
}
