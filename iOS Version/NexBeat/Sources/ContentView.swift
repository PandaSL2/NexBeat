import SwiftUI

struct ContentView: View {
    @StateObject private var player = PlayerManager.shared
    @State private var selectedTab = 0
    @State private var showFullPlayer = false

    // Home state
    @State private var speedDial: [Track] = []
    @State private var trending: [Track] = []
    @State private var chill: [Track] = []
    @State private var activeMood: String?
    @State private var moodTracks: [Track] = []
    @State private var isLoadingHome = false

    // Search state
    @State private var searchQuery = ""
    @State private var searchSuggestions: [String] = []
    @State private var searchResults: [Track] = []
    @State private var isSearching = false

    // Library state
    @State private var librarySegment = 0
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var openedPlaylistId: String?

    // Settings state
    @State private var updateStatus = "Check GitHub Releases for new iOS (.ipa) updates."
    @State private var showChangelog = false

    private let moods = ["Relax", "Energize", "Feel good", "Sleep", "Sad", "Romance", "Workout"]
    private let eqPresets: [(String, [Double])] = [
        ("Flat", [0, 0, 0, 0, 0]),
        ("Bass Boost", [7, 4, 0, 1, 2]),
        ("Vocal", [-2, 1, 5, 4, 1]),
        ("Electronic", [5, 2, -1, 3, 5]),
        ("Chill", [3, 1, 0, -2, -1])
    ]
    private let eqLabels = ["60Hz", "230Hz", "910Hz", "3.6kHz", "14kHz"]

    var body: some View {
        ZStack(alignment: .bottom) {
            NexBeatColors.bg.ignoresSafeArea()

            TabView(selection: $selectedTab) {
                homeView
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(0)

                searchView
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(1)

                libraryView
                    .tabItem { Label("Library", systemImage: "music.note.list") }
                    .tag(2)

                settingsView
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .tint(NexBeatColors.accent)

            if let track = player.currentTrack {
                miniPlayerBar(track: track)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 58)
            }

            if player.store.christmasMode {
                ChristmasSnowView()
            }

            if let toast = player.toastMessage {
                Text(toast)
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(NexBeatColors.card.opacity(0.95))
                    .overlay(Capsule().stroke(NexBeatColors.accent.opacity(0.5), lineWidth: 1))
                    .clipShape(Capsule())
                    .padding(.bottom, 130)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showFullPlayer) {
            FullPlayerView(player: player)
        }
        .sheet(isPresented: $showChangelog) {
            NavigationStack {
                List {
                    Section("v4.8.0 — Christmas Edition (170)") {
                        Text("🎄 Lightweight Christmas snowfall & gliding Santa sleigh across iOS, Android, Windows & macOS")
                        Text("🎵 Full native SwiftUI experience: Custom Playlists, 3-Provider Synced Lyrics, Start Radio, 5-Band EQ, Smooth Crossfade, ListenBrainz Scrobbling & Queue Sheet")
                        Text("⬆️ OS-specific GitHub Releases updater (.ipa only for iOS)")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(NexBeatColors.bg)
                .navigationTitle("Changelog")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { showChangelog = false } }
                }
            }
            .preferredColorScheme(.dark)
        }
        .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Cancel", role: .cancel) { newPlaylistName = "" }
            Button("Create") {
                player.createPlaylist(name: newPlaylistName)
                newPlaylistName = ""
            }
        }
        .alert(item: $player.pendingUpdate) { upd in
            Alert(
                title: Text("NexBeat v\(upd.latestVersion) Available"),
                message: Text("A new iOS installer (\(upd.assetName ?? "NexBeat.ipa")) is available on GitHub Releases."),
                primaryButton: .default(Text("Download IPA")) {
                    if let str = upd.downloadUrl ?? Optional(upd.releaseUrl), let url = URL(string: str) {
                        UIApplication.shared.open(url)
                    }
                },
                secondaryButton: .cancel(Text("Later"))
            )
        }
        .task {
            await loadHome(forceFresh: false)
            let upd = await MusicEngine.shared.checkForUpdate(currentVersion: "4.8.0")
            if upd.hasUpdate { player.pendingUpdate = upd }
        }
    }

    // MARK: - Home Tab
    private var homeView: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("NEXBEAT")
                                .font(.caption2.weight(.heavy))
                                .tracking(1.4)
                                .foregroundColor(NexBeatColors.accent)
                            Text(greetingText())
                                .font(.title.bold())
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Button {
                            Task { await loadHome(forceFresh: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.bold())
                                .foregroundColor(.white)
                                .padding(10)
                                .background(NexBeatColors.card)
                                .clipShape(Circle())
                        }
                    }

