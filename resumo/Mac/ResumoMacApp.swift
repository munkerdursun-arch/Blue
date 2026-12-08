import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@main
struct ResumoMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Résumo", id: "main") {
            MacRootView()
        }
        .modelContainer(ModelStore.shared)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Enregistrer une réunion") { Task { await RecordingController.shared.start() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Arrêter l'enregistrement") { Task { await RecordingController.shared.stop() } }
                    .keyboardShortcut(".", modifiers: [.command])
            }
        }

        MenuBarExtra {
            MenuBarContent()
                .modelContainer(ModelStore.shared)
        } label: {
            MenuBarIcon()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private var dictationHotkey: GlobalHotkey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.registerDefaults()
        NotificationService.shared.setUp()
        NSApp.registerForRemoteNotifications()   // synchro CloudKit rapide

        DictationController.shared.onResult = { text in
            if !Paster.paste(text) {
                NotificationService.shared.notify(title: "Dictée copiée",
                                                  body: "Colle avec ⌘V. Pour un collage automatique, autorise Résumo dans Réglages Système › Accessibilité.")
            }
        }
        dictationHotkey = GlobalHotkey {
            Task { @MainActor in
                NSSound(named: DictationController.shared.isRecording ? "Pop" : "Tink")?.play()
                await DictationController.shared.toggle()
            }
        }

        Task { @MainActor in
            MeetingDetector.shared.start()
            await NotificationService.shared.requestAuthorization()
            if AppSettings.calendarReminders { _ = await CalendarService.shared.requestAccess() }
            await CalendarService.shared.scheduleReminders()
        }

        NotificationCenter.default.addObserver(forName: .resumoPendingAction, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MacAppDelegate.handlePendingAction() }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MacAppDelegate.handlePendingAction()
        Task { @MainActor in await CalendarService.shared.scheduleReminders() }
    }

    @MainActor static func handlePendingAction() {
        switch PendingAction.consume() {
        case .recordMeeting: Task { await RecordingController.shared.start() }
        case .stopMeeting: Task { await RecordingController.shared.stop() }
        case .dictate: Task { await DictationController.shared.start() }
        case nil: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// MARK: - Fenêtre principale

struct MacRootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    @State private var recorder = RecordingController.shared
    @State private var selection: Meeting?
    @State private var search = ""
    @State private var showImporter = false
    @State private var importing = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if importing { HStack { ProgressView().controlSize(.small); Text("Import…") } }
                ForEach(MeetingSearch.filter(meetings, query: search)) { meeting in
                    MeetingRow(meeting: meeting).tag(meeting)
                        .contextMenu {
                            Button("Supprimer", role: .destructive) {
                                if selection == meeting { selection = nil }
                                context.delete(meeting)
                                try? context.save()
                            }
                        }
                }
            }
            .searchable(text: $search, prompt: "Rechercher")
            .navigationSplitViewColumnWidth(min: 260, ideal: 300)
            .overlay {
                if meetings.isEmpty {
                    ContentUnavailableView("Aucune réunion", systemImage: "waveform",
                                           description: Text("⇧⌘R pour enregistrer, ⌃⌥D pour dicter n'importe où."))
                }
            }
            .toolbar {
                ToolbarItem {
                    Button { showImporter = true } label: { Label("Importer", systemImage: "square.and.arrow.down") }
                }
            }
        } detail: {
            if recorder.isBusy {
                RecordingView()
            } else if let selection {
                MeetingDetailView(meeting: selection)
                    .id(selection.id)
            } else {
                ContentUnavailableView("Choisis une réunion", systemImage: "text.bubble")
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if recorder.isRecording {
                    Button { Task { await recorder.stop() } } label: { Label("Arrêter", systemImage: "stop.circle.fill") }
                        .tint(.red)
                } else {
                    Button { Task { await recorder.start() } } label: { Label("Enregistrer", systemImage: "record.circle") }
                        .disabled(recorder.isBusy)
                }
            }
        }
        .onChange(of: recorder.isBusy) { _, busy in
            if !busy, let id = recorder.lastMeetingID { selection = meetings.first { $0.id == id } }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio, .movie, .mpeg4Audio]) { result in
            guard case .success(let url) = result else { return }
            importing = true
            Task {
                await MeetingProcessor.importFile(url, language: AppSettings.meetingLanguage, context: context)
                importing = false
            }
        }
        .frame(minWidth: 820, minHeight: 520)
    }
}

// MARK: - Barre des menus

struct MenuBarIcon: View {
    var recorder = RecordingController.shared
    var dictation = DictationController.shared

    var body: some View {
        if recorder.isRecording || dictation.isRecording {
            Image(systemName: "record.circle.fill")
        } else if recorder.isBusy || dictation.isProcessing {
            Image(systemName: "sparkles")
        } else {
            Image(systemName: "waveform")
        }
    }
}

struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Query(sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]
    var recorder = RecordingController.shared
    var dictation = DictationController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Résumo").font(.headline)
                Spacer()
                if let start = recorder.startDate, recorder.isRecording {
                    Text(start, style: .timer).monospacedDigit().foregroundStyle(.red)
                }
            }

            switch recorder.phase {
            case .recording:
                Button { Task { await recorder.stop() } } label: {
                    Label("Arrêter l'enregistrement", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                if let last = recorder.liveSegments.last {
                    Text("\(last.speaker) : \(last.text)").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            case .processing, .starting:
                HStack { ProgressView().controlSize(.small); Text(stepText(step: recorder.phase)) }
            case .idle:
                Button { Task { await recorder.start() } } label: {
                    Label("Enregistrer une réunion", systemImage: "record.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }

            Button { Task { await dictation.toggle() } } label: {
                Label(dictation.isRecording ? "Terminer la dictée" : "Dicter (⌃⌥D)", systemImage: "mic")
                    .frame(maxWidth: .infinity)
            }
            .disabled(recorder.isBusy || dictation.isProcessing)
            if dictation.isRecording || dictation.isProcessing {
                Text(dictation.liveText.isEmpty ? "…" : dictation.liveText).font(.caption).lineLimit(4)
            }
            if let error = recorder.lastError ?? dictation.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }

            if !Paster.isTrusted {
                Button("Autoriser le collage automatique…") { Paster.requestAccess() }.font(.caption)
            }

            Divider()
            if !meetings.isEmpty {
                Text("Récentes").font(.caption).foregroundStyle(.secondary)
                ForEach(meetings.prefix(4)) { meeting in
                    Text(meeting.title).lineLimit(1).font(.callout)
                }
            }
            Divider()
            HStack {
                Button("Ouvrir Résumo") { openWindow(id: "main"); NSApp.activate() }
                Spacer()
                Button { openSettings() } label: { Image(systemName: "gearshape") }
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
            }
            .buttonStyle(.borderless)
        }
        .padding()
        .frame(width: 300)
    }

    private func stepText(step: RecordingController.Phase) -> String {
        if case .processing(let text) = step { return text }
        return "Démarrage…"
    }
}
