import UIKit
import Vision
import CoreText

/// Eine erkannte Textzeile; Rechteck relativ zur Seite (0…1, Ursprung oben links)
struct RecognizedLine {
    let Text: String
    let Box: CGRect
}

/// Eine gescannte Seite: komprimiertes Bild, erkannter Text, Vorschaubild
struct ScannedPage: Identifiable {
    let id = UUID()
    let JpegData: Data
    let PixelSize: CGSize
    let Lines: [RecognizedLine]
    let Thumbnail: UIImage

    var HasText: Bool { !Lines.isEmpty }
}

enum PageProcessor {
    /// Bild verkleinern, komprimieren und Text erkennen
    static func Process(_ Image: UIImage, Quality: ImageQuality, RecognizeText: Bool) -> ScannedPage? {
        let Scaled = Downscale(Image, MaxPixel: Quality.MaxPixel)
        guard let Jpeg = Scaled.jpegData(compressionQuality: Quality.JpegQuality) else { return nil }
        let Lines = RecognizeText ? Recognize(Scaled) : []
        let Thumbnail = Downscale(Scaled, MaxPixel: 360)
        return ScannedPage(JpegData: Jpeg, PixelSize: Scaled.size, Lines: Lines, Thumbnail: Thumbnail)
    }

    /// Zeichnet das Bild neu (richtige Ausrichtung) und verkleinert es bei Bedarf
    static func Downscale(_ Image: UIImage, MaxPixel: CGFloat) -> UIImage {
        let Width = Image.size.width * Image.scale
        let Height = Image.size.height * Image.scale
        guard Width > 0, Height > 0 else { return Image }
        let Factor = min(1, MaxPixel / max(Width, Height))
        let Target = CGSize(width: (Width * Factor).rounded(), height: (Height * Factor).rounded())
        let Format = UIGraphicsImageRendererFormat()
        Format.scale = 1
        Format.opaque = true
        return UIGraphicsImageRenderer(size: Target, format: Format).image { _ in
            Image.draw(in: CGRect(origin: .zero, size: Target))
        }
    }

    /// Texterkennung mit Apple Vision (auf dem Gerät)
    static func Recognize(_ Image: UIImage) -> [RecognizedLine] {
        guard let Cg = Image.cgImage else { return [] }
        let Request = VNRecognizeTextRequest()
        Request.recognitionLevel = .accurate
        Request.usesLanguageCorrection = true
        Request.recognitionLanguages = ["de-DE", "en-US"]
        let Handler = VNImageRequestHandler(cgImage: Cg, orientation: .up, options: [:])
        do {
            try Handler.perform([Request])
        } catch {
            return []
        }
        let Observations = Request.results ?? []
        return Observations.compactMap { Observation in
            guard let Candidate = Observation.topCandidates(1).first else { return nil }
            let Text = Candidate.string.trimmingCharacters(in: .whitespaces)
            guard !Text.isEmpty else { return nil }
            let B = Observation.boundingBox
            return RecognizedLine(Text: Text, Box: CGRect(x: B.minX, y: 1 - B.maxY, width: B.width, height: B.height))
        }
    }
}

enum PdfBuilder {
    /// Erzeugt ein PDF: je Seite das Bild und darüber unsichtbarer, durchsuchbarer Text
    static func Build(Pages: [ScannedPage], Title: String) -> Data {
        let Format = UIGraphicsPDFRendererFormat()
        Format.documentInfo = [
            kCGPDFContextTitle as String: Title,
            kCGPDFContextCreator as String: "ScanToFolder",
        ]
        let Renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595.2, height: 841.8), format: Format)
        return Renderer.pdfData { Context in
            for Page in Pages {
                let Bounds = PageBounds(for: Page.PixelSize)
                Context.beginPage(withBounds: Bounds, pageInfo: [:])
                if let Image = UIImage(data: Page.JpegData) {
                    Image.draw(in: Bounds)
                }
                DrawInvisibleText(Page.Lines, In: Bounds, Context: Context.cgContext)
            }
        }
    }

    /// Seitengröße: Hochformat 21 cm breit, Querformat 29,7 cm breit
    static func PageBounds(for Size: CGSize) -> CGRect {
        guard Size.width > 0, Size.height > 0 else { return CGRect(x: 0, y: 0, width: 595.2, height: 841.8) }
        let Width: CGFloat = Size.width > Size.height ? 841.8 : 595.2
        return CGRect(x: 0, y: 0, width: Width, height: (Width * Size.height / Size.width).rounded())
    }

    private static func DrawInvisibleText(_ Lines: [RecognizedLine], In Bounds: CGRect, Context: CGContext) {
        guard !Lines.isEmpty else { return }
        Context.saveGState()
        Context.setTextDrawingMode(.invisible)
        Context.textMatrix = .identity
        for Line in Lines {
            let Rect = CGRect(x: Bounds.minX + Line.Box.minX * Bounds.width,
                              y: Bounds.minY + Line.Box.minY * Bounds.height,
                              width: Line.Box.width * Bounds.width,
                              height: Line.Box.height * Bounds.height)
            guard Rect.width > 1, Rect.height > 1 else { continue }

            // Schriftgröße so wählen, dass die Zeilenhöhe zum erkannten Rechteck passt
            var Ascent: CGFloat = 0
            var Descent: CGFloat = 0
            var Leading: CGFloat = 0
            let Probe = MakeLine(Line.Text, Size: Rect.height)
            _ = CTLineGetTypographicBounds(Probe, &Ascent, &Descent, &Leading)
            let Total = Ascent + Descent
            let FontSize = Total > 0 ? Rect.height * Rect.height / Total : Rect.height
            let TextLine = MakeLine(Line.Text, Size: FontSize)
            let Width = CGFloat(CTLineGetTypographicBounds(TextLine, &Ascent, &Descent, &Leading))
            guard Width > 0 else { continue }

            Context.saveGState()
            Context.translateBy(x: Rect.minX, y: Rect.maxY)
            Context.scaleBy(x: Rect.width / Width, y: -1)
            Context.textPosition = CGPoint(x: 0, y: Descent)
            CTLineDraw(TextLine, Context)
            Context.restoreGState()
        }
        Context.restoreGState()
    }

    private static func MakeLine(_ Text: String, Size: CGFloat) -> CTLine {
        let Font = CTFontCreateWithName("Helvetica" as CFString, max(Size, 1), nil)
        let Attributed = NSAttributedString(string: Text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): Font])
        return CTLineCreateWithAttributedString(Attributed)
    }
}
