import SwiftUI

enum NexBeatColors {
    static let bg = Color(red: 0.027, green: 0.059, blue: 0.043)       // #070F0B
    static let card = Color(red: 0.071, green: 0.125, blue: 0.094)     // #122018
    static let glass = Color(red: 0.043, green: 0.078, blue: 0.059)    // #0B140F
    static let accent = Color(red: 0.114, green: 0.725, blue: 0.329)   // #1DB954
    static let accentBright = Color(red: 0.204, green: 0.878, blue: 0.439)
    static let rose = Color(red: 1.0, green: 0.302, blue: 0.427)       // #FF4D6D
    static let muted = Color(red: 0.576, green: 0.671, blue: 0.627)
}

enum PlayerThemeStyle: String, Codable, CaseIterable, Identifiable {
    case obsidianEmerald = "Obsidian Emerald"
    case pureBlack = "Pure Black"
    case midnightGlow = "Midnight Glow"

    var id: String { rawValue }
}

struct Track: Identifiable, Codable, Equatable, Hashable {
    let id: String
    let title: String
    let artist: String
    let thumbnailUrl: String
    let duration: String
    let durationSec: Double
    var directUrl: String?
    var localFileName: String?
    var source: String // "youtube", "jamendo", "local"
}

struct UserPlaylist: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var tracks: [Track]
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: Double
    let text: String
}

struct LyricsResult {
    let synced: [LyricLine]
    let plain: String
    let source: String
}

enum RepeatMode: String, Codable {
    case off, all, one
}

struct UpdateInfo: Identifiable {
    let id = UUID()
    let hasUpdate: Bool
    let currentVersion: String
    let latestVersion: String
    let releaseUrl: String
    let downloadUrl: String?
    let assetName: String?
    let notes: String
}

struct PersistedStore: Codable {
    var liked: [Track] = []
    var history: [Track] = []
    var downloads: [Track] = []
    var playlists: [UserPlaylist] = []
    var searchHistory: [String] = []
    var shuffle: Bool = false
    var repeatMode: RepeatMode = .off
    var playbackRate: Float = 1.0
    var crossfade: Bool = false
    var christmasMode: Bool = true
    var playerTheme: PlayerThemeStyle = .obsidianEmerald
    var eqPreset: String = "Flat"
    var eqBands: [Double] = [0, 0, 0, 0, 0]
    var listenBrainzEnabled: Bool = false
    var listenBrainzToken: String = ""
}
