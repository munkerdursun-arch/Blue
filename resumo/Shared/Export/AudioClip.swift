import AVFoundation
import CoreText
import Foundation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Extrait à partager (#20) : un passage de 15 à 60 s, en vidéo carrée avec les sous-titres
/// (texte de la transcription) et le titre de la note. Lisible partout (Messages, WhatsApp, Mail).
enum AudioClip {
    struct Caption { let start: Double; let end: Double; let text: String; let speaker: String }

    enum ClipError: LocalizedError {
        case noAudio, failed(String)
        var errorDescription: String? {
            switch self {
            case .noAudio: return "Cette note n'a plus d'audio."
            case .failed(let why): return "Extrait impossible : \(why)"
            }
        }
    }

    @MainActor
    static func make(from meeting: Meeting, start: Double, length: Double) async throws -> URL {
        let datas = [meeting.micAudio, meeting.systemAudio].compactMap { $0 }
        guard !datas.isEmpty else { throw ClipError.noAudio }
        let end = min(start + length, max(meeting.duration, start + 1))
        let captions = meeting.segments
            .filter { $0.end > start && $0.start < end }
            .flatMap { split($0, from: start, to: end) }
        let title = meeting.title
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var audioURLs: [URL] = []
        for (i, data) in datas.enumerated() {
            let url = dir.appendingPathComponent("a\(i).m4a")
            try data.write(to: url)
            audioURLs.append(url)
        }
        return try await render(title: title, captions: captions, audio: audioURLs, start: start, end: end, dir: dir)
    }

    /// Découpe une longue phrase en sous-titres de ~8 mots, répartis sur sa durée.
    private static func split(_ s: TranscriptSegment, from: Double, to: Double) -> [Caption] {
        let words = s.text.split(separator: " ")
        let chunks = stride(from: 0, to: words.count, by: 8).map { words[$0..<min($0 + 8, words.count)].joined(separator: " ") }
        let span = max(s.end - s.start, 0.5) / Double(max(chunks.count, 1))
        return chunks.enumerated().compactMap { i, text in
            let a = s.start + Double(i) * span, b = a + span
            guard b > from, a < to else { return nil }
            return Caption(start: max(a, from) - from, end: min(b, to) - from, text: text, speaker: s.speaker)
        }
    }

    private static func render(title: String, captions: [Caption], audio: [URL], start: Double, end: Double, dir: URL) async throws -> URL {
        let duration = end - start
        let size = CGSize(width: 1080, height: 1080)
        let silentVideo = dir.appendingPathComponent("v.mov")
        let writer = try AVAssetWriter(outputURL: silentVideo, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw ClipError.failed(writer.error?.localizedDescription ?? "écriture vidéo") }
        writer.startSession(atSourceTime: .zero)

        // Une image à chaque changement de sous-titre (cadence variable), puis la dernière à la fin.
        var times = Set<Double>([0, duration])
        for c in captions { times.insert(max(0, c.start)); times.insert(min(duration, c.end)) }
        for t in times.sorted() {
            let caption = captions.last { $0.start <= t + 0.01 && $0.end > t + 0.01 }
            guard let buffer = frame(size: size, title: title, caption: caption, pool: adaptor.pixelBufferPool) else { continue }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            adaptor.append(buffer, withPresentationTime: CMTime(seconds: t, preferredTimescale: 600))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw ClipError.failed(writer.error?.localizedDescription ?? "vidéo") }

        // Assemblage vidéo + audio du passage.
        let composition = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
        let videoAsset = AVURLAsset(url: silentVideo)
        if let track = try await videoAsset.loadTracks(withMediaType: .video).first,
           let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let available = try await videoAsset.load(.duration)
            try target.insertTimeRange(CMTimeRange(start: .zero, duration: min(available, range.duration)), of: track, at: .zero)
        }
        for url in audio {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .audio).first,
                  let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let available = try await asset.load(.duration)
            let from = CMTime(seconds: start, preferredTimescale: 600)
            let length = min(range.duration, available - from)
            if length > .zero { try target.insertTimeRange(CMTimeRange(start: from, duration: length), of: track, at: .zero) }
        }
        let output = dir.appendingPathComponent("\(Exporter.safeFileName(title)) – extrait.mp4")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ClipError.failed("export indisponible")
        }
        try await export.export(to: output, as: .mp4)
        return output
    }

    /// Image : fond dégradé indigo, titre en haut, sous-titre centré, nom de l'intervenant.
    private static func frame(size: CGSize, title: String, caption: Caption?, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        if buffer == nil {
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let colors = [CGColor(red: 0.27, green: 0.22, blue: 0.85, alpha: 1), CGColor(red: 0.12, green: 0.08, blue: 0.40, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        }
        draw(title, in: CGRect(x: 80, y: size.height - 220, width: size.width - 160, height: 140), size: 44, alpha: 0.75, ctx: ctx)
        if let caption {
            draw(caption.speaker, in: CGRect(x: 80, y: 640, width: size.width - 160, height: 60), size: 36, alpha: 0.7, ctx: ctx)
            draw(caption.text, in: CGRect(x: 80, y: 260, width: size.width - 160, height: 380), size: 64, alpha: 1, ctx: ctx, bold: true)
        }
        draw("Résumo", in: CGRect(x: 80, y: 60, width: size.width - 160, height: 60), size: 30, alpha: 0.5, ctx: ctx)
        return buffer
    }

    private static func draw(_ text: String, in rect: CGRect, size: CGFloat, alpha: CGFloat, ctx: CGContext, bold: Bool = false) {
        let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: alpha),
            .paragraphStyle: style,
        ])
        let setter = CTFramesetterCreateWithAttributedString(attributed)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: rect, transform: nil), nil)
        CTFrameDraw(frame, ctx)
    }
}