                    // Instant Mix Hero Card
                    Button {
                        player.showToast("Building 20+ song Instant Mix...")
                        Task {
                            let mix = await MusicEngine.shared.buildInstantMix(history: player.store.history, liked: player.store.liked)
                            if !mix.isEmpty {
                                player.playQueue(mix, startIndex: 0, title: "Instant Mix · For You")
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.title2)
                                .foregroundColor(NexBeatColors.accentBright)
                                .frame(width: 44, height: 44)
                                .background(NexBeatColors.accent.opacity(0.18))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Start an instant mix")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                Text("20+ songs blended from your taste & fresh picks")
                                    .font(.caption)
                                    .foregroundColor(NexBeatColors.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(NexBeatColors.muted)
                        }
                        .padding(14)
                        .background(NexBeatColors.card)
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(NexBeatColors.accent.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    }

                    // Mood Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(moods, id: \.self) { mood in
                                Button {
                                    Task { await toggleMood(mood) }
                                } label: {
                                    Text(mood)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(activeMood == mood ? NexBeatColors.accent : NexBeatColors.card)
                                        .foregroundColor(activeMood == mood ? .black : .white)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    if let mood = activeMood {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("\(mood) · Top Tracks")
                                    .font(.title3.bold())
                                    .foregroundColor(.white)
                                Spacer()
                                Button("Back") { activeMood = nil }
                                    .font(.caption.bold())
                                    .foregroundColor(NexBeatColors.accent)
                            }
                            ForEach(Array(moodTracks.enumerated()), id: \.element.id) { idx, t in
                                trackRow(t, in: moodTracks, index: idx, label: "\(mood) Mix")
                            }
                        }
                    } else {
                        // 4 Quick Access Cards (2x2 matching Android!)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            quickCard(title: "Liked", subtitle: "\(player.store.liked.count) songs", icon: "heart.fill", color: NexBeatColors.rose) {
                                librarySegment = 0; selectedTab = 2
                            }
                            quickCard(title: "Offline", subtitle: "\(player.store.downloads.count) saved", icon: "arrow.down.circle.fill", color: NexBeatColors.accent) {
                                librarySegment = 2; selectedTab = 2
                            }
                            quickCard(title: "Playlists", subtitle: "\(player.store.playlists.count) lists", icon: "music.note.list", color: .orange) {
                                librarySegment = 1; selectedTab = 2
                            }
                            quickCard(title: "History", subtitle: "\(player.store.history.count) recent", icon: "clock.fill", color: .indigo) {
                                librarySegment = 3; selectedTab = 2
                            }
                        }

