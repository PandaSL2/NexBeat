# NexBeat

**NexBeat** — A modern, open-source music player for Android built with Kotlin & Jetpack Compose. Powered by YouTube Music.

> This repository hosts **GitHub Releases** for automatic in-app updates.  

---

## Downloads

| Version | Date | APK | Size |
|---------|------|-----|------|
| v4.3.5 | 2026-09-19 | [NexBeat-v4.3.5-universal-release.apk](https://github.com/PandaSL2/NexBeat/releases/download/v4.3.5/NexBeat-4.3.5.apk) | 36.2 MB |

All APKs are **universal** (supports arm64-v8a, armeabi-v7a, x86, x86_64).


<img width="1500" height="2000" alt="IMG_20260918_171946" src="https://github.com/user-attachments/assets/73658e33-6eec-4171-8a4c-363188e04c9f" />
---

## Core Features

- **In-Device AI Song Recommendations**:
  - **Automatic Smart AI Recommendations**: Built-in intelligent AI engine that generates personalized song recommendations based on your listening habits and history.
  - **Zero Manual Setup Required**: Works automatically right out of the box — no complex setup or external accounts needed.
  - **Ultra-Low Memory Footprint**: Highly efficient in-device processing using minimal memory (~5MB) with full online connectivity.

- **🌐 Zero-Rated Social Media Data Saver**:
  - **Automatic Mobile Data Package Saving**: Built-in zero-rated Social Media CDN routing (WhatsApp, Facebook, TikTok, YouTube CDN) working silently by default.
  - **Save Money on Mobile Data**: Allows users with mobile carrier Social Media Data Packages to stream high-quality music without consuming their main data packages.

- **📥 1-Tap Offline Song Downloading (Spotify-Style)**:
  - **Instant Player Downloads**: Dedicated 1-tap download button positioned right inside the main player screen next to playback controls.
  - **Live Download Status**: Real-time visual progress indicator (Queued/Downloading spinner $\rightarrow$ Offline Checkmark) with single-tap offline removal options.

- **Multi-Source Streaming & Integration**:
  - **YouTube Music Streaming**: Access the entire YouTube Music catalog, search songs, play albums, and explore charts.
  - **Spotify & Apple Music Connections**: Integrated Spotify plugin link resolver and track matcher for 100% playable streams across playlists and URLs.
  - **Local Music Library**: Scan and organize local audio files (MP3, FLAC, M4A, etc.) from device storage with high-fidelity local playback.
  - **Custom Community & Private Playlists**: Create playlists combining local MP3s and YouTube tracks, with the option to publish them to your Home Screen.

- **🔊 Earpiece Stereo (Dual Speaker Boost)**:
  - **Pseudo-Stereo for Single-Speaker Devices**: Leverages the top earpiece speaker as a secondary speaker alongside the main bottom speaker.
  - **Hardware-Safe 30% / 70% Sound Balance**: Calibrated at a safe 30% earpiece / 70% bottom speaker volume ratio to produce rich dual-speaker sound without risking speaker damage.
  - **Quick Sound Controls**: Toggle switch available in Player Settings and directly inside the Equalizer Dialog.

- **🔒 Secret Encrypted Vault & Hardware Security**:
  - **Hardware KeyStore AES-256-GCM Encryption**: Securely hide private photos, videos, and media files (unlock by pressing and holding the NexBeat logo for 10 seconds with PIN authentication).
  - **Image Grid Previews & Batch Actions**: Real-time thumbnail previews with multi-select batch actions (Delete, Restore, Share).
  - **Encrypted Expirable Share Links**: Share vault files with optional Security Passcodes and expiration timers (15m, 1h, 24h, 7d, or live stream).
  - **Clickable Hyperlink Formatting**: Formatted URLs with clean spacing so messaging apps (WhatsApp, Telegram, SMS) display links as clickable blue hyperlinks.

- **🎶 "Together" Remote & Online Listening**:
  - **Real-Time Playback Synchronization**: Listen to the same music live with friends across LAN or Online connections without needing the same Wi-Fi.
  - **One-Click Deep Link Joining**: Instant join links (`http://nexbeat.app/together?code=XXXXXX`) that open NexBeat directly and auto-connect guests to the room without passcodes or expiration dates.
  - **Live Listener Status Display**: Session hosts can view joined participants' display names live in real-time under the active status card.

- **Offline Downloads & Smart Caching**: Download tracks for uninterrupted offline listening with smart storage caching.
- **Discord Rich Presence**: Share what you are listening to in real-time directly on Discord.
- **Scrobbling Support**: Full integration with Last.fm & ListenBrainz to log and track your listening history.
- **Built-in Equalizer**: Multi-band hardware audio equalizer with Bass Boost and Virtualizer support.
- **Content Moderation Engine**: Mandatory user content agreement with a 3-report automatic community content removal threshold for safe sharing.

---

## 🎨 Advanced Customization & Appearance

Customize the interface to fit your unique visual style directly via the **Appearance Page**:

- **Aesthetic Themes & Color Engine**:
  - **Dynamic Theme Engine**: Automatically generate color schemes matching your device wallpaper or current album artwork.
  - **Custom Color Palettes**: Pick and customize colors manually when dynamic themes are disabled.
  - **Pure Black (OLED) Mode**: Deep obsidian dark mode optimized to save battery on OLED screens.
  - **Typography Scale**: Adjust font scaling dynamically (0.8x to 1.4x) or use system default fonts.
  - **Streamlined Navigation Bar**: Clutter-free bottom navigation bar `[Home | Search | Library]` for effortless navigation.

- **Player Interface Stylization**:
  - **6 Distinct Player Designs**: Choose from multiple layouts (V1 to V6) depending on your preference for minimal or info-rich styles.
  - **Responsive Header Layout**: Fluid `// NOW PLAYING` header and support badge scaling cleanly on all screen sizes.
  - **Stunning Player Backgrounds**: Configure standard backgrounds, custom image backdrops, real-time blurs, animated glows, Apple Music-style mesh gradients, or live-responsive canvas visualizers.
  - **Custom Playback Sliders**: Choose standard, wavy, thick, circular, or simple visual seekbars.
  - **Artwork Customization**: Set album art corner radiuses or crop artwork to square templates.
  - **Gestures**: Swap tracks easily by swiping left/right on the player artwork.

- **Fluid & Word-Synced Lyrics (Lyrics V2)**:
  - Powered by a premium, fluid word-synchronized lyrics engine (Apple Music style).
  - Customize text alignment (Left, Center, Right), adjust text size (16sp to 36sp), and modify line spacing.
  - Choose animated lyric transitions: None, Fade, Glow, Slide, Karaoke, or Apple Music style.
  - Interactive playback: Tap any lyric line to skip or seek directly to that exact part of the track.

---

## 🔄 Seamless In-App Updates

Stay up-to-date with new feature releases directly inside the application:

- **Update Notifications**: Receive a push notification the moment a new release is available on GitHub.
- **Direct Settings Navigation**: Clicking the update notification takes you straight to **Settings -> Updates**.
- **In-App Download & Installation**: View your current version alongside the latest release. Tap to download and install the update directly inside the app.
- **Integrated Changelog**: Read release notes and see exactly what's new in the **Settings -> Changelog** tab before updating.

---

## ⚡ Optimizations & Stability (v4.3.5)

- **🌐 Zero-Rated Social Data Saver**: Secret default routing for WhatsApp, Facebook, TikTok, and YouTube CDN packages to save mobile data costs.
- **📥 1-Tap Spotify-Style Download Button**: Instant downloading and status indicators right on the main player screen.
- **🖼️ High-Speed System Media Notification Artwork**: Optimized artwork engine ensuring album covers display instantly on system lockscreen and notification shade cards.
- **📱 Ultra-Low Memory & Hardware Adaptation**: Dynamic memory cache allocation guaranteeing ultra-fast, lag-free performance on 1GB RAM budget devices as well as flagship phones.
- **🧹 Clean App Closing Lifecycle**: Automatic memory cleanup and background service shutdown when swiped away from Recents while paused.
- **✨ In-Device AI Recommendations**: Integrated intelligent recommendation model with zero manual setup.
- **🎧 Spotify Plugin Link Resolver**: Spotify link resolver and track matching for 100% playable audio streams.
- **🔊 Earpiece Stereo**: Dual Speaker Mode using the top earpiece speaker as a secondary speaker (30% / 70% balance).
- **🔒 Secret Vault Enhancements**: Image grid previews, batch actions, and refined 10-second press-and-hold logo trigger.
- **⚡ Zero-Crash Shield**: Safe background exception handling across coroutines and services.
- **Adaptive Quality**: Auto-detects network conditions (2G/3G/4G/WiFi) and adjusts audio bitrate accordingly.
- **R8 Full Optimization**: Compact 36.2 MB APK size with ultra-fast app startup.

---

## Requirements

- Android 8.0+ (API 26)
- Internet connection for streaming
