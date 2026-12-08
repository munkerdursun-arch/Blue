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

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var tempFiles: [URL] = []

    func load(_ meeting: Meeting) async {
        guard !isReady else { return }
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

        let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
        self.player = player
        duration = (try? await composition.load(.duration).seconds) ?? 0
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.currentTime = time.seconds
                if let self, self.duration > 0, time.seconds >= self.duration - 0.1 { self.isPlaying = false }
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
            player.play()
        }
        isPlaying.toggle()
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
