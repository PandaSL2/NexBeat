NexBeat for macOS (v4.6.7)
==========================

Because Apple macOS .dmg disk images require macOS (hdiutil) to package, this folder is ready to build on any Mac (Apple Silicon M1/M2/M3/M4 or Intel) or automatically via GitHub Actions:

Option 1 — Build on any Mac (1 click):
1. Install Node.js 20+ from https://nodejs.org
2. Double-click `build-mac.command` in the `Mac Version` folder (or run `npm install && npm run build` in Terminal).
3. The `.dmg` installers (`NexBeat-4.6.7-arm64.dmg` and `NexBeat-4.6.7-x64.dmg`) will be created right here inside `Mac Version Release/`.

Option 2 — Build automatically on GitHub Actions (no Mac needed):
- Run the `.github/workflows/build-mac.yml` workflow in your GitHub repository to download the ready-to-share macOS `.dmg` artifacts.
