#!/usr/bin/env bash
# Linux release build inside WSL, called by build.sh on a Windows host:
#   build_linux_wsl.sh <app folder as /mnt/... path> <release folder as /mnt/... path> [extra flutter args]
# Builds from a copy in ~/ele-build/app (keeps the Windows build files intact) with Flutter from
# ~/flutter (or FLUTTER_HOME). Needs: clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev rsync.
set -euo pipefail
SRC="$1"; REL="$2"; shift 2
COPY="${ELE_WSL_BUILD_DIR:-$HOME/ele-build/app}"
mkdir -p "$COPY"
rsync -a --delete --exclude /build --exclude /.dart_tool --exclude /android/.gradle \
  --exclude /windows/flutter/ephemeral --exclude /linux/flutter/ephemeral --exclude /ios/Pods \
  "$SRC/" "$COPY/"
cd "$COPY"
export PATH="${FLUTTER_HOME:-$HOME/flutter}/bin:$PATH"
RELEASE_DIR="$REL" FLUTTER="$(command -v flutter)" bash ./build.sh linux "$@"
