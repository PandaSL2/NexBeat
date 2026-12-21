import SwiftUI

struct FullPlayerView: View {
    @ObservedObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @State private var showLyrics = false
    @State private var showQueue = false

    private let waveWeights: [CGFloat] = [
        0.34, 0.58, 0.82, 0.44, 0.92, 0.62, 0.38, 0.86, 0.96, 0.52,
        0.68, 0.42, 0.88, 0.74, 0.48, 0.94, 0.64, 0.40, 0.80, 0.58,
        0.90, 0.70, 0.46, 0.84, 0.60, 0.36, 0.76, 0.94, 0.50, 0.66
    ]

    private var backgroundColors: [Color] {
        switch player.store.playerTheme {
        case .obsidianEmerald:
            return [Color(red: 0.05, green: 0.14, blue: 0.09), NexBeatColors.bg]
        case .pureBlack:
            return [Color.black, Color.black]
        case .midnightGlow:
            return [Color(red: 0.07, green: 0.04, blue: 0.16), Color(red: 0.03, green: 0.05, blue: 0.09)]
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: backgroundColors, startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                // Top Bar
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                    Spacer()
                    VStack(spacing: 2) {
                        Text("NOW PLAYING")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1.2)
                            .foregroundColor(NexBeatColors.accent)
                        Text(player.queueTitle)
                            .font(.caption)
                            .foregroundColor(NexBeatColors.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Menu {
                        if let t = player.currentTrack {
                            Button { player.startRadio(for: t) } label: {
                                Label("Start Radio", systemImage: "dot.radiowaves.left.and.right")
                            }
                            Button { player.download(t) } label: {
                                Label(player.isDownloaded(t) ? "Saved Offline" : "Download Offline", systemImage: "arrow.down.circle")
                            }
                            if !player.store.playlists.isEmpty {
                                Menu("Add to Playlist") {
                                    ForEach(player.store.playlists) { pl in
                                        Button(pl.name) { player.addTrack(t, toPlaylist: pl.id) }
                                    }
                                }
                            }
                            if t.source == "youtube", let shareURL = URL(string: "https://music.youtube.com/watch?v=\(t.id)") {
                                ShareLink(item: shareURL) {
                                    Label("Share Song", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                if showLyrics {
                    lyricsPanel
                } else {
                    artworkPanel
                }

                // Track Info + Like
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.currentTrack?.title ?? "Not Playing")
                            .font(.title3.bold())
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(player.currentTrack?.artist ?? "")
                            .font(.subheadline)
                            .foregroundColor(NexBeatColors.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { player.toggleLike(player.currentTrack) } label: {
                        Image(systemName: player.isLiked(player.currentTrack) ? "heart.fill" : "heart")
                            .font(.title2)
                            .foregroundColor(player.isLiked(player.currentTrack) ? NexBeatColors.rose : .white)
                    }
                }
                .padding(.horizontal, 24)

                // Interactive Waveform Seekbar
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        let progress = player.duration > 0 ? min(1, max(0, player.currentTime / player.duration)) : 0
                        let litCount = Int(progress * Double(waveWeights.count))
                        HStack(spacing: 3) {
                            ForEach(0..<waveWeights.count, id: \.self) { idx in
                                Capsule()
                                    .fill(idx < litCount ? NexBeatColors.accentBright : Color.white.opacity(0.2))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(8, waveWeights[idx] * 36))
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let ratio = min(1, max(0, value.location.x / max(1, geo.size.width)))
                                    player.seek(to: ratio * player.duration)
                                }
                        )
                    }
                    .frame(height: 40)

                    HStack {
                        Text(formatTime(player.currentTime))
                        Spacer()
                        Text(formatTime(player.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundColor(NexBeatColors.muted)
                }
                .padding(.horizontal, 24)

                // Transport Controls
                HStack(spacing: 24) {
                    Button { player.toggleShuffle() } label: {
                        Image(systemName: "shuffle")
                            .font(.title3)
                            .foregroundColor(player.store.shuffle ? NexBeatColors.accent : NexBeatColors.muted)
                    }
                    Button { player.playPrevious() } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.title2)
                            .foregroundColor(.white)
                    }
                    Button { player.togglePlayPause() } label: {
                        ZStack {
                            Circle()
                                .fill(NexBeatColors.accent)
                                .frame(width: 66, height: 66)
                            if player.isLoading {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title)
                                    .foregroundColor(.black)
                            }
                        }
                    }
                    Button { player.playNext() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.title2)
                            .foregroundColor(.white)
                    }
                    Button { player.cycleRepeat() } label: {
                        Image(systemName: player.store.repeatMode == .one ? "repeat.1" : "repeat")
                            .font(.title3)
                            .foregroundColor(player.store.repeatMode == .off ? NexBeatColors.muted : NexBeatColors.accent)
                    }
                }
                .padding(.vertical, 4)

                // Bottom Utility Row (Queue / Lyrics / Speed / Sleep)
                HStack(spacing: 10) {
                    Button { showQueue = true } label: {
                        Label("Queue", systemImage: "list.bullet")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.08))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showLyrics.toggle() }
                    } label: {
                        Label(showLyrics ? "Cover" : "Lyrics", systemImage: "quote.bubble")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(showLyrics ? NexBeatColors.accent : Color.white.opacity(0.08))
                            .foregroundColor(showLyrics ? .black : .white)
                            .clipShape(Capsule())
                    }

                    Button {
                        let speeds: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
                        let idx = speeds.firstIndex(of: player.store.playbackRate) ?? 1
                        player.setPlaybackRate(speeds[(idx + 1) % speeds.count])
                    } label: {
                        Text(String(format: "%.2gx", player.store.playbackRate))
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.08))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }

                    Menu {
                        Button("Off") { player.setSleepTimer(minutes: 0) }
                        Button("15 min") { player.setSleepTimer(minutes: 15) }
                        Button("30 min") { player.setSleepTimer(minutes: 30) }
                        Button("45 min") { player.setSleepTimer(minutes: 45) }
                        Button("60 min") { player.setSleepTimer(minutes: 60) }
                    } label: {
                        Label(player.sleepMinutesRemaining > 0 ? "\(player.sleepMinutesRemaining)m" : "Sleep", systemImage: "moon.zzz")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(player.sleepMinutesRemaining > 0 ? NexBeatColors.accent.opacity(0.25) : Color.white.opacity(0.08))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $showQueue) {
            NavigationStack {
                List {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, item in
                        HStack(spacing: 12) {
                            AsyncImage(url: URL(string: item.thumbnailUrl)) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { NexBeatColors.card }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.bold())
                                    .foregroundColor(idx == player.currentIndex ? NexBeatColors.accentBright : .white)
                                    .lineLimit(1)
                                Text(item.artist)
                                    .font(.caption)
                                    .foregroundColor(NexBeatColors.muted)
                                    .lineLimit(1)
                            }
                        }
                        .listRowBackground(NexBeatColors.card.opacity(0.5))
                        .onTapGesture {
                            player.playTrack(at: idx)
                            showQueue = false
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(NexBeatColors.bg)
                .navigationTitle("Up Next (\(player.queue.count))")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { showQueue = false }
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var artworkPanel: some View {
        VStack(spacing: 12) {
            AsyncImage(url: URL(string: player.currentTrack?.thumbnailUrl ?? "")) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    NexBeatColors.card
                    Image(systemName: "music.note")
                        .font(.system(size: 56))
                        .foregroundColor(NexBeatColors.accent)
                }
            }
            .frame(width: 280, height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .shadow(color: NexBeatColors.accent.opacity(0.22), radius: 24, y: 10)

            if player.activeLyricIndex >= 0 && player.activeLyricIndex < player.lyrics.synced.count {
                Text(player.lyrics.synced[player.activeLyricIndex].text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.07))
                    .clipShape(Capsule())
                    .onTapGesture { showLyrics = true }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var lyricsPanel: some View {
        VStack(spacing: 8) {
            HStack {
                Text("SYNCED LYRICS")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.2)
                    .foregroundColor(NexBeatColors.accent)
                Spacer()
                Text(player.lyrics.source.isEmpty ? "LYRICS" : player.lyrics.source)
                    .font(.caption2)
                    .foregroundColor(NexBeatColors.muted)
            }
            .padding(.horizontal, 24)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if !player.lyrics.synced.isEmpty {
                            ForEach(Array(player.lyrics.synced.enumerated()), id: \.element.id) { idx, line in
                                Text(line.text)
                                    .font(.title3.bold())
                                    .foregroundColor(idx == player.activeLyricIndex ? .white : .white.opacity(0.35))
                                    .id(idx)
                                    .onTapGesture { player.seek(to: line.time) }
                            }
                        } else if !player.lyrics.plain.isEmpty {
                            Text(player.lyrics.plain)
                                .font(.body)
                                .foregroundColor(.white.opacity(0.85))
                        } else {
                            Text("No synced lyrics found for this track.")
                                .foregroundColor(NexBeatColors.muted)
                                .padding(.top, 40)
                        }
                    }
                    .padding(20)
                }
                .background(NexBeatColors.card.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 20)
                .onChange(of: player.activeLyricIndex) { newIdx in
                    if newIdx >= 0 {
                        withAnimation { proxy.scrollTo(newIdx, anchor: .center) }
                    }
                }
            }
        }
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
