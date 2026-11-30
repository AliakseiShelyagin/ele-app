#!/usr/bin/env bash
# Build the app with the server URL and client key from .env (this folder) compiled in.
#   ./build.sh web | apk | ios | windows | linux | macos   [extra flutter args]   one build, copied to the release folder
#   ./build.sh run [device]                                flutter run with the same defines (nothing is copied)
#   ./build.sh --release [platforms] [--version X.Y.Z] [--allow-dirty]   a release:
#       - platforms: comma separated (apk,windows,linux,web,macos,ios); default: apk + this host's desktop
#         (on Windows also linux when WSL has Flutter in ~/flutter)
#       - version: sets pubspec.yaml to X.Y.Z; without it the minor version goes up by one (0.1.3 -> 0.2.0).
#         The same X.Y.Z is written to "app_version" in assets/config.json (shown in Settings, see app_info).
#         The build number (+N) always goes up by one.
#       - app/ must be committed (except pubspec.yaml), so the tag matches the build; --allow-dirty skips that.
#       - builds every platform into the release folder (../release, not in git), then commits the version
#         bump in app/ and the new app pointer in the main repo as "v<version>" with the annotated tag
#         v<version> there. Nothing is pushed; the files are meant for the GitHub release of that tag.
# The values from .env are passed as --dart-define and never stored in config files.
# Release names: ele-app-v<version>.apk, ele-app-v<version>-windows-x64.zip,
#                ele-app-v<version>-linux-x64.tar.gz, ele-app-v<version>-web.zip
set -Eeuo pipefail
cd "$(dirname "$0")"
ENV_FILE="${ENV_FILE:-.env}"
val() { [ -f "$ENV_FILE" ] && grep -E "^$1=" "$ENV_FILE" | tail -1 | cut -d= -f2- | sed -e 's/^"//' -e 's/"$//' | tr -d '\r' || true; }
KEY="${ELE_CLIENT_KEY:-$(val ELE_CLIENT_KEY)}"
URL="${ELE_SERVER_URL:-$(val ELE_SERVER_URL)}"
[ -n "$KEY" ] || echo "warning: ELE_CLIENT_KEY not set - the placeholder from assets/config.json is used; enter the real key in the app's Settings" >&2
DEFINES=(--dart-define=ELE_CLIENT_KEY="$KEY" --dart-define=ELE_SERVER_URL="$URL")
FLUTTER="${FLUTTER:-$(command -v flutter || echo /c/src/flutter/bin/flutter)}"
RELEASE_DIR="${RELEASE_DIR:-../release}"
# python for zip archives (python3 on Linux; on Windows "python3" may be the Store stub)
PY="${PYTHON:-$( (python3 -c 'import sys' >/dev/null 2>&1 && echo python3) || echo python)}"
HOST="$(uname -s)"
PUBLISHED=()

app_version() { sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p' pubspec.yaml | head -1; }
config_version() { sed -nE 's/.*"app_version":[[:space:]]*"([^"]*)".*/\1/p' assets/config.json | head -1; }
set_config_version() { sed -i -E "s/(\"app_version\":[[:space:]]*\")[^\"]*\"/\1$1\"/" assets/config.json; }
name() { echo "ele-app-v$(app_version)"; }

archive() {  # archive <zip|gztar> <folder> <output without extension> <name of the folder inside>
  "$PY" - "$@" <<'PYEOF'
import shutil, sys, tempfile, os
fmt, src, out, inner = sys.argv[1:5]
with tempfile.TemporaryDirectory() as tmp:
    shutil.copytree(src, os.path.join(tmp, inner))
    print(shutil.make_archive(out, fmt, root_dir=tmp, base_dir=inner))
PYEOF
}

publish() {  # copy the build output of one target into the release folder
  mkdir -p "$RELEASE_DIR"
  local n; n="$(name)"
  case "$1" in
    apk)     cp build/app/outputs/flutter-apk/app-release.apk "$RELEASE_DIR/$n.apk"; echo "$RELEASE_DIR/$n.apk"
             PUBLISHED+=("$n.apk") ;;
    windows) archive zip build/windows/x64/runner/Release "$RELEASE_DIR/$n-windows-x64" ele-app; PUBLISHED+=("$n-windows-x64.zip") ;;
    linux)   archive gztar build/linux/x64/release/bundle "$RELEASE_DIR/$n-linux-x64" ele-app; PUBLISHED+=("$n-linux-x64.tar.gz") ;;
    web)     archive zip build/web "$RELEASE_DIR/$n-web" ele-app-web; PUBLISHED+=("$n-web.zip") ;;
    *)       echo "(no release copy for $1)" ;;
  esac
}

