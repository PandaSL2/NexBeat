import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI

@MainActor
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published var store = PersistedStore()
    @Published var queue: [Track] = []
    @Published var currentIndex: Int = -1
    @Published var currentTrack: Track?
    @Published var queueTitle: String = "NexBeat Mix"
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var lyrics = LyricsResult(synced: [], plain: "", source: "")
    @Published var activeLyricIndex: Int = -1
    @Published var toastMessage: String?
    @Published var sleepMinutesRemaining: Int = 0
    @Published var pendingUpdate: UpdateInfo?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var sleepTimer: Timer?
    private var toastTask: Task<Void, Never>?

    private init() {
        loadStore()
        configureAudioSession()
        configureRemoteCommands()
    }

    private func storeURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nexbeat-ios-store.json")
    }

    func loadStore() {
        if let data = try? Data(contentsOf: storeURL()),
           let decoded = try? JSONDecoder().decode(PersistedStore.self, from: data) {
            store = decoded
        }
    }

    func saveStore() {
        let snapshot = store
        let url = storeURL()
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func showToast(_ msg: String) {
        toastMessage = msg
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled { toastMessage = nil }
        }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("AudioSession error: \(error)")
        }
    }

    private func configureRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    func playQueue(_ tracks: [Track], startIndex: Int = 0, title: String = "NexBeat Mix") {
        guard !tracks.isEmpty else { return }
        queue = tracks
        queueTitle = title
        playTrack(at: max(0, min(startIndex, tracks.count - 1)))
    }

    func playTrack(at index: Int) {
        guard index >= 0 && index < queue.count else { return }
        currentIndex = index
        let track = queue[index]
        currentTrack = track
        isLoading = true
        currentTime = 0
        duration = track.durationSec
        lyrics = LyricsResult(synced: [], plain: "", source: "")
        activeLyricIndex = -1

        // Record history
        store.history = [track] + store.history.filter { $0.id != track.id }
        if store.history.count > 60 { store.history = Array(store.history.prefix(60)) }
        saveStore()

        // Fetch 3-provider lyrics in parallel
        Task {
            let res = await MusicEngine.shared.fetchLyrics(title: track.title, artist: track.artist, durationSec: track.durationSec, videoId: track.id)
            if self.currentTrack?.id == track.id {
                self.lyrics = res
            }
        }

        // ListenBrainz playing_now scrobble if enabled
        if store.listenBrainzEnabled && !store.listenBrainzToken.isEmpty {
            let token = store.listenBrainzToken
            Task.detached(priority: .utility) {
                await MusicEngine.shared.submitListenBrainz(track: track, token: token, listenType: "playing_now")
            }
        }

        // Resolve stream & play
        Task {
            do {
                let resolved = try await MusicEngine.shared.resolveStream(for: track)
                guard self.currentTrack?.id == track.id else { return }
                startAVPlayer(url: resolved.url, userAgent: resolved.userAgent, track: track)
            } catch {
                self.isLoading = false
                self.isPlaying = false
                self.showToast("Could not play \"\(track.title)\"")
            }
        }
    }

    private func startAVPlayer(url: URL, userAgent: String, track: Track) {
        cleanupPlayer()

        let headers = ["User-Agent": userAgent]
        let asset = url.isFileURL
            ? AVURLAsset(url: url)
            : AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        player = newPlayer

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext(auto: true) }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.syncLyrics(to: sec)
                }
                if let dur = self.player?.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                    self.duration = dur
                }
                self.updateNowPlayingInfo()
            }
        }

        if store.crossfade {
            newPlayer.volume = 0.08
            newPlayer.play()
            newPlayer.rate = store.playbackRate
            Task {
                for step in 1...10 {
                    try? await Task.sleep(nanoseconds: 65_000_000)
                    self.player?.volume = min(1.0, 0.08 + Float(step) * 0.092)
                }
            }
        } else {
            newPlayer.volume = 1.0
            newPlayer.play()
            newPlayer.rate = store.playbackRate
        }
        isPlaying = true
        isLoading = false
        updateNowPlayingInfo()
    }

    private func cleanupPlayer() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        if let end = endObserver {
            NotificationCenter.default.removeObserver(end)
        }
        endObserver = nil
        player?.pause()
        player = nil
    }

    func togglePlayPause() {
        guard player != nil else {
            if !queue.isEmpty { playTrack(at: max(0, currentIndex)) }
            return
        }
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    func resume() {
        player?.play()
        player?.rate = store.playbackRate
        isPlaying = true
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(duration, seconds))
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        currentTime = clamped
        syncLyrics(to: clamped)
        updateNowPlayingInfo()
    }

    func setPlaybackRate(_ rate: Float) {
        store.playbackRate = rate
        if isPlaying { player?.rate = rate }
        saveStore()
    }

    func playNext(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if auto && store.repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        if store.shuffle && queue.count > 1 {
            var next = currentIndex
            while next == currentIndex { next = Int.random(in: 0..<queue.count) }
            playTrack(at: next)
            return
        }
        let next = currentIndex + 1
        if next < queue.count {
            playTrack(at: next)
        } else if store.repeatMode == .all {
            playTrack(at: 0)
        } else {
            isPlaying = false
        }
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let prev = currentIndex - 1
        playTrack(at: prev >= 0 ? prev : queue.count - 1)
    }

    func isLiked(_ track: Track?) -> Bool {
        guard let t = track else { return false }
        return store.liked.contains(where: { $0.id == t.id })
    }

    func toggleLike(_ track: Track?) {
        guard let t = track else { return }
        if isLiked(t) {
            store.liked.removeAll { $0.id == t.id }
            showToast("Removed from Liked")
        } else {
            store.liked.insert(t, at: 0)
            showToast("Added to Liked")
        }
        saveStore()
    }

    func isDownloaded(_ track: Track?) -> Bool {
        guard let t = track else { return false }
        return store.downloads.contains(where: { $0.id == t.id })
    }

    func download(_ track: Track) {
        if isDownloaded(track) {
            showToast("Already saved offline")
            return
        }
        showToast("Downloading \"\(track.title)\"...")
        Task {
            do {
                let fileName = try await MusicEngine.shared.downloadTrack(track)
                var saved = track
                saved.localFileName = fileName
                self.store.downloads.removeAll { $0.id == track.id }
                self.store.downloads.insert(saved, at: 0)
                self.saveStore()
                self.showToast("Saved offline: \(track.title)")
            } catch {
                self.showToast("Download failed")
            }
        }
    }

    func playNextInQueue(_ track: Track) {
        let insertAt = min(queue.count, max(0, currentIndex + 1))
        queue.insert(track, at: insertAt)
        showToast("Playing \"\(track.title)\" next")
    }

    func addToQueue(_ track: Track) {
        queue.append(track)
        showToast("Added \"\(track.title)\" to queue")
    }

    func startRadio(for track: Track) {
        showToast("Starting radio for \"\(track.title)\"...")
        Task {
            let radio = await MusicEngine.shared.startRadio(for: track)
            if !radio.isEmpty {
                self.playQueue(radio, startIndex: 0, title: "\(track.title) Radio")
            }
        }
    }

    func createPlaylist(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        store.playlists.insert(UserPlaylist(id: UUID().uuidString, name: clean, tracks: []), at: 0)
        saveStore()
        showToast("Created playlist \"\(clean)\"")
    }

    func addTrack(_ track: Track, toPlaylist playlistId: String) {
        guard let idx = store.playlists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !store.playlists[idx].tracks.contains(where: { $0.id == track.id }) {
            store.playlists[idx].tracks.append(track)
            saveStore()
        }
        showToast("Added to \"\(store.playlists[idx].name)\"")
    }

    func deletePlaylist(id: String) {
        store.playlists.removeAll { $0.id == id }
        saveStore()
    }

    func applyEqPreset(_ name: String, bands: [Double]) {
        store.eqPreset = name
        store.eqBands = bands
        saveStore()
    }

    func toggleShuffle() {
        store.shuffle.toggle()
        saveStore()
    }

    func cycleRepeat() {
        switch store.repeatMode {
        case .off: store.repeatMode = .all
        case .all: store.repeatMode = .one
        case .one: store.repeatMode = .off
        }
        saveStore()
        showToast("Repeat: \(store.repeatMode.rawValue.uppercased())")
    }

    func setSleepTimer(minutes: Int) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepMinutesRemaining = minutes
        guard minutes > 0 else {
            showToast("Sleep timer off")
            return
        }
        showToast("Sleep timer set: \(minutes)m")
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self else { t.invalidate(); return }
                self.sleepMinutesRemaining -= 1
                if self.sleepMinutesRemaining <= 0 {
                    t.invalidate()
                    self.pause()
                    self.showToast("Sleep timer paused playback")
                }
            }
        }
    }

    private func syncLyrics(to sec: Double) {
        guard !lyrics.synced.isEmpty else { return }
        var idx = -1
        for (i, line) in lyrics.synced.enumerated() {
            if sec + 0.15 >= line.time { idx = i } else { break }
        }
        if idx != activeLyricIndex { activeLyricIndex = idx }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(store.playbackRate) : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
