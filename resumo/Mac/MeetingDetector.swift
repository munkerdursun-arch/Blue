import AppKit
import CoreAudio
import Foundation

/// Détecte le début d'une visio : le micro du Mac est utilisé par une autre appli
/// ET une appli de visio (ou un navigateur, pour Google Meet) est ouverte.
/// Résumo propose alors d'enregistrer, via une notification avec un bouton.
@MainActor
final class MeetingDetector {
    static let shared = MeetingDetector()

    private var timer: Timer?
    private var wasInMeeting = false

    /// Applis de visio connues (identifiant → nom affiché).
    private let meetingApps: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Teams",
        "com.microsoft.teams": "Teams",
        "com.apple.FaceTime": "FaceTime",
        "com.cisco.webexmeetingsapp": "Webex",
        "Cisco-Systems.Spark": "Webex",
        "com.tinyspeck.slackmacgap": "Slack",
        "net.whatsapp.WhatsApp": "WhatsApp",
        "com.hnc.Discord": "Discord",
        "ru.keepcoder.Telegram": "Telegram",
    ]
    private let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
    ]

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        guard AppSettings.meetingDetection else { return }
        // Pendant nos propres enregistrements, le micro est occupé par Résumo.
        if RecordingController.shared.isBusy || DictationController.shared.isRecording {
            wasInMeeting = true
            return
        }
        let micBusy = Self.isDefaultInputInUse()
        let app = micBusy ? detectMeetingApp() : nil
        let inMeeting = app != nil
        if inMeeting && !wasInMeeting, let app {
            let event = CalendarService.shared.currentEvent()
            let title = event?.title ?? "Réunion \(app)"
            NotificationService.shared.notify(
                title: "Visio détectée (\(app))",
                body: "Enregistrer « \(title) » avec Résumo ?",
                userInfo: [
                    "title": title,
                    "attendees": event.map(CalendarService.attendees(of:)) ?? "",
                    "eventID": event?.eventIdentifier ?? "",
                ],
                actionable: true
            )
        }
        wasInMeeting = inMeeting
    }

    private func detectMeetingApp() -> String? {
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        if let id = running.first(where: { meetingApps[$0] != nil }) { return meetingApps[id] }
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, browsers.contains(front) {
            return "dans le navigateur"
        }
        return nil
    }

    /// Le micro par défaut est-il utilisé par une appli (n'importe laquelle) ?
    static func isDefaultInputInUse() -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return false }

        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
}
