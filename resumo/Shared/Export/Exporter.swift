import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Export d'une réunion en texte, Markdown ou PDF.
enum ExportFormat: String, CaseIterable {
    case txt, markdown, pdf

    var fileExtension: String {
        switch self {
        case .txt: return "txt"
        case .markdown: return "md"
        case .pdf: return "pdf"
        }
    }

    var label: String {
        switch self {
        case .txt: return "Texte (.txt)"
        case .markdown: return "Markdown (.md)"
        case .pdf: return "PDF"
        }
    }
}

enum Exporter {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateStyle = .full
        f.timeStyle = .short
        return f
    }()

    static func markdown(_ m: MeetingSnapshot) -> String {
        var out = "# \(m.title)\n\n"
        out += "*\(dateFormatter.string(from: m.createdAt)) · \(TimeFormat.duration(m.duration)) · \(m.language.label)*\n\n"
        if !m.attendees.isEmpty { out += "**Participants :** \(m.attendees)\n\n" }
        if m.consentNoted { out += "*\(MeetingSnapshot.consentLine)*\n\n" }
        if !m.summary.isEmpty { out += "## Résumé\n\n\(m.summary)\n\n" }
        if !m.keyPoints.isEmpty {
            out += "## Points clés\n\n" + m.keyPoints.map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        }
        if !m.decisions.isEmpty {
            out += "## Décisions\n\n" + m.decisions.map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        }
        if !m.actionItems.isEmpty {
            out += "## Tâches\n\n"
            out += m.actionItems.map { item in
                var line = "- [\(item.done ? "x" : " ")] \(item.task)"
                if !item.owner.isEmpty { line += " — \(item.owner)" }
                if !item.due.isEmpty { line += " (échéance : \(item.due))" }
                return line
            }.joined(separator: "\n") + "\n\n"
        }
        if !m.segments.isEmpty {
            out += "## Transcription\n\n"
            out += m.segments.map { "**[\(TimeFormat.clock($0.start))] \($0.speaker) :** \($0.text)" }
                .joined(separator: "\n\n") + "\n"
        }
        if !m.translatedText.isEmpty { out += "\n## Traduction\n\n\(m.translatedText)\n" }
        return out
    }

    static func plainText(_ m: MeetingSnapshot) -> String {
        var out = "\(m.title)\n\(dateFormatter.string(from: m.createdAt)) — \(TimeFormat.duration(m.duration))\n"
        if !m.attendees.isEmpty { out += "Participants : \(m.attendees)\n" }
        if m.consentNoted { out += "\(MeetingSnapshot.consentLine)\n" }
        if !m.summary.isEmpty { out += "\nRÉSUMÉ\n\(m.summary)\n" }
        if !m.keyPoints.isEmpty { out += "\nPOINTS CLÉS\n" + m.keyPoints.map { "• \($0)" }.joined(separator: "\n") + "\n" }
        if !m.decisions.isEmpty { out += "\nDÉCISIONS\n" + m.decisions.map { "✓ \($0)" }.joined(separator: "\n") + "\n" }
        if !m.actionItems.isEmpty {
            out += "\nTÂCHES\n" + m.actionItems.map { "☐ \($0.task)\($0.owner.isEmpty ? "" : " — \($0.owner)")" }.joined(separator: "\n") + "\n"
        }
        if !m.segments.isEmpty {
            out += "\nTRANSCRIPTION\n" + m.segments.map { "[\(TimeFormat.clock($0.start))] \($0.speaker) : \($0.text)" }.joined(separator: "\n") + "\n"
        }
        if !m.translatedText.isEmpty { out += "\nTRADUCTION\n\(m.translatedText)\n" }
        return out
    }

    /// PDF A4 paginé, dessiné avec Core Text (identique sur iPhone et Mac).
    static func pdf(_ m: MeetingSnapshot) -> Data {
        let body = NSMutableAttributedString()
        func add(_ text: String, size: CGFloat, bold: Bool = false, spacingAfter: CGFloat = 6) {
            let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = spacingAfter
            body.append(NSAttributedString(string: text + "\n", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                .paragraphStyle: style,
            ]))
        }

        add(m.title, size: 20, bold: true, spacingAfter: 4)
        add("\(dateFormatter.string(from: m.createdAt)) — \(TimeFormat.duration(m.duration))", size: 10, spacingAfter: 4)
        if !m.attendees.isEmpty { add("Participants : \(m.attendees)", size: 10, spacingAfter: 12) }
        if m.consentNoted { add(MeetingSnapshot.consentLine, size: 9, spacingAfter: 12) }
        if !m.summary.isEmpty { add("Résumé", size: 14, bold: true); add(m.summary, size: 11, spacingAfter: 12) }
        if !m.keyPoints.isEmpty {
            add("Points clés", size: 14, bold: true)
            m.keyPoints.forEach { add("•  \($0)", size: 11, spacingAfter: 3) }
            add("", size: 6)
        }
        if !m.actionItems.isEmpty {
            add("Tâches", size: 14, bold: true)
            m.actionItems.forEach { add("☐  \($0.task)\($0.owner.isEmpty ? "" : " — \($0.owner)")", size: 11, spacingAfter: 3) }
            add("", size: 6)
        }
        if !m.segments.isEmpty {
            add("Transcription", size: 14, bold: true)
            m.segments.forEach { add("[\(TimeFormat.clock($0.start))] \($0.speaker) : \($0.text)", size: 10, spacingAfter: 4) }
        }
        if !m.translatedText.isEmpty { add("Traduction", size: 14, bold: true); add(m.translatedText, size: 10) }

        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)   // A4 en points
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return Data() }

        let framesetter = CTFramesetterCreateWithAttributedString(body as CFAttributedString)
        let textRect = mediaBox.insetBy(dx: 56, dy: 56)
        var location = 0
        repeat {
            context.beginPDFPage(nil)
            let path = CGPath(rect: textRect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: 0), path, nil)
            CTFrameDraw(frame, context)
            let visible = CTFrameGetVisibleStringRange(frame)
            context.endPDFPage()
            if visible.length == 0 { break }   // sécurité anti-boucle infinie
            location += visible.length
        } while location < body.length
        context.closePDF()
        return data as Data
    }

    /// Écrit le fichier dans un dossier temporaire et renvoie son URL.
    static func safeFileName(_ title: String) -> String {
        String(title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-").prefix(60))
    }

    static func write(_ m: MeetingSnapshot, as format: ExportFormat) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeFileName(m.title)).\(format.fileExtension)")
        let data: Data
        switch format {
        case .txt: data = Data(plainText(m).utf8)
        case .markdown: data = Data(markdown(m).utf8)
        case .pdf: data = pdf(m)
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Partage (ShareLink) : le fichier est créé seulement au moment du partage.

struct TextExport: Transferable {
    let snapshot: MeetingSnapshot
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { item in
            SentTransferredFile(try Exporter.write(item.snapshot, as: .txt))
        }
    }
}

struct MarkdownExport: Transferable {
    let snapshot: MeetingSnapshot
    static let markdownType = UTType("net.daringfireball.markdown") ?? .plainText
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: markdownType) { item in
            SentTransferredFile(try Exporter.write(item.snapshot, as: .markdown))
        }
    }
}

struct PDFExport: Transferable {
    let snapshot: MeetingSnapshot
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            SentTransferredFile(try Exporter.write(item.snapshot, as: .pdf))
        }
    }
}
