import Foundation
import Observation
import Security

enum AppError: LocalizedError {
    case Message(String)

    var errorDescription: String? {
        switch self {
        case .Message(let Text): return Text
        }
    }
}

enum CloudModeKind: String, CaseIterable, Identifiable {
    case Share
    case User

    var id: String { rawValue }

    var DisplayName: String {
        switch self {
        case .Share: return "Öffentlicher Upload-Link"
        case .User: return "Benutzerkonto"
        }
    }
}

/// Einstellungen für E-Mail und Cloud (wie in Dictate). Passwörter liegen im Schlüsselbund.
@MainActor
@Observable
final class CloudSettings {
    static let Shared = CloudSettings()

    @ObservationIgnored private let Store = UserDefaults.standard

    var EmailAddress: String { didSet { Store.set(EmailAddress, forKey: "EmailAddress") } }
    var EmailSubject: String { didSet { Store.set(EmailSubject, forKey: "EmailSubject") } }
    var CloudMode: CloudModeKind { didSet { Store.set(CloudMode.rawValue, forKey: "CloudMode") } }
    var ShareLink: String { didSet { Store.set(ShareLink, forKey: "ShareLink") } }
    var SharePassword: String { didSet { KeychainStore.Save(SharePassword, Key: "SharePassword") } }
    var CloudUrl: String { didSet { Store.set(CloudUrl, forKey: "CloudUrl") } }
    var CloudUser: String { didSet { Store.set(CloudUser, forKey: "CloudUser") } }
    var CloudPassword: String { didSet { KeychainStore.Save(CloudPassword, Key: "CloudPassword") } }
    /// Nach erfolgreichem Upload ist der Scan erledigt (wie nach dem Speichern: neuer Scan)
    var FinishAfterUpload: Bool { didSet { Store.set(FinishAfterUpload, forKey: "FinishAfterUpload") } }

    private init() {
        let Defaults = UserDefaults.standard
        EmailAddress = Defaults.string(forKey: "EmailAddress") ?? ""
        EmailSubject = Defaults.string(forKey: "EmailSubject") ?? "Scan"
        CloudMode = CloudModeKind(rawValue: Defaults.string(forKey: "CloudMode") ?? "") ?? .Share
        ShareLink = Defaults.string(forKey: "ShareLink") ?? ""
        SharePassword = KeychainStore.Load("SharePassword")
        CloudUrl = Defaults.string(forKey: "CloudUrl") ?? ""
        CloudUser = Defaults.string(forKey: "CloudUser") ?? ""
        CloudPassword = KeychainStore.Load("CloudPassword")
        FinishAfterUpload = Defaults.bool(forKey: "FinishAfterUpload")
    }

    func MailSubject(FileName: String) -> String {
        let Prefix = EmailSubject.trimmingCharacters(in: .whitespaces)
        return Prefix.isEmpty ? FileName : "\(Prefix) \(FileName)"
    }
}

