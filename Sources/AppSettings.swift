import Foundation
import CoreGraphics

/// Schlüssel für die gespeicherten Einstellungen
enum SettingsKey {
    static let RootBookmark = "RootFolderBookmark"
    static let RecentFolders = "RecentFolders"
    static let FilePrefix = "FilePrefix"
    static let DateFirst = "DateFirst"
    static let RecognizeText = "RecognizeText"
    static let Quality = "ImageQuality"
    static let AutoStartScan = "AutoStartScan"
    static let NewScanAfterSave = "NewScanAfterSave"
    static let ShowPreview = "ShowPreview"
}

enum AppInfo {
    static var Version: String {
        let Short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let Build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(Short) (\(Build))"
    }
}

/// Bildqualität im PDF (beeinflusst die Dateigröße)
enum ImageQuality: String, CaseIterable, Identifiable {
    case Small, Medium, High

    var id: String { rawValue }

    var Title: String {
        switch self {
        case .Small: return "Klein"
        case .Medium: return "Mittel"
        case .High: return "Hoch"
        }
    }

    var JpegQuality: CGFloat {
        switch self {
        case .Small: return 0.45
        case .Medium: return 0.6
        case .High: return 0.8
        }
    }

    /// Längste Bildseite in Pixeln
    var MaxPixel: CGFloat {
        switch self {
        case .Small: return 1700
        case .Medium: return 2300
        case .High: return 3300
        }
    }
}

/// Vorschlag für den Dateinamen
enum FileNamer {
    static func Make(Prefix: String, DateFirst: Bool, Date: Date = Date()) -> String {
        let Formatter = DateFormatter()
        Formatter.locale = Locale(identifier: "de_DE")
        Formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let Stamp = Formatter.string(from: Date)
        let Name = Prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if Name.isEmpty { return Stamp }
        return DateFirst ? "\(Stamp) \(Name)" : "\(Name) \(Stamp)"
    }

    /// Entfernt Zeichen, die in Dateinamen nicht erlaubt sind
    static func Clean(_ Name: String) -> String {
        var Result = Name
        for Bad in ["/", ":", "\\", "\n", "\r", "\t"] {
            Result = Result.replacingOccurrences(of: Bad, with: "-")
        }
        Result = Result.trimmingCharacters(in: .whitespacesAndNewlines)
        while Result.hasPrefix(".") { Result.removeFirst() }
        if Result.lowercased().hasSuffix(".pdf") { Result = String(Result.dropLast(4)) }
        return Result.isEmpty ? "Scan" : Result
    }
}
