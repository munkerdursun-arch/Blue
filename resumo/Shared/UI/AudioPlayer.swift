import AVFoundation
import Foundation
import Observation

/// Lecture de l'audio d'une réunion (micro + son des visios mixés), avec saut à un passage.
@MainActor
@Observable
final class AudioPlayer {
    private(set) var isReady = false
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    /// Vitesse de lecture (0,75 à 2).
    var rate: Float = Float(UserDefaults.standard.double(forKey: "playbackRate").nonZero ?? 1) {
        didSet {
            UserDefaults.standard.set(Double(rate), forKey: "playbackRate")
            if isPlaying { player?.rate = rate }
        }
    }
    /// Sauter les silences (passages sans parole transcrite de plus de 1,5 s).
    var skipSilences = UserDefaults.standard.bool(forKey: "skipSilences") {
        didSet { UserDefaults.standard.set(skipSilences, forKey: "skipSilences") }
    }
    /// Passages où quelqu'un parle (début, fin), triés.
    var speechRanges: [(Double, Double)] = []

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var tempFiles: [URL] = []

    private var loadedID: UUID?

    func load(_ meeting: Meeting) async {
        // Autre note affichée dans la même vue : on repart de zéro.
        if loadedID != meeting.id { tearDown() }
        guard !isReady else { return }
        loadedID = meeting.id
        let datas = [meeting.micAudio, meeting.systemAudio].compactMap { $0 }
        guard !datas.isEmpty else { return }

        let composition = AVMutableComposition()
        for (index, data) in datas.enumerated() {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("play-\(meeting.id.uuidString)-\(index).m4a")
            guard (try? data.write(to: url, options: .atomic)) != nil else { continue }
            tempFiles.append(url)
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  let assetDuration = try? await asset.load(.duration),
                  let compositionTrack = composition.addMutableTrack(withMediaType: .audio,
                                                                     preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try? compositionTrack.insertTimeRange(CMTimeRange(start: .zero, duration: assetDuration), of: track, at: .zero)
        }

        // Aucun fichier lisible : on n'affiche pas un lecteur vide qui ne jouerait rien.
        guard !composition.tracks.isEmpty else {
            tempFiles.forEach { try? FileManager.default.removeItem(at: $0) }
            tempFiles = []
            return
        }
        let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
        self.player = player
        duration = (try? await composition.load(.duration).seconds) ?? 0
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.currentTime = time.seconds
                if let self, self.duration > 0, time.seconds >= self.duration - 0.1 { self.isPlaying = false }
                self?.jumpOverSilence(at: time.seconds)
            }
        }
        isReady = true
    }

    func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            #if os(iOS)
            if !RecordingController.shared.isBusy {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try? AVAudioSession.sharedInstance().setActive(true)
            }
            #endif
            if duration > 0, currentTime >= duration - 0.2 { seek(to: 0) }
            player.playImmediately(atRate: rate)
        }
        isPlaying.toggle()
    }

    /// En lecture, si l'on est dans un silence, saute au prochain passage parlé.
    private func jumpOverSilence(at t: Double) {
        guard skipSilences, isPlaying, !speechRanges.isEmpty else { return }
        if speechRanges.contains(where: { t >= $0.0 - 0.3 && t <= $0.1 + 0.5 }) { return }
        guard let next = speechRanges.first(where: { $0.0 > t }) else { return }
        if next.0 - t > 1.5 { seek(to: next.0 - 0.2) }
    }

    func seek(to seconds: Double, play: Bool = false) {
        player?.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = seconds
        if play, !isPlaying { togglePlay() }
    }

    func skip(_ delta: Double) { seek(to: min(max(0, currentTime + delta), duration)) }

    func tearDown() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player = nil
        isPlaying = false
        isReady = false
        tempFiles.forEach { try? FileManager.default.removeItem(at: $0) }
        tempFiles = []
    }
}

private extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}
