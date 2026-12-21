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
    @State private var searchResults: [Track] = []
    @State private var isSearching = false

    // Library state
    @State private var librarySegment = 0

    // Settings update status
    @State private var updateStatus = "Check GitHub Releases for new iOS (.ipa) updates."

    private let moods = ["Relax", "Energize", "Feel good", "Sleep", "Sad", "Romance", "Workout"]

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

            // Floating Glass Mini-Player above Tab Bar
            if let track = player.currentTrack {
                miniPlayerBar(track: track)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 58)
            }

            // Lightweight Christmas Snowfall & Santa Sleigh Overlay
            if player.store.christmasMode {
                ChristmasSnowView()
            }

            // Toast Notification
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
                    // Header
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
                        // Quick Access Cards
                        HStack(spacing: 10) {
                            quickCard(title: "Liked", subtitle: "\(player.store.liked.count) songs", icon: "heart.fill", color: NexBeatColors.rose) {
                                librarySegment = 0; selectedTab = 2
                            }
                            quickCard(title: "Offline", subtitle: "\(player.store.downloads.count) saved", icon: "arrow.down.circle.fill", color: NexBeatColors.accent) {
                                librarySegment = 1; selectedTab = 2
                            }
                        }

                        // Speed Dial 3x3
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
                            // Shuffle Tile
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

                        // Trending Now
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

    // MARK: - Search Tab
    private var searchView: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(NexBeatColors.muted)
                    TextField("Search songs, artists, moods...", text: $searchQuery)
                        .foregroundColor(.white)
                        .submitLabel(.search)
                        .onSubmit { Task { await runSearch() } }
                    if !searchQuery.isEmpty {
                        Button { searchQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(NexBeatColors.muted)
                        }
                    }
                }
                .padding(12)
                .background(NexBeatColors.card)
                .clipShape(Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 10)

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

    // MARK: - Library Tab
    private var libraryView: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Library", selection: $librarySegment) {
                    Text("Liked").tag(0)
                    Text("Offline").tag(1)
                    Text("History").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                let items: [Track] = librarySegment == 0 ? player.store.liked : (librarySegment == 1 ? player.store.downloads : player.store.history)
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
            .background(NexBeatColors.bg)
            .navigationTitle("Library")
        }
    }

    // MARK: - Settings Tab
    private var settingsView: some View {
        NavigationStack {
            Form {
                Section("Theme & Playback") {
                    Toggle("Christmas Snow & Santa 🎄", isOn: Binding(
                        get: { player.store.christmasMode },
                        set: { player.store.christmasMode = $0; player.saveStore() }
                    ))
                    HStack {
                        Text("Playback Speed")
                        Spacer()
                        Text(String(format: "%.2gx", player.store.playbackRate))
                            .foregroundColor(NexBeatColors.accent)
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
                }

                Section("Developer") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Theekshana Dinujaya ⚡").font(.headline)
                        Text("Creator & Lead Architect of NexBeat · Sri Lanka")
                            .font(.caption)
                            .foregroundColor(NexBeatColors.accent)
                        Text("100% Free Pure Guest Mode — Zero tracking, ads, or accounts.")
                            .font(.caption)
                            .foregroundColor(NexBeatColors.muted)
                    }
                    Link("GitHub Profile (PandaSL2)", destination: URL(string: "https://github.com/PandaSL2")!)
                    Link("Buy Me a Coffee (Ko-fi)", destination: URL(string: "https://ko-fi.com/theekshanadinujaya")!)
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
            Button { player.download(track) } label: {
                Image(systemName: player.isDownloaded(track) ? "checkmark.circle.fill" : "arrow.down.circle")
                    .foregroundColor(player.isDownloaded(track) ? NexBeatColors.accent : NexBeatColors.muted)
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
        if activeMood == mood {
            activeMood = nil
            return
        }
        activeMood = mood
        moodTracks = await MusicEngine.shared.fetchMoodFeed(mood: mood)
    }

    private func runSearch() async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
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