                        Text("Speed dial")
                            .font(.title3.bold())
                            .foregroundColor(.white)

                        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(Array(speedDial.prefix(8).enumerated()), id: \.element.id) { idx, track in
                                Button {
                                    player.playQueue(speedDial, startIndex: idx, title: "Speed Dial")
                                } label: {
                                    ZStack(alignment: .bottomLeading) {
                                        AsyncImage(url: URL(string: track.thumbnailUrl)) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: { NexBeatColors.card }
                                        .frame(height: 112)
                                        .clipped()
                                        LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(track.title).font(.caption.bold()).foregroundColor(.white).lineLimit(1)
                                            Text(track.artist).font(.caption2).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                                        }
                                        .padding(7)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                }
                            }
                            Button {
                                guard !speedDial.isEmpty else { return }
                                player.store.shuffle = true
                                player.playQueue(speedDial.shuffled(), startIndex: 0, title: "Speed Dial Shuffle")
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: "shuffle").font(.title2.bold())
                                    Text("SHUFFLE").font(.caption2.bold())
                                }
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity, minHeight: 112)
                                .background(NexBeatColors.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }

                        if !trending.isEmpty {
                            Text("Trending Now")
                                .font(.title3.bold())
                                .foregroundColor(.white)
                            ForEach(Array(trending.enumerated()), id: \.element.id) { idx, t in
                                trackRow(t, in: trending, index: idx, label: "Trending Now")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 130)
            }
            .background(NexBeatColors.bg)
        }
    }

    // MARK: - Search Tab (Live Suggestions + History)
    private var searchView: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(NexBeatColors.muted)
                    TextField("Search songs, artists, moods...", text: $searchQuery)
                        .foregroundColor(.white)
                        .submitLabel(.search)
                        .onChange(of: searchQuery) { newVal in
                            Task {
                                searchSuggestions = await MusicEngine.shared.fetchSearchSuggestions(query: newVal)
                            }
                        }
                        .onSubmit { Task { await runSearch(searchQuery) } }
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            searchSuggestions = []
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(NexBeatColors.muted)
                        }
                    }
                }
                .padding(12)
                .background(NexBeatColors.card)
                .clipShape(Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 10)

                if !searchSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(searchSuggestions, id: \.self) { sugg in
                                Button {
                                    searchQuery = sugg
                                    searchSuggestions = []
                                    Task { await runSearch(sugg) }
                                } label: {
                                    Text(sugg)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(NexBeatColors.card)
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                if !player.store.searchHistory.isEmpty && searchResults.isEmpty && !isSearching {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("RECENT SEARCHES")
                                .font(.caption2.weight(.heavy))
                                .foregroundColor(NexBeatColors.accent)
                            Spacer()
                            Button("Clear") {
                                player.store.searchHistory = []
                                player.saveStore()
                            }
                            .font(.caption.bold())
                            .foregroundColor(NexBeatColors.muted)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(player.store.searchHistory, id: \.self) { item in
                                    Button {
                                        searchQuery = item
                                        Task { await runSearch(item) }
                                    } label: {
                                        Text(item)
                                            .font(.caption)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(NexBeatColors.card)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if isSearching {
                    ProgressView("Searching...").tint(NexBeatColors.accent).padding(.top, 30)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(searchResults.enumerated()), id: \.element.id) { idx, t in
                                trackRow(t, in: searchResults, index: idx, label: "Search: \(searchQuery)")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 130)
                    }
                }
            }
            .background(NexBeatColors.bg)
            .navigationTitle("Search")
        }
    }

    // MARK: - Library Tab (Liked, Playlists, Offline, History)
    private var libraryView: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Library", selection: $librarySegment) {
                    Text("Liked").tag(0)
                    Text("Playlists").tag(1)
                    Text("Offline").tag(2)
                    Text("History").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if librarySegment == 1 {
                    playlistsContent
                } else {
                    let items: [Track] = librarySegment == 0 ? player.store.liked : (librarySegment == 2 ? player.store.downloads : player.store.history)
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            if items.isEmpty {
                                Text("No tracks here yet.")
                                    .foregroundColor(NexBeatColors.muted)
                                    .padding(.top, 40)
                            } else {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, t in
                                    trackRow(t, in: items, index: idx, label: "Library")
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 130)
                    }
                }
            }
            .background(NexBeatColors.bg)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNewPlaylistAlert = true } label: {
                        Image(systemName: "plus.circle.fill").foregroundColor(NexBeatColors.accent)
                    }
                }
            }
        }
    }

    private var playlistsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let pid = openedPlaylistId, let pl = player.store.playlists.first(where: { $0.id == pid }) {
                    HStack {
                        Button("← All Playlists") { openedPlaylistId = nil }
                            .font(.caption.bold()).foregroundColor(NexBeatColors.accent)
                        Spacer()
                        if !pl.tracks.isEmpty {
                            Button("Play All") { player.playQueue(pl.tracks, startIndex: 0, title: pl.name) }
                                .font(.caption.bold()).foregroundColor(NexBeatColors.accentBright)
                        }
                        Button("Delete", role: .destructive) {
                            player.deletePlaylist(id: pl.id)
                            openedPlaylistId = nil
                        }
                        .font(.caption)
                    }
                    Text("\(pl.name) (\(pl.tracks.count))").font(.title3.bold()).foregroundColor(.white)
                    if pl.tracks.isEmpty {
                        Text("Use the ⋮ menu on any song to add it to this playlist.")
                            .font(.caption).foregroundColor(NexBeatColors.muted)
                    } else {
                        ForEach(Array(pl.tracks.enumerated()), id: \.element.id) { idx, t in
                            trackRow(t, in: pl.tracks, index: idx, label: pl.name)
                        }
                    }
                } else {
                    if player.store.playlists.isEmpty {
                        Text("No playlists yet. Tap + in the top right to create one.")
                            .foregroundColor(NexBeatColors.muted)
                            .padding(.top, 30)
                    } else {
                        ForEach(player.store.playlists) { pl in
                            Button { openedPlaylistId = pl.id } label: {
                                HStack {
                                    Image(systemName: "music.note.list")
                                        .foregroundColor(NexBeatColors.accent)
                                        .frame(width: 44, height: 44)
                                        .background(NexBeatColors.accent.opacity(0.15))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pl.name).font(.headline).foregroundColor(.white)
                                        Text("\(pl.tracks.count) tracks").font(.caption).foregroundColor(NexBeatColors.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundColor(NexBeatColors.muted)
                                }
                                .padding(10)
                                .background(NexBeatColors.card)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 130)
        }
    }

    // MARK: - Settings Tab (EQ, Themes, Crossfade, ListenBrainz, Updates, Developer)
    private var settingsView: some View {
        NavigationStack {
            Form {
                Section("Appearance & Theme") {
                    Picker("Player Style", selection: Binding(
                        get: { player.store.playerTheme },
                        set: { player.store.playerTheme = $0; player.saveStore() }
                    )) {
                        ForEach(PlayerThemeStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    Toggle("Christmas Snow & Santa 🎄", isOn: Binding(
                        get: { player.store.christmasMode },
                        set: { player.store.christmasMode = $0; player.saveStore() }
                    ))
                }

                Section("Audio & 5-Band Equalizer") {
                    Toggle("Smooth Crossfade", isOn: Binding(
                        get: { player.store.crossfade },
                        set: { player.store.crossfade = $0; player.saveStore() }
                    ))
                    HStack {
                        Text("Speed (\(String(format: "%.2gx", player.store.playbackRate)))")
                        Slider(value: Binding(
                            get: { Double(player.store.playbackRate) },
                            set: { player.setPlaybackRate(Float($0)) }
                        ), in: 0.5...2.0, step: 0.05)
                        .tint(NexBeatColors.accent)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(eqPresets, id: \.0) { preset in
                                Button(preset.0) {
                                    player.applyEqPreset(preset.0, bands: preset.1)
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(player.store.eqPreset == preset.0 ? NexBeatColors.accent : NexBeatColors.card)
                                .foregroundColor(player.store.eqPreset == preset.0 ? .black : .white)
                                .clipShape(Capsule())
                            }
                        }
                    }
                    ForEach(0..<5, id: \.self) { idx in
                        HStack {
                            Text(eqLabels[idx]).font(.caption).frame(width: 48, alignment: .leading)
                            Slider(value: Binding(
                                get: { idx < player.store.eqBands.count ? player.store.eqBands[idx] : 0 },
                                set: { val in
                                    var bands = player.store.eqBands.count == 5 ? player.store.eqBands : [0, 0, 0, 0, 0]
                                    bands[idx] = val
                                    player.applyEqPreset("Custom", bands: bands)
                                }
                            ), in: -12...12, step: 1)
                            .tint(NexBeatColors.accent)
                            Text("\(Int(idx < player.store.eqBands.count ? player.store.eqBands[idx] : 0)) dB")
                                .font(.caption2.monospacedDigit())
                                .frame(width: 38, alignment: .trailing)
                        }
                    }
                }

                Section("Connections & Scrobbling") {
                    Toggle("ListenBrainz Scrobbling", isOn: Binding(
                        get: { player.store.listenBrainzEnabled },
                        set: { player.store.listenBrainzEnabled = $0; player.saveStore() }
                    ))
                    if player.store.listenBrainzEnabled {
                        SecureField("ListenBrainz User Token", text: Binding(
                            get: { player.store.listenBrainzToken },
                            set: { player.store.listenBrainzToken = $0; player.saveStore() }
                        ))
                    }
                }

                Section("Software Updates (iOS)") {
                    HStack {
                        Text("Current Version")
                        Spacer()
                        Text("v4.8.0 (170)").foregroundColor(NexBeatColors.accent)
                    }
                    Text(updateStatus).font(.caption).foregroundColor(NexBeatColors.muted)
                    Button("Check for iOS Updates") {
                        updateStatus = "Checking GitHub Releases..."
                        Task {
                            let res = await MusicEngine.shared.checkForUpdate(currentVersion: "4.8.0")
                            if res.hasUpdate {
                                updateStatus = "New iOS version v\(res.latestVersion) available!"
                                player.pendingUpdate = res
                            } else {
                                updateStatus = "You're up to date on NexBeat v4.8.0."
                            }
                        }
                    }
                    Button("View Changelog") { showChangelog = true }
                }

                Section("Developer") {
                    HStack(spacing: 12) {
                        Image("dev_avatar")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 50, height: 50)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(NexBeatColors.accent, lineWidth: 2))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Theekshana Dinujaya ⚡").font(.headline)
                            Text("Creator & Lead Architect · Sri Lanka")
                                .font(.caption)
                                .foregroundColor(NexBeatColors.accent)
                        }
                    }
                    Link("GitHub Profile (PandaSL2)", destination: URL(string: "https://github.com/PandaSL2")!)
                    Link("☕ Buy Me a Coffee (Ko-fi)", destination: URL(string: "https://ko-fi.com/theekshanadinujaya")!)
                }
            }
            .scrollContentBackground(.hidden)
            .background(NexBeatColors.bg)
            .navigationTitle("Settings")
        }
    }

    // MARK: - Shared Components
    private func miniPlayerBar(track: Track) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: player.duration > 0 ? min(1, player.currentTime / player.duration) : 0)
                    .stroke(NexBeatColors.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                AsyncImage(url: URL(string: track.thumbnailUrl)) { img in
                    img.resizable().scaledToFill()
                } placeholder: { NexBeatColors.card }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).font(.subheadline.bold()).foregroundColor(.white).lineLimit(1)
                Text(track.artist).font(.caption).foregroundColor(NexBeatColors.muted).lineLimit(1)
            }
            Spacer()

            Button { player.playPrevious() } label: {
                Image(systemName: "backward.end.fill").foregroundColor(.white).frame(width: 30, height: 30)
            }
            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(NexBeatColors.accent).frame(width: 38, height: 38)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.subheadline.bold())
                        .foregroundColor(.black)
                }
            }
            Button { player.playNext() } label: {
                Image(systemName: "forward.end.fill").foregroundColor(.white).frame(width: 30, height: 30)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(NexBeatColors.glass.opacity(0.95))
        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        .clipShape(Capsule())
        .onTapGesture { showFullPlayer = true }
    }

    private func quickCard(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .frame(width: 36, height: 36)
                    .background(color.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.bold()).foregroundColor(.white)
                    Text(subtitle).font(.caption2).foregroundColor(NexBeatColors.muted)
                }
                Spacer()
            }
            .padding(10)
            .background(NexBeatColors.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private func trackRow(_ track: Track, in list: [Track], index: Int, label: String) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: track.thumbnailUrl)) { img in
                img.resizable().scaledToFill()
            } placeholder: { NexBeatColors.card }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(player.currentTrack?.id == track.id ? NexBeatColors.accentBright : .white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundColor(NexBeatColors.muted)
                    .lineLimit(1)
            }
            Spacer()
            Button { player.toggleLike(track) } label: {
                Image(systemName: player.isLiked(track) ? "heart.fill" : "heart")
                    .foregroundColor(player.isLiked(track) ? NexBeatColors.rose : NexBeatColors.muted)
            }
            Menu {
                Button { player.playNextInQueue(track) } label: { Label("Play Next", systemImage: "text.insert") }
                Button { player.addToQueue(track) } label: { Label("Add to Queue", systemImage: "text.append") }
                Button { player.startRadio(for: track) } label: { Label("Start Radio", systemImage: "dot.radiowaves.left.and.right") }
                Button { player.download(track) } label: {
                    Label(player.isDownloaded(track) ? "Saved Offline" : "Download Offline", systemImage: "arrow.down.circle")
                }
                if !player.store.playlists.isEmpty {
                    Menu("Add to Playlist") {
                        ForEach(player.store.playlists) { pl in
                            Button(pl.name) { player.addTrack(track, toPlaylist: pl.id) }
                        }
                    }
                }
                if track.source == "youtube", let shareURL = URL(string: "https://music.youtube.com/watch?v=\(track.id)") {
                    ShareLink(item: shareURL) { Label("Share Song", systemImage: "square.and.arrow.up") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(NexBeatColors.muted)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(8)
        .background(NexBeatColors.card.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            player.playQueue(list, startIndex: index, title: label)
        }
    }

    private func loadHome(forceFresh: Bool) async {
        guard !isLoadingHome else { return }
        isLoadingHome = true
        let feed = await MusicEngine.shared.fetchHomeFeed(history: player.store.history, liked: player.store.liked, forceFresh: forceFresh)
        speedDial = feed.speedDial
        trending = feed.trending
        chill = feed.chill
        isLoadingHome = false
        if forceFresh { player.showToast("Refreshed with new tracks!") }
    }

    private func toggleMood(_ mood: String) async {
        if activeMood == mood { activeMood = nil; return }
        activeMood = mood
        moodTracks = await MusicEngine.shared.fetchMoodFeed(mood: mood)
    }

    private func runSearch(_ raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        searchSuggestions = []
        player.store.searchHistory = [q] + player.store.searchHistory.filter { $0.lowercased() != q.lowercased() }
        if player.store.searchHistory.count > 10 { player.store.searchHistory = Array(player.store.searchHistory.prefix(10)) }
        player.saveStore()
        searchResults = await MusicEngine.shared.searchSongs(query: q)
        isSearching = false
    }

    private func greetingText() -> String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 12 { return "Good morning" }
        if h < 18 { return "Good afternoon" }
        return "Good evening"
    }
}
