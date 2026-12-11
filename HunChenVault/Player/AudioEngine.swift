import Foundation
import AVFoundation
import Combine

@MainActor
final class AudioEngine: ObservableObject {
    @Published private(set) var current: VaultItem?
    @Published private(set) var playing = false
    @Published var progress: Double = 0
    @Published private(set) var duration: Double = 0

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func play(_ item: VaultItem) {
        if current?.id == item.id {
            toggle()
            return
        }
        teardown()
        let p = AVPlayer(url: item.fileURL)
        player = p
        current = item
        duration = item.duration ?? 0
        progress = 0
        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite { self.progress = sec }
            if let d = p.currentItem?.duration, d.isNumeric {
                let total = CMTimeGetSeconds(d)
                if total.isFinite, total > 0, abs(total - self.duration) > 0.5 { self.duration = total }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: p.currentItem,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.playing = false
            self.progress = 0
            p.seek(to: .zero)
        }
        p.play()
        playing = true
    }

    func toggle() {
        guard let player else { return }
        if playing {
            player.pause()
            playing = false
        } else {
            player.play()
            playing = true
        }
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        progress = seconds
    }

    func stop() {
        teardown()
        current = nil
        playing = false
        progress = 0
        duration = 0
    }

    private func teardown() {
        if let obs = timeObserver { player?.removeTimeObserver(obs) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.pause()
        player = nil
    }
}