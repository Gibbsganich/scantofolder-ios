import Foundation
import SwiftUI

/// Ein Ordner unterhalb des Ablageordners; RelativePath "" ist der Ablageordner selbst
struct FolderItem: Identifiable, Hashable {
    let RelativePath: String
    let Name: String

    var id: String { RelativePath }

    var ParentPath: String {
        guard let Index = RelativePath.lastIndex(of: "/") else { return "" }
        return String(RelativePath[..<Index])
    }
}

enum FolderError: LocalizedError {
    case NoRootFolder
    case FolderMissing

    var errorDescription: String? {
        switch self {
        case .NoRootFolder: return "Es ist noch kein Ablageordner gewählt (Einstellungen)."
        case .FolderMissing: return "Der Zielordner wurde nicht gefunden. Bitte einen anderen Ordner wählen."
        }
    }
}

/// Verwaltet den in den Einstellungen gewählten iCloud-Ordner und speichert Dateien dort
@MainActor
final class FolderStore: ObservableObject {
    static let Shared = FolderStore()

    @Published private(set) var RootUrl: URL?
    @Published private(set) var RecentPaths: [String] = []

    var RootName: String { RootUrl?.lastPathComponent ?? "" }

    private var AccessStarted = false

    private init() {
        RecentPaths = UserDefaults.standard.stringArray(forKey: SettingsKey.RecentFolders) ?? []
        ResolveRoot()
    }

    // MARK: Ablageordner

    func SetRoot(_ Url: URL) throws {
        let Ok = Url.startAccessingSecurityScopedResource()
        defer { if Ok { Url.stopAccessingSecurityScopedResource() } }
        let Bookmark = try Url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(Bookmark, forKey: SettingsKey.RootBookmark)
        RecentPaths = []
        UserDefaults.standard.set(RecentPaths, forKey: SettingsKey.RecentFolders)
        ResolveRoot()
    }

    func ResolveRoot() {
        if AccessStarted, let Old = RootUrl {
            Old.stopAccessingSecurityScopedResource()
            AccessStarted = false
        }
        guard let Bookmark = UserDefaults.standard.data(forKey: SettingsKey.RootBookmark) else {
            RootUrl = nil
            return
        }
        var Stale = false
        guard let Url = try? URL(resolvingBookmarkData: Bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &Stale) else {
            RootUrl = nil
            return
        }
        AccessStarted = Url.startAccessingSecurityScopedResource()
        if Stale, let Fresh = try? Url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(Fresh, forKey: SettingsKey.RootBookmark)
        }
        RootUrl = Url
    }

    func Url(for RelativePath: String) -> URL? {
        guard let Root = RootUrl else { return nil }
        return RelativePath.isEmpty ? Root : Root.appendingPathComponent(RelativePath, isDirectory: true)
    }

    func DisplayPath(_ RelativePath: String) -> String {
        RelativePath.isEmpty ? RootName : RootName + " › " + RelativePath.replacingOccurrences(of: "/", with: " › ")
    }

    // MARK: Zuletzt verwendet

    func AddRecent(_ RelativePath: String) {
        var List = RecentPaths.filter { $0 != RelativePath }
        List.insert(RelativePath, at: 0)
        RecentPaths = Array(List.prefix(8))
        UserDefaults.standard.set(RecentPaths, forKey: SettingsKey.RecentFolders)
    }

    /// Zuletzt verwendete Ordner, die noch existieren
    func ExistingRecents(Limit: Int = 5) -> [FolderItem] {
        RecentPaths.compactMap { Path -> FolderItem? in
            guard let Url = Url(for: Path) else { return nil }
            var IsDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: Url.path, isDirectory: &IsDirectory), IsDirectory.boolValue else { return nil }
            return FolderItem(RelativePath: Path, Name: Path.isEmpty ? RootName : Url.lastPathComponent)
        }
        .prefix(Limit)
        .map { $0 }
    }

    // MARK: Dateisystem (läuft im Hintergrund)

    /// Unterordner eines Ordners, alphabetisch sortiert
    nonisolated static func ListSubfolders(_ Url: URL, ParentPath: String) -> [FolderItem] {
        var Items: [URL] = []
        var CoordinatorError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: Url, options: [], error: &CoordinatorError) { ReadUrl in
            Items = (try? FileManager.default.contentsOfDirectory(
                at: ReadUrl,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles])) ?? []
        }
        if Items.isEmpty && CoordinatorError != nil {
            Items = (try? FileManager.default.contentsOfDirectory(
                at: Url,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles])) ?? []
        }
        return Items
            .filter { Item in
                let Values = try? Item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                return Values?.isDirectory == true && Values?.isPackage != true
            }
            .map { Item in
                let Name = Item.lastPathComponent
                return FolderItem(RelativePath: ParentPath.isEmpty ? Name : ParentPath + "/" + Name, Name: Name)
            }
            .sorted { $0.Name.localizedStandardCompare($1.Name) == .orderedAscending }
    }

    /// Alle Ordner unterhalb des Ablageordners (für die Suche)
    nonisolated static func ListAllFolders(Root: URL, Limit: Int = 20000) -> [FolderItem] {
        var Result: [FolderItem] = []
        var Queue: [(URL, String)] = [(Root, "")]
        var Index = 0
        while Index < Queue.count && Result.count < Limit {
            let (Url, Path) = Queue[Index]
            Index += 1
            for Item in ListSubfolders(Url, ParentPath: Path) {
                Result.append(Item)
                Queue.append((Url.appendingPathComponent(Item.Name, isDirectory: true), Item.RelativePath))
            }
        }
        return Result
    }

    /// Speichert die Datei; bei gleichem Namen wird " (2)", " (3)" … angehängt
    nonisolated static func Write(_ Data: Data, FileName: String, Into Folder: URL) throws -> URL {
        let Base = FileNamer.Clean(FileName)
        var IsDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: Folder.path, isDirectory: &IsDirectory), IsDirectory.boolValue else {
            throw FolderError.FolderMissing
        }
        func Exists(_ Name: String) -> Bool {
            FileManager.default.fileExists(atPath: Folder.appendingPathComponent(Name).path)
                || FileManager.default.fileExists(atPath: Folder.appendingPathComponent(".\(Name).icloud").path)
        }
        var Name = Base + ".pdf"
        var Number = 2
        while Exists(Name) {
            Name = "\(Base) (\(Number)).pdf"
            Number += 1
        }
        let Target = Folder.appendingPathComponent(Name)
        var CoordinatorError: NSError?
        var WriteError: Error?
        NSFileCoordinator().coordinate(writingItemAt: Target, options: .forReplacing, error: &CoordinatorError) { WriteUrl in
            do {
                try Data.write(to: WriteUrl, options: .atomic)
            } catch {
                WriteError = error
            }
        }
        if let Failure = CoordinatorError ?? WriteError { throw Failure }
        return Target
    }

    nonisolated static func CreateFolder(Named Name: String, In Parent: URL) throws -> String {
        let Clean = FileNamer.Clean(Name)
        let Target = Parent.appendingPathComponent(Clean, isDirectory: true)
        var CoordinatorError: NSError?
        var CreateError: Error?
        NSFileCoordinator().coordinate(writingItemAt: Target, options: [], error: &CoordinatorError) { WriteUrl in
            do {
                try FileManager.default.createDirectory(at: WriteUrl, withIntermediateDirectories: false)
            } catch {
                CreateError = error
            }
        }
        if let Failure = CoordinatorError ?? CreateError { throw Failure }
        return Clean
    }
}

