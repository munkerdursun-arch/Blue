import AVFoundation
import SwiftUI
import WatchConnectivity
import WatchKit

/// Résumo sur Apple Watch (#4).
/// - « Enregistrer » : la montre enregistre avec son propre micro, puis envoie l'audio à l'iPhone,
///   qui le transcrit et le résume (la montre ne fait aucun traitement).
/// - Si l'iPhone enregistre déjà une réunion : Marquer un moment ou Terminer depuis le poignet.
@main
struct ResumoWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchHome() }
    }
}

@MainActor
@Observable
final class WatchRecorder: NSObject, WCSessionDelegate, AVAudioRecorderDelegate {
    static let shared = WatchRecorder()

    private(set) var isRecording = false
    private(set) var startDate: Date?
    private(set) var highlights: [Double] = []
    private(set) var phoneIsRecording = false
    /// Point de l'ordre du jour en cours sur l'iPhone.
    private(set) var point: String?
    private(set) var pointLabel = ""
    /// Conseil du souffleur (vibration à chaque nouveau conseil).
    private(set) var hint: String?
    private var hintID = ""
    private(set) var status = ""
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func start() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("montre-\(Int(Date().timeIntervalSince1970)).m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ])
            recorder.delegate = self
            guard recorder.record() else { status = "Le micro n'a pas démarré."; return }
            self.recorder = recorder
            fileURL = url
            startDate = Date()
            highlights = []
            isRecording = true
            status = ""
        } catch {
            status = "Micro indisponible : \(error.localizedDescription)"
        }
    }

    func mark() {
        if isRecording, let startDate {
            highlights.append(Date().timeIntervalSince(startDate))
        } else if phoneIsRecording {
            send(["action": "mark"])
        }
    }

    func nextPoint() { send(["action": "next"]) }

    private func apply(_ context: [String: Any]) {
        phoneIsRecording = context["recording"] as? Bool ?? false
        point = context["point"] as? String
        pointLabel = context["pointLabel"] as? String ?? ""
        let newID = context["hintID"] as? String ?? ""
        hint = newID.isEmpty ? nil : context["hint"] as? String
        if !newID.isEmpty, newID != hintID { WKInterfaceDevice.current().play(.notification) }
        hintID = newID
    }

    func stop() {
        if phoneIsRecording && !isRecording { send(["action": "stop"]); return }
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false)
        guard let fileURL else { return }
        // Envoi en arrière-plan, même si l'iPhone est loin : livré dès qu'il est à portée.
        WCSession.default.transferFile(fileURL, metadata: [
            "highlights": highlights,
            "createdAt": (startDate ?? Date()).timeIntervalSince1970,
        ])
        status = "Envoyé à l'iPhone : la note apparaîtra dans Résumo."
        self.fileURL = nil
    }

    private func send(_ message: [String: Any]) {
        guard WCSession.default.isReachable else { status = "iPhone hors de portée."; return }
        WCSession.default.sendMessage(message, replyHandler: nil) { [weak self] error in
            Task { @MainActor in self?.status = "Échec : \(error.localizedDescription)" }
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext as [String: Any]
        let recording = context["recording"] as? Bool ?? false
        let point = context["point"] as? String
        let label = context["pointLabel"] as? String ?? ""
        let hint = context["hint"] as? String ?? "", hintID = context["hintID"] as? String ?? ""
        Task { @MainActor in self.apply(["recording": recording, "point": point as Any, "pointLabel": label, "hint": hint, "hintID": hintID]) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let recording = context["recording"] as? Bool ?? false
        let point = context["point"] as? String
        let label = context["pointLabel"] as? String ?? ""
        let hint = context["hint"] as? String ?? "", hintID = context["hintID"] as? String ?? ""
        Task { @MainActor in self.apply(["recording": recording, "point": point as Any, "pointLabel": label, "hint": hint, "hintID": hintID]) }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        if let error { Task { @MainActor in self.status = "Envoi en attente : \(error.localizedDescription)" } }
    }
}

struct WatchHome: View {
    var recorder = WatchRecorder.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if recorder.isRecording, let start = recorder.startDate {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(Self.clock(context.date.timeIntervalSince(start)))
                            .font(.system(.title, design: .rounded).monospacedDigit().weight(.semibold))
                    }
                    if !recorder.highlights.isEmpty {
                        Label("\(recorder.highlights.count) moment\(recorder.highlights.count > 1 ? "s" : "")", systemImage: "flag.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    HStack {
                        Button { recorder.mark() } label: { Image(systemName: "flag.fill") }.tint(.orange)
                        Button { recorder.stop() } label: { Image(systemName: "stop.fill") }.tint(.red)
                    }
                } else if recorder.phoneIsRecording {
                    Label("L'iPhone enregistre", systemImage: "iphone.radiowaves.left.and.right").font(.footnote)
                    if let hint = recorder.hint {
                        Text(hint).font(.footnote).padding(6)
                            .background(.yellow.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if let point = recorder.point {
                        VStack(spacing: 2) {
                            Text(recorder.pointLabel).font(.caption2).foregroundStyle(.secondary)
                            Text(point).font(.headline).multilineTextAlignment(.center).lineLimit(3)
                        }
                        if recorder.pointLabel != "✓" {
                            Button { recorder.nextPoint() } label: { Label("Point suivant", systemImage: "forward.end.fill") }
                                .tint(.blue)
                        }
                    }
                    HStack {
                        Button { recorder.mark() } label: { Label("Marquer", systemImage: "flag.fill") }.tint(.orange)
                        Button { recorder.stop() } label: { Label("Terminer", systemImage: "stop.fill") }.tint(.red)
                    }
                } else {
                    Button { recorder.start() } label: {
                        Label("Enregistrer", systemImage: "record.circle").font(.headline)
                    }
                    .tint(.red)
                    Text("La montre enregistre, l'iPhone transcrit et résume.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if !recorder.status.isEmpty {
                    Text(recorder.status).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Résumo")
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(max(0, t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