# Linux from a Windows host: build in WSL on a copy of the app (a Linux build in this folder would
# break the Windows build files), the result goes straight into the release folder.
wsl_path() { local p; p="$(cd "$1" && pwd)"; echo "/mnt/$(echo "${p:1:1}" | tr 'A-Z' 'a-z')${p:2}"; }
wsl_ready() { command -v wsl.exe >/dev/null 2>&1 && wsl.exe -e bash -c 'test -x ~/flutter/bin/flutter' >/dev/null 2>&1; }
build_linux_wsl() {
  mkdir -p "$RELEASE_DIR"
  MSYS_NO_PATHCONV=1 wsl.exe -e bash "$(wsl_path .)/tool/build_linux_wsl.sh" "$(wsl_path .)" "$(wsl_path "$RELEASE_DIR")" "$@"
  PUBLISHED+=("$(name)-linux-x64.tar.gz")
}

build() {
  case "$1" in
    linux) case "$HOST" in MINGW*|MSYS*|CYGWIN*) build_linux_wsl "${@:2}"; return ;; esac
           "$FLUTTER" build linux --release "${DEFINES[@]}" "${@:2}" ;;
    *)     "$FLUTTER" build "$1" --release "${DEFINES[@]}" "${@:2}" ;;
  esac
  publish "$1"
}

default_platforms() {
  case "$HOST" in
    MINGW*|MSYS*|CYGWIN*) if wsl_ready; then echo apk,windows,linux; else echo apk,windows; fi ;;
    Linux)  echo apk,linux ;;
    Darwin) echo apk,macos ;;
    *)      echo apk ;;
  esac
}

release() {  # release <platforms> <version or empty> <allow dirty 0/1> [extra flutter args]
  local platforms="$1" want="$2" dirty="$3"; shift 3
  # the main repo (ele-app-main) holds app/ as a submodule: the release is a commit + tag there
  local root; root="$(git -C .. rev-parse --show-toplevel 2>/dev/null)"     || { echo "error: the folder above app/ is not a git repository" >&2; exit 1; }
  [ "$(git -C "$root" ls-files --stage -- app | cut -d' ' -f1)" = "160000" ]     || { echo "error: app/ is not a submodule of $root" >&2; exit 1; }
  if [ "$dirty" != 1 ] && [ -n "$(git status --porcelain --untracked-files=no -- . ':!pubspec.yaml')" ]; then
    echo "error: app/ has uncommitted changes - commit them first (the release tag must match the build)," >&2
    echo "       or pass --allow-dirty to build anyway (only pubspec.yaml is committed then)" >&2
    exit 1
  fi
  local cur build ver
  cur="$(app_version)"
  build="$(sed -nE 's/^version:[[:space:]]*[^+[:space:]]+\+([0-9]+).*/\1/p' pubspec.yaml | head -1)"
  if [ -n "$want" ]; then
    [[ "$want" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: --version must look like 1.2.3" >&2; exit 1; }
    ver="$want"
  else
    local ma mi pa; IFS=. read -r ma mi pa <<< "$cur"
    ver="$ma.$((mi + 1)).0"
  fi
  if git -C "$root" rev-parse -q --verify "refs/tags/v$ver" >/dev/null; then
    echo "error: v$ver is already released (tag v$ver exists)" >&2; exit 1
  fi
  local full="$ver+$(( ${build:-0} + 1 ))"
  local old_line; old_line="$(grep -E '^version:' pubspec.yaml | head -1)"
  local old_cfg; old_cfg="$(config_version)"
  grep -q '"app_version"' assets/config.json || { echo "error: assets/config.json has no \"app_version\"" >&2; exit 1; }
  sed -i -E "s/^version:.*/version: $full/" pubspec.yaml
  set_config_version "$ver"
  trap 'echo "release failed - pubspec.yaml / config.json version restored, nothing committed" >&2; sed -i -E "s/^version:.*/$old_line/" pubspec.yaml; set_config_version "$old_cfg"' ERR
  echo "release v$ver ($cur -> $full): $platforms"
  local p
  for p in ${platforms//,/ }; do build "$p" "$@"; done
  trap - ERR
  # 1) the version bump in the app repo, 2) the new app pointer in the main repo + tag
  git commit -q -m "v$ver" -- pubspec.yaml assets/config.json
  git -C "$root" commit -q -m "v$ver" -m "ele-app $full: ${PUBLISHED[*]}" -- app
  git -C "$root" tag -a "v$ver" -m "ele-app $full"
  echo "committed + tagged v$ver in $root (files in $RELEASE_DIR: ${PUBLISHED[*]})"
  echo "next: push app/ (git -C app push), then the main repo with the tag (git push --follow-tags),"
  echo "      and attach the files to the GitHub release v$ver"
}

case "${1:-web}" in
  --release)
    shift
    platforms=""; version=""; dirty=0; extra=()
    if [ $# -gt 0 ] && [[ "$1" != --* ]]; then platforms="$1"; shift; fi
    while [ $# -gt 0 ]; do
      case "$1" in
        --version) version="${2:?--version needs a value}"; shift 2 ;;
        --allow-dirty) dirty=1; shift ;;
        *) extra+=("$1"); shift ;;
      esac
    done
    release "${platforms:-$(default_platforms)}" "$version" "$dirty" ${extra[@]+"${extra[@]}"} ;;
  run) shift; "$FLUTTER" run "${DEFINES[@]}" "$@" ;;
  *) target="${1:-web}"; shift || true; build "$target" "$@" ;;
esac
