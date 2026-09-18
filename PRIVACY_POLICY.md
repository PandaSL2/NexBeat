# Privacy Policy for NexBeat

Last updated: September 18, 2026

NexBeat is developed and maintained as an open-source, community-driven application by an independent solo developer. Built upon open-source audio foundations with custom feature additions, advanced security tools, and personalized processing, this application is provided free of charge and intended for use as-is.

---

### 1. Information Collection and Privacy
NexBeat respects your privacy. The application **does not collect, harvest, track, or sell any personally identifiable information (PII)**. 

- **Local Storage**: All user settings, preferences, listening history, offline downloaded tracks, and caches remain strictly stored on your local device.
- **In-Device AI Recommendations**: Smart song recommendations are computed locally on your device using your listening history. No personal audio habits or private data are sent to external AI servers for profiling.
- **Encrypted Secret Vault**: Files secured within the Secret Vault are encrypted locally using Android Hardware KeyStore (AES-256-GCM). Vault files remain private on your device unless you explicitly generate a temporary peer-to-peer expirable share link.

---

### 2. Third-Party Endpoint Interactions
To deliver playback, lyrics, metadata, and social integration, NexBeat communicates directly with standard public service endpoints:

- **YouTube Music API**: For music streaming, search queries, and catalog discovery.
- **Spotify Plugin Resolver & Apple Music**: For resolving Spotify track links and fetching editorial music metadata.
- **Lyrics Providers (LrcLib, KuGou, BetterLyrics, SimpMusic)**: To fetch synchronized lyrics for playing tracks.
- **Shazam / Music Recognition**: For in-app audio recognition queries when activated by the user.
- **Last.fm & ListenBrainz**: Optional scrobbling integrations (activated only if explicitly configured in settings).
- **Discord**: Optional Discord Rich Presence integration to display current playback status on your Discord profile.
- **GitHub**: To check for new app releases and download official update packages.

These third-party services operate under their respective privacy policies. NexBeat does not operate private telemetry, tracking, or user data collection servers.

---

### 3. App Permissions Requested
NexBeat requests only the essential Android permissions required to function properly:

- **Storage / Media Audio & Files**: To read local audio files for offline playback and manage encrypted files inside the Secret Vault.
- **Internet & Network State**: To stream online audio, fetch lyrics, resolve music links, and check for software updates.
- **Notifications**: To display active media playback controls in the status bar and deliver optional update availability notices.
- **Foreground Service**: To keep audio playback running seamlessly in the background when the app is minimized.

---

### 4. Contact & Support
If you have any questions, bug reports, or suggestions regarding this Privacy Policy or the NexBeat project, please reach out via our official GitHub repository:

🔗 **GitHub Repository**: [https://github.com/PandaSL2/NexBeat](https://github.com/PandaSL2/NexBeat)
