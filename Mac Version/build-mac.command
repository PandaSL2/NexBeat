#!/bin/bash
set -e
cd "$(dirname "$0")"
echo "=== Building NexBeat for macOS (Apple Silicon & Intel .dmg) ==="
npm install --no-audit --no-fund
npm run build
echo ""
echo "Done! Your macOS .dmg installers are in: Mac Version Release/"
open "Mac Version Release"
