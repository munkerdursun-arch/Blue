import AVFoundation
import Foundation

/// Capture du micro avec AVAudioEngine : écrit un fichier AAC et émet des tampons mono.
final class MicSource: AudioSource {
    let speaker: String
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onLevel: ((Float) -> Void)?
    var isPaused = false

    private var engine = AVAudioEngine()
    private let converter = BufferConverter()
    private var writer: ResilientAudioWriter?
    private var interruptionObserver: NSObjectProtocol?

    /// Annulation d'écho (Mac) : retire du micro le son qui sort des haut-parleurs.
    private let echoCancellation: Bool

    init(speaker: String, echoCancellation: Bool = false) {
        self.speaker = speaker
        self.echoCancellation = echoCancellation
    }

    func start(fileURL: URL) async throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
        observeInterruptions()
        #endif

        do {
            try startEngine(fileURL: fileURL, echoCancellation: echoCancellation)
        } catch where echoCancellation {
            // L'annulation d'écho n'a pas pu démarrer : on repart sans elle plutôt
            // que d'abandonner l'enregistrement.
            print("Résumo : démarrage avec annulation d'écho impossible (\(error)), nouvel essai sans")
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine = AVAudioEngine()
            try startEngine(fileURL: fileURL, echoCancellation: false)
        }
    }

    private func startEngine(fileURL: URL, echoCancellation: Bool) throws {
        let input = engine.inputNode
        #if os(macOS)
        // Micro choisi dans « Nouvel enregistrement » (ex. l'iPhone posé sur la table, via Continuité).
        if let uid = MacAudioDevices.selectedUID, let deviceID = MacAudioDevices.deviceID(uid: uid), let unit = input.audioUnit {
            var id = deviceID
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                              &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr { print("Résumo : micro choisi indisponible (\(status)), micro par défaut utilisé") }
        }
        if echoCancellation {
            do {
                try input.setVoiceProcessingEnabled(true)
                // Ne pas baisser le volume des autres applis (la visio reste audible).
                input.voiceProcessingOtherAudioDuckingConfiguration =
                    AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
                _ = engine.mainMixerNode   // le traitement de la voix exige une sortie dans le graphe
            } catch {
                print("Résumo : annulation d'écho indisponible : \(error)")
            }
        }
        #endif
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw ResumoError.noMicrophone }
        guard let mono = AudioFiles.monoFormat(sampleRate: inputFormat.sampleRate) else { throw ResumoError.audioFormat }

        writer = try ResilientAudioWriter(url: fileURL, format: mono)

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            guard let self, let monoBuffer = try? self.converter.convert(Self.firstChannel(of: buffer, as: mono), to: mono) else { return }
            if self.isPaused {
                self.onLevel?(0)
                return
            }
            self.writer?.write(monoBuffer)
            self.onLevel?(AudioLevel.of(monoBuffer))
            self.onBuffer?(monoBuffer)
        }
        engine.prepare()
        try engine.start()
    }

    /// Avec l'annulation d'écho, macOS peut fournir plusieurs canaux (dont des canaux
    /// techniques) : on garde le premier, qui porte la voix traitée.
    private static func firstChannel(of buffer: AVAudioPCMBuffer, as mono: AVAudioFormat) -> AVAudioPCMBuffer {
        guard buffer.format.channelCount > 2, !buffer.format.isInterleaved,
              buffer.format.commonFormat == .pcmFormatFloat32,
              buffer.format.sampleRate == mono.sampleRate,
              let source = buffer.floatChannelData?[0],
              let out = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
              let target = out.floatChannelData?[0] else { return buffer }
        out.frameLength = buffer.frameLength
        target.update(from: source, count: Int(buffer.frameLength))
        return out
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        writer?.close()
        writer = nil
        #if os(iOS)
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    #if os(iOS)
    /// Après un appel téléphonique ou une alarme, l'enregistrement reprend tout seul.
    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            if !self.engine.isRunning { try? self.engine.start() }
        }
    }
    #endif
}

#if os(macOS)
import CoreAudio

/// Micros disponibles sur le Mac (micro intégré, casque, AirPods, iPhone via Continuité…).
enum MacAudioDevices {
    static let settingKey = "micDeviceUID"

    struct Device: Identifiable, Hashable {
        let id: String      // UID stable
        let name: String
    }

    /// UID du micro choisi, nil pour le micro par défaut du système.
    static var selectedUID: String? {
        let uid = UserDefaults.standard.string(forKey: settingKey) ?? ""
        return uid.isEmpty ? nil : uid
    }

    static func inputs() -> [Device] {
        allDeviceIDs().compactMap { id in
            guard hasInput(id), let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return Device(id: uid, name: name)
        }
    }

    static func deviceID(uid: String) -> AudioDeviceID? {
        allDeviceIDs().first { string($0, kAudioDevicePropertyDeviceUID) == uid }
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
#endif