/// Aufklappbarer Ordnerbaum; Unterordner werden erst bei Bedarf gelesen
@MainActor
final class FolderTreeModel: ObservableObject {
    struct Row: Identifiable {
        let Item: FolderItem
        let Depth: Int
        var id: String { Item.id }
    }

    @Published private(set) var Children: [String: [FolderItem]] = [:]
    @Published var Expanded: Set<String> = [""]
    @Published private(set) var AllFolders: [FolderItem]?
    @Published private(set) var Indexing = false

    private var Loading: Set<String> = []
    private var RootUrl: URL?

    func Configure(Root: URL?) {
        guard Root != RootUrl else { return }
        RootUrl = Root
        Children = [:]
        Expanded = [""]
        AllFolders = nil
        Loading = []
    }

    private func Url(for Path: String) -> URL? {
        guard let Root = RootUrl else { return nil }
        return Path.isEmpty ? Root : Root.appendingPathComponent(Path, isDirectory: true)
    }

    func LoadIfNeeded(_ Path: String) {
        guard Children[Path] == nil, !Loading.contains(Path), let Url = Url(for: Path) else { return }
        Loading.insert(Path)
        Task {
            let Items = await Task.detached(priority: .userInitiated) {
                FolderStore.ListSubfolders(Url, ParentPath: Path)
            }.value
            Children[Path] = Items
            Loading.remove(Path)
        }
    }

    func Reload(_ Path: String) {
        Children[Path] = nil
        Loading.remove(Path)
        AllFolders = nil
        LoadIfNeeded(Path)
    }

    func HasChildren(_ Path: String) -> Bool? {
        guard let List = Children[Path] else { return nil }
        return !List.isEmpty
    }

    func Toggle(_ Path: String) {
        if Expanded.contains(Path) {
            Expanded.remove(Path)
        } else {
            Expanded.insert(Path)
            LoadIfNeeded(Path)
        }
    }

    /// Klappt alle übergeordneten Ordner auf, damit der Ordner sichtbar ist
    func Reveal(_ Path: String) {
        Expanded.insert("")
        var Current = ""
        for Component in Path.split(separator: "/").dropLast() {
            Current = Current.isEmpty ? String(Component) : Current + "/" + Component
            Expanded.insert(Current)
            LoadIfNeeded(Current)
        }
        LoadIfNeeded("")
    }

    func VisibleRows(RootName: String) -> [Row] {
        var Result: [Row] = [Row(Item: FolderItem(RelativePath: "", Name: RootName), Depth: 0)]
        func Add(_ Path: String, Depth: Int) {
            guard Expanded.contains(Path), let List = Children[Path] else { return }
            for Item in List {
                Result.append(Row(Item: Item, Depth: Depth))
                Add(Item.RelativePath, Depth: Depth + 1)
            }
        }
        Add("", Depth: 1)
        return Result
    }

    func BuildIndexIfNeeded() {
        guard AllFolders == nil, !Indexing, let Root = RootUrl else { return }
        Indexing = true
        Task {
            let List = await Task.detached(priority: .userInitiated) {
                FolderStore.ListAllFolders(Root: Root)
            }.value
            AllFolders = List
            Indexing = false
        }
    }
}