/// Lädt das PDF per WebDAV in die Nextcloud (DMP-Cloud)
@MainActor
enum CloudUploader {
    static func Upload(_ Content: Data, FileName: String, Prefs: CloudSettings) async throws {
        var Request: URLRequest
        var TargetFolder = ""

        switch Prefs.CloudMode {
        case .Share:
            guard let Share = ParseShareLink(Prefs.ShareLink),
                  let Url = URL(string: Share.Base + "/public.php/webdav/" + Encode(FileName)) else {
                throw AppError.Message("Bitte in den Einstellungen einen gültigen Freigabe-Link eintragen.")
            }
            Request = URLRequest(url: Url)
            Request.setValue(BasicAuth(Share.Token, Prefs.SharePassword), forHTTPHeaderField: "Authorization")
            Request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")

        case .User:
            // Feld enthält die vollständige WebDAV-Adresse des Zielordners,
            // z. B. https://cloud.kanzlei.de/remote.php/dav/files/Name/Ordner
            let FolderUrl = Prefs.CloudUrl.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !FolderUrl.isEmpty, !Prefs.CloudUser.isEmpty, !Prefs.CloudPassword.isEmpty else {
                throw AppError.Message("Bitte in den Einstellungen die Ordner-Adresse, den Benutzer und das App-Passwort eintragen.")
            }
            TargetFolder = FolderUrl
            guard FolderUrl.lowercased().hasPrefix("http"), let Url = URL(string: FolderUrl + "/" + Encode(FileName)) else {
                throw AppError.Message("Die Ordner-Adresse ist ungültig. Sie muss mit https:// beginnen.")
            }
            Request = URLRequest(url: Url)
            Request.setValue(BasicAuth(Prefs.CloudUser, Prefs.CloudPassword), forHTTPHeaderField: "Authorization")
        }

        Request.httpMethod = "PUT"
        Request.setValue("application/pdf", forHTTPHeaderField: "Content-Type")
        Request.timeoutInterval = 180

        let Response: URLResponse
        do {
            (_, Response) = try await URLSession.shared.upload(for: Request, from: Content)
        } catch {
            throw AppError.Message("Server nicht erreichbar: \(error.localizedDescription)")
        }

        guard let Http = Response as? HTTPURLResponse else {
            throw AppError.Message("Unerwartete Antwort vom Server.")
        }
        switch Http.statusCode {
        case 200..<300:
            return
        case 401, 403:
            throw AppError.Message("Zugangsdaten abgelehnt oder die Freigabe erlaubt kein Hochladen.")
        case 404, 409:
            throw AppError.Message("Zielordner nicht gefunden:\n\(TargetFolder.isEmpty ? Prefs.ShareLink : TargetFolder)")
        case 413:
            throw AppError.Message("Die Datei ist für den Server zu groß.")
        default:
            throw AppError.Message("Der Server meldet Fehler \(Http.statusCode).")
        }
    }

    /// Zerlegt https://cloud.example.de/s/AbCd123 in Server-Adresse und Freigabe-Token.
    static func ParseShareLink(_ Link: String) -> (Base: String, Token: String)? {
        let Trimmed = Link.trimmingCharacters(in: .whitespaces)
        let Pattern = "^(https?://.+?)(?:/index\\.php)?/s/([A-Za-z0-9]+)"
        guard let Regex = try? NSRegularExpression(pattern: Pattern),
              let Match = Regex.firstMatch(in: Trimmed, range: NSRange(Trimmed.startIndex..., in: Trimmed)),
              let BaseRange = Range(Match.range(at: 1), in: Trimmed),
              let TokenRange = Range(Match.range(at: 2), in: Trimmed) else { return nil }
        return (String(Trimmed[BaseRange]), String(Trimmed[TokenRange]))
    }

    private static func Encode(_ Value: String) -> String {
        var Allowed = CharacterSet.urlPathAllowed
        Allowed.remove(charactersIn: "/")
        return Value.addingPercentEncoding(withAllowedCharacters: Allowed) ?? Value
    }

    private static func BasicAuth(_ User: String, _ Password: String) -> String {
        "Basic " + Data("\(User):\(Password)".utf8).base64EncodedString()
    }
}

enum KeychainStore {
    private static let Service = "ScanToFolder"

    private static func BaseQuery(_ Key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Service,
            kSecAttrAccount as String: Key
        ]
    }

    static func Save(_ Value: String, Key: String) {
        SecItemDelete(BaseQuery(Key) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "Fallback." + Key)
        guard !Value.isEmpty else { return }
        var Query = BaseQuery(Key)
        Query[kSecValueData as String] = Data(Value.utf8)
        Query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(Query as CFDictionary, nil) != errSecSuccess {
            // Falls der Schlüsselbund nicht verfügbar ist (z. B. bei bestimmten Signaturen)
            UserDefaults.standard.set(Value, forKey: "Fallback." + Key)
        }
    }

    static func Load(_ Key: String) -> String {
        var Query = BaseQuery(Key)
        Query[kSecReturnData as String] = true
        Query[kSecMatchLimit as String] = kSecMatchLimitOne
        var Item: CFTypeRef?
        if SecItemCopyMatching(Query as CFDictionary, &Item) == errSecSuccess, let Data = Item as? Data {
            return String(decoding: Data, as: UTF8.self)
        }
        return UserDefaults.standard.string(forKey: "Fallback." + Key) ?? ""
    }
}
