import UIKit
import PDFKit
import UniformTypeIdentifiers

/// Liest übergebene PDF- und Bilddateien ein (aus „Teilen“/„Öffnen in“ oder aus „Datei öffnen“)
enum DocumentImporter {
    static let AllowedTypes: [UTType] = [.pdf, .image]

    struct Result {
        var Pages: [ScannedPage] = []
        var Problems: [String] = []
        /// Name der Datei ohne Endung (bei genau einer Datei als Dateiname vorgeschlagen)
        var FirstName: String?
    }

    /// Liest die Datei. Bilder werden wie Scans aufbereitet (verkleinert, Texterkennung).
    static func Load(_ Url: URL, Quality: ImageQuality, RecognizeText: Bool) -> Result {
        var Output = Result()
        Output.FirstName = Url.deletingPathExtension().lastPathComponent

        let Access = Url.startAccessingSecurityScopedResource()
        defer { if Access { Url.stopAccessingSecurityScopedResource() } }

        var FileData: Data?
        var CoordinatorError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: Url, options: [], error: &CoordinatorError) { ReadUrl in
            FileData = try? Data(contentsOf: ReadUrl)
        }
        if FileData == nil { FileData = try? Data(contentsOf: Url) }

        // Kopien im Posteingang der App wieder entfernen
        if Url.path.contains("/Documents/Inbox/") {
            try? FileManager.default.removeItem(at: Url)
        }

        guard let FileData, !FileData.isEmpty else {
            Output.Problems.append("„\(Url.lastPathComponent)“ konnte nicht gelesen werden.")
            return Output
        }

        let FileType = UTType(filenameExtension: Url.pathExtension)
        let LooksLikePdf = FileType?.conforms(to: .pdf) == true || FileData.starts(with: Array("%PDF".utf8))

        if LooksLikePdf {
            guard let Document = PDFDocument(data: FileData) else {
                Output.Problems.append("„\(Url.lastPathComponent)“ ist keine gültige PDF-Datei.")
                return Output
            }
            if Document.isLocked {
                Output.Problems.append("„\(Url.lastPathComponent)“ ist mit einem Kennwort geschützt und kann nicht übernommen werden.")
                return Output
            }
            let Source = ImportedPdf(Document: Document, OriginalData: FileData)
            for Index in 0..<Document.pageCount {
                if let Page = Document.page(at: Index) {
                    Output.Pages.append(ScannedPage.FromPdf(Page, Source: Source))
                }
            }
            if Output.Pages.isEmpty {
                Output.Problems.append("„\(Url.lastPathComponent)“ enthält keine Seiten.")
            }
            return Output
        }

        guard let Image = UIImage(data: FileData),
              let Page = autoreleasepool(invoking: { PageProcessor.Process(Image, Quality: Quality, RecognizeText: RecognizeText) }) else {
            Output.Problems.append("„\(Url.lastPathComponent)“ ist weder ein Bild noch eine PDF-Datei.")
            return Output
        }
        Output.Pages.append(Page)
        return Output
    }
}
