import Foundation

final class MusicEngine {
    static let shared = MusicEngine()

    private var cachedVisitorData: String = ""
    private var visitorExpiresAt: Date = .distantPast
    private var streamCache: [String: (url: URL, userAgent: String, expiresAt: Date)] = [:]

    private let webUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1"
    private let iosClientUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_2 like Mac OS X;)"
    private let visionClientUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private init() {}

    // MARK: - Visitor Data
    func getVisitorData(forceRefresh: Bool = false) async -> String {
        if !forceRefresh, !cachedVisitorData.isEmpty, visitorExpiresAt > Date() {
            return cachedVisitorData
        }
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/visitor_id?prettyPrint=false") else { return cachedVisitorData }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20260114.01.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rc = json["responseContext"] as? [String: Any],
           let vd = rc["visitorData"] as? String, !vd.isEmpty {
            cachedVisitorData = vd
            visitorExpiresAt = Date().addingTimeInterval(2 * 3600)
            return vd
        }
        return cachedVisitorData
    }

    // MARK: - Search Songs (YouTube Music WEB_REMIX + Jamendo Fallback)
    func searchSongs(query: String, limit: Int = 24) async -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let url = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false") {
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
            req.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")

            let payload: [String: Any] = [
                "context": [
                    "client": [
                        "clientName": "WEB_REMIX",
                        "clientVersion": "1.20260114.01.00",
                        "hl": "en",
                        "gl": "US"
                    ]
                ],
                "query": trimmed,
                "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            if let (data, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) {
                let parsed = extractYouTubeSongs(from: json)
                if !parsed.isEmpty {
                    return Array(parsed.prefix(limit))
                }
            }
        }
        return await searchJamendo(query: trimmed, limit: limit)
    }

    private func extractYouTubeSongs(from root: Any) -> [Track] {
        var results: [Track] = []
        var seen = Set<String>()

        func walk(_ node: Any) {
            if let arr = node as? [Any] {
                for item in arr { walk(item) }
                return
            }
            guard let dict = node as? [String: Any] else { return }

            if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                let pid = (r["playlistItemData"] as? [String: Any])?["videoId"] as? String
                let overlayId = ((((r["overlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any]
                let watchId = (overlayId?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
                let videoId = pid ?? watchId

                if let vid = videoId, !vid.isEmpty, !seen.contains(vid) {
                    let cols = r["flexColumns"] as? [[String: Any]] ?? []
                    let titleRuns = ((cols.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                    let title = titleRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)

                    var artistParts: [String] = []
                    var durStr = "3:30"
                    var durSec: Double = 210
                    if cols.count > 1 {
                        let subRuns = ((cols[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                        for run in subRuns {
                            guard let t = (run["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !t.isEmpty, t != "•", t != "·" else { continue }
                            if t.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil {
                                durStr = t
                                durSec = parseDuration(t)
                            } else if t.range(of: #"^(Song|Video|Single|EP|Album|[\d.,]+[KMB]?\s*plays?)$"#, options: [.regularExpression, .caseInsensitive]) == nil {
                                artistParts.append(t)
                            }
                        }
                    }

                    let thumbs = (((r["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] ?? []
                    let rawThumb = (thumbs.last?["url"] as? String) ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
                    let thumb = rawThumb.replacingOccurrences(of: #"=w\d+-h\d+-[^&?]*"#, with: "=w544-h544-l90-rj", options: .regularExpression)

                    if !title.isEmpty {
                        seen.insert(vid)
                        results.append(Track(
                            id: vid,
                            title: title,
                            artist: artistParts.prefix(2).joined(separator: ", ").isEmpty ? "Unknown Artist" : artistParts.prefix(2).joined(separator: ", "),
                            thumbnailUrl: thumb,
                            duration: durStr,
                            durationSec: durSec,
                            directUrl: nil,
                            localFileName: nil,
                            source: "youtube"
                        ))
                    }
                }
            }

            for (_, val) in dict { walk(val) }
        }

        walk(root)
        return results
    }

    private func searchJamendo(query: String, limit: Int) async -> [Track] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.jamendo.com/v3.0/tracks/?client_id=56d30c95&format=json&limit=\(limit)&audioformat=mp32&search=\(encoded)") else { return [] }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = json["results"] as? [[String: Any]] else { return [] }
        return arr.compactMap { item -> Track? in
            guard let audio = item["audio"] as? String, !audio.isEmpty else { return nil }
            let id = "jamendo_\(item["id"] ?? UUID().uuidString)"
            let dur = (item["duration"] as? Double) ?? Double(item["duration"] as? Int ?? 180)
            return Track(
                id: id,
                title: (item["name"] as? String) ?? "Untitled",
                artist: (item["artist_name"] as? String) ?? "Jamendo Artist",
                thumbnailUrl: (item["album_image"] as? String) ?? (item["image"] as? String) ?? "",
                duration: formatDuration(dur),
                durationSec: dur,
                directUrl: audio,
                localFileName: nil,
                source: "jamendo"
            )
        }
    }

    // MARK: - Stream Resolution (Prefers Native iOS Hardware AAC audio/mp4!)
    func resolveStream(for track: Track, forceRefresh: Bool = false) async throws -> (url: URL, userAgent: String) {
        if let localName = track.localFileName {
            let localURL = downloadsDirectory().appendingPathComponent(localName)
            if FileManager.default.fileExists(atPath: localURL.path) {
                return (localURL, iosClientUA)
            }
        }
        if let direct = track.directUrl, let url = URL(string: direct) {
            return (url, webUserAgent)
        }
        if !forceRefresh, let cached = streamCache[track.id], cached.expiresAt > Date() {
            return (cached.url, cached.userAgent)
        }

        let vd = await getVisitorData(forceRefresh: forceRefresh)
        let clients: [(name: String, id: String, version: String, ua: String, extra: [String: Any])] = [
            ("IOS", "5", "20.10.4", iosClientUA, ["deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iOS", "osVersion": "18.2.0"]),
            ("VISIONOS", "101", "0.1", visionClientUA, [:])
        ]

        guard let endpoint = URL(string: "https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false") else {
            throw URLError(.badURL)
        }

        for client in clients {
            var clientCtx: [String: Any] = [
                "clientName": client.name,
                "clientVersion": client.version,
                "hl": "en",
                "gl": "US"
            ]
            for (k, v) in client.extra { clientCtx[k] = v }
            if !vd.isEmpty { clientCtx["visitorData"] = vd }

            var req = URLRequest(url: endpoint, timeoutInterval: 10)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(client.ua, forHTTPHeaderField: "User-Agent")
            req.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
            req.setValue(client.version, forHTTPHeaderField: "X-YouTube-Client-Version")
            if !vd.isEmpty { req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id") }

            let body: [String: Any] = [
                "context": ["client": clientCtx],
                "videoId": track.id,
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sd = json["streamingData"] as? [String: Any],
                  let formats = sd["adaptiveFormats"] as? [[String: Any]] else { continue }

            // iOS AVPlayer natively decodes audio/mp4 (AAC) in hardware!
            let audioFormats = formats.filter { f in
                guard let u = f["url"] as? String, !u.isEmpty,
                      let mime = f["mimeType"] as? String else { return false }
                return mime.hasPrefix("audio/mp4")
            }.sorted { a, b in
                ((a["bitrate"] as? Int) ?? 0) > ((b["bitrate"] as? Int) ?? 0)
            }

            for fmt in audioFormats.prefix(3) {
                guard let urlStr = fmt["url"] as? String, let streamURL = URL(string: urlStr) else { continue }
                if await probeStream(url: streamURL, userAgent: client.ua) {
                    streamCache[track.id] = (streamURL, client.ua, Date().addingTimeInterval(3.5 * 3600))
                    return (streamURL, client.ua)
                }
            }
        }
        throw NSError(domain: "NexBeat", code: 404, userInfo: [NSLocalizedDescriptionKey: "Could not resolve audio stream"])
    }

    private func probeStream(url: URL, userAgent: String) async -> Bool {
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse {
            return http.statusCode == 200 || http.statusCode == 206
        }
        return false
    }

    // MARK: - Home, Moods, Instant Mix
    func fetchHomeFeed(history: [Track], liked: [Track], forceFresh: Bool = false) async -> (speedDial: [Track], trending: [Track], chill: [Track]) {
        let artists = Array(Set((history + liked).map(\.artist).filter { !$0.isEmpty && $0 != "Unknown Artist" }))
        let freshTrends = ["global top hits 2026", "viral pop hits 2026", "sinhala new songs 2026", "christmas holiday classics music", "late night vibes hits"]
        let freshChills = ["cozy winter lofi beats", "chill acoustic coffeehouse", "ambient sleep piano", "soft indie chill vibes"]

        let speedQ = forceFresh ? "\(artists.randomElement() ?? "top hits 2026") songs mix" : "\(artists.first ?? "top hits 2026") popular songs"
        let trendQ = forceFresh ? (freshTrends.randomElement() ?? "global top hits 2026") : "global top hits music 2026"
        let chillQ = forceFresh ? (freshChills.randomElement() ?? "chill lofi beats") : "chill lofi ambient vibes music"

        async let sd = searchSongs(query: speedQ, limit: 12)
        async let tr = searchSongs(query: trendQ, limit: 14)
        async let ch = searchSongs(query: chillQ, limit: 12)

        let (speedRes, trendRes, chillRes) = await (sd, tr, ch)
        let baseSpeed = speedRes.isEmpty ? trendRes : speedRes
        return (
            Array((forceFresh ? baseSpeed.shuffled() : baseSpeed).prefix(8)),
            Array((forceFresh ? trendRes.shuffled() : trendRes).prefix(12)),
            Array((forceFresh ? chillRes.shuffled() : chillRes).prefix(12))
        )
    }

    func fetchMoodFeed(mood: String) async -> [Track] {
        let map: [String: String] = [
            "Relax": "relaxing chill acoustic music songs",
            "Energize": "energetic upbeat pop dance hits",
            "Feel good": "feel good happy upbeat songs",
            "Sleep": "deep sleep ambient piano rain music",
            "Sad": "emotional sad ballad acoustic songs",
            "Romance": "romantic love songs acoustic r&b",
            "Workout": "high energy workout gym hip hop edm"
        ]
        return await searchSongs(query: map[mood] ?? "\(mood) music songs", limit: 24)
    }

    func buildInstantMix(history: [Track], liked: [Track]) async -> [Track] {
        let pool = Array(liked.prefix(6)) + Array(history.prefix(10))
        let artists = Array(Set(pool.map(\.artist).filter { !$0.isEmpty && $0 != "Unknown Artist" })).prefix(3)
        let queries = artists.isEmpty ? ["trending pop hits 2026", "chill electronic vibes"] : artists.map { "\($0) similar songs mix" }

        var discovered: [Track] = []
        for q in queries {
            discovered.append(contentsOf: await searchSongs(query: q, limit: 10))
        }

        var seen = Set<String>()
        var mix: [Track] = []
        let fresh = discovered.filter { t in !pool.contains(where: { $0.id == t.id }) }
        for t in (fresh.prefix(14) + pool.shuffled().prefix(10) + discovered) {
            if mix.count >= 24 { break }
            if !seen.contains(t.id) {
                seen.insert(t.id)
                mix.append(t)
            }
        }
        return mix
    }

    // MARK: - Search Suggestions & Start Radio
    func fetchSearchSuggestions(query: String) async -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2,
              let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=\(enc)") else { return [] }
        if let (data, resp) = try? await URLSession.shared.data(from: url),
           let http = resp as? HTTPURLResponse, http.statusCode == 200,
           let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
           arr.count > 1,
           let list = arr[1] as? [String] {
            return Array(list.prefix(8))
        }
        return []
    }

    func startRadio(for track: Track) async -> [Track] {
        let found = await searchSongs(query: "\(track.title) \(track.artist) similar songs mix", limit: 24)
        var seen = Set<String>([track.id])
        var radio = [track]
        for t in found where !seen.contains(t.id) {
            seen.insert(t.id)
            radio.append(t)
        }
        return radio
    }

    // MARK: - ListenBrainz Scrobbling
    func submitListenBrainz(track: Track, token: String, listenType: String = "playing_now") async {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty, let url = URL(string: "https://api.listenbrainz.org/1/submit-listens") else { return }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Token \(cleanToken)", forHTTPHeaderField: "Authorization")
        var item: [String: Any] = [
            "track_metadata": [
                "artist_name": track.artist,
                "track_name": track.title
            ]
        ]
        if listenType == "single" {
            item["listened_at"] = Int(Date().timeIntervalSince1970)
        }
        let body: [String: Any] = [
            "listen_type": listenType,
            "payload": [item]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: - 3-Provider Synced Lyrics (LRCLIB -> YouTube Music -> YouTube Timed Captions)
    func fetchLyrics(title: String, artist: String, durationSec: Double, videoId: String = "") async -> LyricsResult {
        let cleanTitle = title.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !cleanTitle.isEmpty {
            if let tEnc = cleanTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let aEnc = cleanArtist.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: "https://lrclib.net/api/get?track_name=\(tEnc)&artist_name=\(aEnc)&duration=\(Int(durationSec))") {
                var req = URLRequest(url: url, timeoutInterval: 6)
                req.setValue("NexBeat-iOS/4.8.0", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let synced = parseLRC(json["syncedLyrics"] as? String ?? "")
                    let plain = json["plainLyrics"] as? String ?? ""
                    if synced.count >= 2 || !plain.isEmpty {
                        return LyricsResult(synced: synced, plain: plain, source: "LRCLIB")
                    }
                }
            }

            if let qEnc = "\(cleanTitle) \(cleanArtist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: "https://lrclib.net/api/search?q=\(qEnc)") {
                var req = URLRequest(url: url, timeoutInterval: 6)
                req.setValue("NexBeat-iOS/4.8.0", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                   let best = arr.first(where: { ($0["syncedLyrics"] as? String)?.isEmpty == false }) ?? arr.first {
                    let synced = parseLRC(best["syncedLyrics"] as? String ?? "")
                    let plain = best["plainLyrics"] as? String ?? ""
                    if synced.count >= 2 || !plain.isEmpty {
                        return LyricsResult(synced: synced, plain: plain, source: "LRCLIB")
                    }
                }
            }
        }

        // Provider 2: YouTube Music native lyrics
        if let ytm = await fetchYouTubeMusicLyrics(videoId: videoId) {
            return ytm
        }

        // Provider 3: YouTube timed captions
        if let cap = await fetchYouTubeCaptionsLyrics(videoId: videoId) {
            return cap
        }

        return LyricsResult(synced: [], plain: "", source: "")
    }

    private func fetchYouTubeMusicLyrics(videoId: String) async -> LyricsResult? {
        guard !videoId.isEmpty, !videoId.hasPrefix("jamendo_"),
              let nextUrl = URL(string: "https://music.youtube.com/youtubei/v1/next?prettyPrint=false") else { return nil }
        var req = URLRequest(url: nextUrl, timeoutInterval: 6)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        let ctx: [String: Any] = ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20260114.01.00", "hl": "en", "gl": "US"]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["context": ctx, "videoId": videoId])

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }

        var browseId: String?
        func findBrowse(_ node: Any) {
            if browseId != nil { return }
            if let arr = node as? [Any] { arr.forEach(findBrowse); return }
            guard let dict = node as? [String: Any] else { return }
            if let tr = dict["tabRenderer"] as? [String: Any],
               let ep = tr["endpoint"] as? [String: Any],
               let be = ep["browseEndpoint"] as? [String: Any],
               let bid = be["browseId"] as? String, bid.hasPrefix("MPLYt") {
                browseId = bid
                return
            }
            dict.values.forEach(findBrowse)
        }
        findBrowse(json)
        guard let bid = browseId, let bUrl = URL(string: "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false") else { return nil }

        var bReq = URLRequest(url: bUrl, timeoutInterval: 6)
        bReq.httpMethod = "POST"
        bReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        bReq.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        bReq.httpBody = try? JSONSerialization.data(withJSONObject: ["context": ctx, "browseId": bid])
        guard let (bData, _) = try? await URLSession.shared.data(for: bReq),
              let bJson = try? JSONSerialization.jsonObject(with: bData) else { return nil }

        var plain = ""
        func findText(_ node: Any) {
            if !plain.isEmpty { return }
            if let arr = node as? [Any] { arr.forEach(findText); return }
            guard let dict = node as? [String: Any] else { return }
            if let shelf = dict["musicDescriptionShelfRenderer"] as? [String: Any],
               let desc = shelf["description"] as? [String: Any],
               let runs = desc["runs"] as? [[String: Any]] {
                plain = runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
            dict.values.forEach(findText)
        }
        findText(bJson)
        return plain.count >= 20 ? LyricsResult(synced: [], plain: plain, source: "YouTube Music") : nil
    }

    private func fetchYouTubeCaptionsLyrics(videoId: String) async -> LyricsResult? {
        guard !videoId.isEmpty, !videoId.hasPrefix("jamendo_"),
              let url = URL(string: "https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        let vd = await getVisitorData()
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(visionClientUA, forHTTPHeaderField: "User-Agent")
        req.setValue("101", forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue("0.1", forHTTPHeaderField: "X-YouTube-Client-Version")
        if !vd.isEmpty { req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        var clientCtx: [String: Any] = ["clientName": "VISIONOS", "clientVersion": "0.1", "hl": "en", "gl": "US"]
        if !vd.isEmpty { clientCtx["visitorData"] = vd }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["context": ["client": clientCtx], "videoId": videoId])

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let caps = json["captions"] as? [String: Any],
              let list = caps["playerCaptionsTracklistRenderer"] as? [String: Any],
              let tracks = list["captionTracks"] as? [[String: Any]],
              let track = tracks.first(where: { ($0["kind"] as? String) != "asr" }) ?? tracks.first,
              let baseUrl = track["baseUrl"] as? String,
              let capUrl = URL(string: "\(baseUrl)&fmt=json3"),
              let (cData, _) = try? await URLSession.shared.data(from: capUrl),
              let cJson = try? JSONSerialization.jsonObject(with: cData) as? [String: Any],
              let events = cJson["events"] as? [[String: Any]] else { return nil }

        let noiseRegex = try? NSRegularExpression(pattern: #"^\[?(?:music|applause|laughter|cheering|singing|instrumental|foreign|audio|sound|silence)\]?$"#, options: [.caseInsensitive])
        var synced: [LyricLine] = []
        for ev in events {
            guard let ms = ev["tStartMs"] as? Double ?? (ev["tStartMs"] as? Int).map(Double.init),
                  let segs = ev["segs"] as? [[String: Any]] else { continue }
            let txt = segs.compactMap { $0["utf8"] as? String }.joined().replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !txt.isEmpty else { continue }
            let range = NSRange(location: 0, length: (txt as NSString).length)
            if let nr = noiseRegex, nr.firstMatch(in: txt, range: range) != nil { continue }
            synced.append(LyricLine(time: ms / 1000.0, text: txt))
        }
        return synced.count >= 3 ? LyricsResult(synced: synced, plain: "", source: "Synced Captions") : nil
    }

    private func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            guard let m = regex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 5 else { continue }
            let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let sec = Double(ns.substring(with: m.range(at: 2))) ?? 0
            let msStr = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)).padding(toLength: 3, withPad: "0", startingAt: 0) : "0"
            let ms = Double(msStr.prefix(3)) ?? 0
            let lineText = ns.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !lineText.isEmpty {
                lines.append(LyricLine(time: min * 60 + sec + ms / 1000.0, text: lineText))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    // MARK: - Offline Downloads (.m4a)
    func downloadsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("NexBeatDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func downloadTrack(_ track: Track) async throws -> String {
        let resolved = try await resolveStream(for: track)
        if resolved.url.isFileURL {
            return resolved.url.lastPathComponent
        }
        let safe = "\(track.id).m4a"
        let dest = downloadsDirectory().appendingPathComponent(safe)
        var req = URLRequest(url: resolved.url, timeoutInterval: 60)
        req.setValue(resolved.userAgent, forHTTPHeaderField: "User-Agent")
        let (tempURL, resp) = try await URLSession.shared.download(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return safe
    }

    // MARK: - iOS-Specific GitHub Releases Update Checker (strictly .ipa assets!)
    func checkForUpdate(currentVersion: String) async -> UpdateInfo {
        guard let url = URL(string: "https://api.github.com/repos/PandaSL2/NexBeat/releases?per_page=10") else {
            return UpdateInfo(hasUpdate: false, currentVersion: currentVersion, latestVersion: currentVersion, releaseUrl: "https://github.com/PandaSL2/NexBeat/releases", downloadUrl: nil, assetName: nil, notes: "")
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("NexBeat-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let releases = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return UpdateInfo(hasUpdate: false, currentVersion: currentVersion, latestVersion: currentVersion, releaseUrl: "https://github.com/PandaSL2/NexBeat/releases", downloadUrl: nil, assetName: nil, notes: "")
        }

        for rel in releases {
            if (rel["draft"] as? Bool) == true || (rel["prerelease"] as? Bool) == true { continue }
            let assets = rel["assets"] as? [[String: Any]] ?? []
            guard let ipaAsset = assets.first(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".ipa") == true }) else { continue }
            let rawTag = ((rel["tag_name"] as? String) ?? "").replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
            let isNewer = compareSemver(rawTag, currentVersion) > 0
            return UpdateInfo(
                hasUpdate: isNewer,
                currentVersion: currentVersion,
                latestVersion: rawTag.isEmpty ? currentVersion : rawTag,
                releaseUrl: (rel["html_url"] as? String) ?? "https://github.com/PandaSL2/NexBeat/releases",
                downloadUrl: ipaAsset["browser_download_url"] as? String,
                assetName: ipaAsset["name"] as? String,
                notes: (rel["body"] as? String) ?? ""
            )
        }

        return UpdateInfo(hasUpdate: false, currentVersion: currentVersion, latestVersion: currentVersion, releaseUrl: "https://github.com/PandaSL2/NexBeat/releases", downloadUrl: nil, assetName: nil, notes: "")
    }

    private func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let diff = (i < pa.count ? pa[i] : 0) - (i < pb.count ? pb[i] : 0)
            if diff != 0 { return diff }
        }
        return 0
    }

    private func parseDuration(_ str: String) -> Double {
        let p = str.split(separator: ":").compactMap { Double($0) }
        if p.count == 2 { return p[0] * 60 + p[1] }
        if p.count == 3 { return p[0] * 3600 + p[1] * 60 + p[2] }
        return 210
    }

    private func formatDuration(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
