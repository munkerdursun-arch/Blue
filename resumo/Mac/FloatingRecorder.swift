import AppKit
import SwiftUI

/// Petite fenêtre flottante (#25) pendant un enregistrement : reste au-dessus de Zoom, Teams ou Meet,
/// sur tous les bureaux. Durée, dernière phrase reconnue, Marquer, Note, Pause, Terminer.
@MainActor
final class FloatingRecorder {
    static let shared = FloatingRecorder()
    private var panel: NSPanel?

    func show() {
        guard panel == nil, AppSettings.floatingWindow else { return }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 150),
                            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = "Résumo"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: FloatingRecorderView())
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 360, y: frame.maxY - 170))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.close()
        panel = nil
    }
}

struct FloatingRecorderView: View {
    var recorder = RecordingController.shared
    @State private var writing = false
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(recorder.isPaused ? Color.orange : Color.red).frame(width: 9, height: 9)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(TimeFormat.clock(recorder.elapsed(at: context.date)))
                        .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                }
                Spacer()
                if !recorder.highlights.isEmpty {
                    Label("\(recorder.highlights.count)", systemImage: "flag.fill").font(.caption).foregroundStyle(.orange)
                }
            }
            if let point = recorder.agendaPointTitle {
                HStack(spacing: 6) {
                    Text(recorder.agendaPointLabel ?? "").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(point).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if recorder.agendaPointLabel != "✓" {
                        Button { recorder.nextAgendaItem() } label: { Label("Suivant", systemImage: "forward.end.fill") }
                            .controlSize(.small)
                            .help("Point suivant de l'ordre du jour (⌘→ dans la fenêtre d'enregistrement)")
                    }
                }
            }
            if let hint = LiveCopilot.shared.latest {
                VStack(alignment: .leading, spacing: 2) {
                    Label(hint.title, systemImage: hint.kind == .answer ? "lightbulb.fill" : "person.fill.questionmark")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    Text(hint.detail).font(.caption).lineLimit(3)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
            Text(lastLine)
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if writing {
                HStack {
                    TextField("Note…", text: $note).textFieldStyle(.roundedBorder).onSubmit(addNote)
                    Button("OK", action: addNote)
                }
            } else {
                HStack(spacing: 8) {
                    Button { recorder.addHighlight() } label: { Label("Marquer", systemImage: "flag") }
                    Button { writing = true } label: { Label("Note", systemImage: "square.and.pencil") }
                    Button { recorder.togglePause() } label: {
                        Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                    }
                    Spacer()
                    Button { Task { await recorder.stop() } } label: { Label("Terminer", systemImage: "stop.fill") }
                        .tint(.red)
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .padding(.top, 10)
        .frame(width: 340)
    }

    private var lastLine: String {
        if let volatile = recorder.volatileText.values.first(where: { !$0.isEmpty }) { return volatile }
        return recorder.liveSegments.last.map { "\($0.speaker) : \($0.text)" } ?? "À l'écoute…"
    }

    private func addNote() {
        recorder.addNote(note)
        note = ""
        writing = false
    }
}
