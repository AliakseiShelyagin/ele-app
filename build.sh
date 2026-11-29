#!/usr/bin/env bash
# Build the app with the server URL and client key from .env (this folder) compiled in.
#   ./build.sh web | apk | ios | windows | linux | macos   [extra flutter args]
#   ./build.sh run [device]                                 (flutter run with the same defines)
# The values are passed as --dart-define and never stored in config files.
set -euo pipefail
cd "$(dirname "$0")"
ENV_FILE="${ENV_FILE:-.env}"
val() { [ -f "$ENV_FILE" ] && grep -E "^$1=" "$ENV_FILE" | tail -1 | cut -d= -f2- | sed -e 's/^"//' -e 's/"$//' || true; }
KEY="${ELE_CLIENT_KEY:-$(val ELE_CLIENT_KEY)}"
URL="${ELE_SERVER_URL:-$(val ELE_SERVER_URL)}"
[ -n "$KEY" ] || echo "warning: ELE_CLIENT_KEY not set - enter it in the app's Settings" >&2
DEFINES=(--dart-define=ELE_CLIENT_KEY="$KEY" --dart-define=ELE_SERVER_URL="$URL")
FLUTTER="${FLUTTER:-$(command -v flutter || echo /c/src/flutter/bin/flutter)}"
target="${1:-web}"; shift || true
case "$target" in
  run) "$FLUTTER" run "${DEFINES[@]}" "$@" ;;
  apk) "$FLUTTER" build apk --release "${DEFINES[@]}" "$@" ;;
  *)   "$FLUTTER" build "$target" --release "${DEFINES[@]}" "$@" ;;
esac
