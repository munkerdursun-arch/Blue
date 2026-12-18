import AVFoundation
import Foundation

/// Après l'enregistrement : la vidéo de l'écran contient le son du Mac (les autres
/// participants). On y ajoute ta voix, prise par le micro avec annulation d'écho,
/// pour obtenir une vidéo complète sans son en double.
enum ScreenVideoMixer {
    static func addMicrophone(to videoURL: URL, micURL: URL) async {
        let video = AVURLAsset(url: videoURL)
        let mic = AVURLAsset(url: micURL)
        guard let videoTrack = try? await video.loadTracks(withMediaType: .video).first,
              let duration = try? await video.load(.duration), duration.seconds > 0,
              let micTrack = try? await mic.loadTracks(withMediaType: .audio).first else { return }
        let systemTrack = try? await video.loadTracks(withMediaType: .audio).first
        let temp = FileManager.default.temporaryDirectory
        let mixedURL = temp.appendingPathComponent("resumo-mix-\(UUID().uuidString).m4a")
        let outputURL = videoURL.deletingLastPathComponent()
            .appendingPathComponent(".resumo-\(UUID().uuidString).mp4")
        defer {
            try? FileManager.default.removeItem(at: mixedURL)
            try? FileManager.default.removeItem(at: outputURL)
        }

        do {
            // 1. Son du Mac + micro mélangés en une seule piste audio.
            let audio = AVMutableComposition()
            var inputs: [AVMutableAudioMixInputParameters] = []
            for track in [systemTrack, micTrack].compactMap({ $0 }) {
                guard let target = audio.addMutableTrack(withMediaType: .audio,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                let length = (try? await track.load(.timeRange).duration) ?? duration
                try target.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(length, duration)),
                                           of: track, at: .zero)
                inputs.append(AVMutableAudioMixInputParameters(track: target))
            }
            let mix = AVMutableAudioMix()
            mix.inputParameters = inputs
            guard let audioExport = AVAssetExportSession(asset: audio, presetName: AVAssetExportPresetAppleM4A) else { return }
            audioExport.audioMix = mix
            try await audioExport.export(to: mixedURL, as: .m4a)

            // 2. Image d'origine (sans réencodage) + son mélangé.
            let mixed = AVURLAsset(url: mixedURL)
            guard let mixedTrack = try await mixed.loadTracks(withMediaType: .audio).first else { return }
            let mixedLength = try await mixed.load(.duration)
            let final = AVMutableComposition()
            guard let finalVideo = final.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let finalAudio = final.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { return }
            try finalVideo.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
            finalVideo.preferredTransform = try await videoTrack.load(.preferredTransform)
            try finalAudio.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(mixedLength, duration)),
                                           of: mixedTrack, at: .zero)
            guard let videoExport = AVAssetExportSession(asset: final, presetName: AVAssetExportPresetPassthrough) else { return }
            try await videoExport.export(to: outputURL, as: .mp4)

            _ = try FileManager.default.replaceItemAt(videoURL, withItemAt: outputURL)
        } catch {
            print("Résumo : ajout du micro à la vidéo impossible : \(error)")
        }
    }
}
