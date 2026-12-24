import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Export Word (.docx) (#18) : document Office Open XML minimal, écrit sans bibliothèque externe.
/// S'ouvre dans Word, Pages et Google Docs (Fichier › Importer) ; Notion importe aussi les .docx.
struct WordExport: Transferable {
    let snapshot: MeetingSnapshot

    static var docx: UTType { UTType("org.openxmlformats.wordprocessingml.document") ?? .data }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: docx) { item in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(Exporter.safeFileName(item.snapshot.title) + ".docx")
            try WordDocument.data(for: item.snapshot).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

enum WordDocument {
    static func data(for m: MeetingSnapshot) -> Data {
        var body = ""
        func para(_ text: String, size: Int = 22, bold: Bool = false, color: String? = nil, spaceAfter: Int = 120) {
            var props = "<w:sz w:val=\"\(size)\"/>"
            if bold { props = "<w:b/>" + props }
            if let color { props += "<w:color w:val=\"\(color)\"/>" }
            body += "<w:p><w:pPr><w:spacing w:after=\"\(spaceAfter)\"/></w:pPr><w:r><w:rPr>\(props)</w:rPr><w:t xml:space=\"preserve\">\(xml(text))</w:t></w:r></w:p>"
        }
        let date = m.createdAt.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "fr_FR")))
        para(m.title, size: 40, bold: true, spaceAfter: 80)
        para("\(date) · \(TimeFormat.duration(m.duration))", size: 20, color: "666666", spaceAfter: 200)
        if !m.attendees.isEmpty { para("Participants : \(m.attendees)", size: 22, spaceAfter: 240) }
        if m.consentNoted { para(MeetingSnapshot.consentLine, size: 18, spaceAfter: 240) }
        if !m.summary.isEmpty {
            para("Résumé", size: 28, bold: true, color: "4F46E5")
            para(m.summary)
        }
        if !m.keyPoints.isEmpty {
            para("Points clés", size: 28, bold: true, color: "4F46E5")
            m.keyPoints.forEach { para("•  \($0)", spaceAfter: 60) }
        }
        if !m.actionItems.isEmpty {
            para("Tâches", size: 28, bold: true, color: "4F46E5")
            for item in m.actionItems {
                var line = "\(item.done ? "☑" : "☐")  \(item.task)"
                if !item.owner.isEmpty { line += " — \(item.owner)" }
                if !item.due.isEmpty { line += " (échéance : \(item.due))" }
                para(line, spaceAfter: 60)
            }
        }
        if !m.segments.isEmpty {
            para("Transcription", size: 28, bold: true, color: "4F46E5")
            m.segments.forEach { para("[\(TimeFormat.clock($0.start))] \($0.speaker) : \($0.text)", size: 20, spaceAfter: 80) }
        }
        let document = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>
            """
        let contentTypes = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
            """
        let rels = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
            """
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Data(contentTypes.utf8))
        zip.add("_rels/.rels", Data(rels.utf8))
        zip.add("word/document.xml", Data(document.utf8))
        return zip.finish()
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .filter { $0 == "\t" || $0 == "\n" || !($0.asciiValue.map { $0 < 32 } ?? false) }
    }
}

/// Archive ZIP « stockée » (sans compression) : suffisant pour un .docx.
struct ZipWriter {
    private var data = Data()
    private var central = Data()
    private var count: UInt16 = 0

    mutating func add(_ name: String, _ content: Data) {
        let nameData = Data(name.utf8)
        let crc = Self.crc32(content)
        let offset = UInt32(data.count)
        // En-tête local
        data.append(le32(0x04034b50)); data.append(le16(20)); data.append(le16(0x0800)); data.append(le16(0))
        data.append(le16(0)); data.append(le16(0x21))   // heure / date neutres (1980-01-01)
        data.append(le32(crc)); data.append(le32(UInt32(content.count))); data.append(le32(UInt32(content.count)))
        data.append(le16(UInt16(nameData.count))); data.append(le16(0))
        data.append(nameData); data.append(content)
        // Répertoire central
        central.append(le32(0x02014b50)); central.append(le16(20)); central.append(le16(20)); central.append(le16(0x0800))
        central.append(le16(0)); central.append(le16(0)); central.append(le16(0x21))
        central.append(le32(crc)); central.append(le32(UInt32(content.count))); central.append(le32(UInt32(content.count)))
        central.append(le16(UInt16(nameData.count))); central.append(le16(0)); central.append(le16(0))
        central.append(le16(0)); central.append(le16(0)); central.append(le32(0)); central.append(le32(offset))
        central.append(nameData)
        count += 1
    }

    mutating func finish() -> Data {
        let offset = UInt32(data.count)
        var out = data
        out.append(central)
        out.append(le32(0x06054b50)); out.append(le16(0)); out.append(le16(0))
        out.append(le16(count)); out.append(le16(count))
        out.append(le32(UInt32(central.count))); out.append(le32(offset)); out.append(le16(0))
        return out
    }

    private func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }
}
