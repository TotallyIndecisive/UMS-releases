#!/usr/bin/env bash
# Update My Spool installer for macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/TotallyIndecisive/UMS-releases/main/install.sh | bash
#
# What it does:
#   1. checks for Node.js 20 or newer (offers to install it with Homebrew),
#   2. downloads the latest release from github.com/TotallyIndecisive/UMS-releases
#      and checks its SHA-256,
#   3. installs it in ~/Library/Application Support/Update My Spool/app,
#   4. creates "Update My Spool" in ~/Applications: click it to start the app in the
#      background (no Terminal window) and open it in your browser.
# Your library and settings live in ~/Library/Application Support/Update My Spool/data
# and are kept when you update or uninstall.
#
# Options (after `bash -s --` when piping from curl):
#   --version 0.16.0   install that version instead of the latest
#   --import <folder>  copy an existing data/ folder (from running it with npm start)
#   --uninstall        remove the app but keep your data
#   --purge            with --uninstall: also delete your data and backups
#   --no-open          don't open the app at the end
#   --zip <file>       install from a local release zip (SHA256SUMS must sit beside it)
set -euo pipefail

REPO="TotallyIndecisive/UMS-releases"
API="${UMS_RELEASES_API:-https://api.github.com}"
RAW="${UMS_RAW_BASE:-https://raw.githubusercontent.com/$REPO/main}"
ROOT="${UMS_INSTALL_ROOT:-$HOME/Library/Application Support/Update My Spool}"
LOGS="${UMS_LOG_DIR:-$HOME/Library/Logs/Update My Spool}"
APPS="${UMS_APPS_DIR:-$HOME/Applications}"
APP="$APPS/Update My Spool.app"
BUNDLE_ID="com.totallyindecisive.updatemyspool"
DEFAULT_PORT=4560

WANT_VERSION="" IMPORT="" UNINSTALL=0 PURGE=0 OPEN=1 LOCAL_ZIP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) WANT_VERSION="${2#v}"; shift 2 ;;
    --import) IMPORT="$2"; shift 2 ;;
    --uninstall) UNINSTALL=1; shift ;;
    --purge) PURGE=1; shift ;;
    --no-open) OPEN=0; shift ;;
    --zip) LOCAL_ZIP="$2"; shift 2 ;;
    -h | --help) sed -n '2,25p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

bold=$'\033[1m' dim=$'\033[2m' red=$'\033[31m' green=$'\033[32m' off=$'\033[0m'
[ -t 1 ] || { bold="" dim="" red="" green="" off=""; }
say() { printf '%s==>%s %s\n' "$bold" "$off" "$*"; }
ok() { printf '%s✓%s %s\n' "$green" "$off" "$*"; }
die() { printf '%sError:%s %s\n' "$red" "$off" "$*" >&2; exit 1; }
# Questions work even when the script is piped from curl (stdin is the script then).
ask() {
  local reply=""
  if [ -r /dev/tty ] && { exec 3</dev/tty; } 2>/dev/null; then
    printf '%s ' "$1" > /dev/tty
    read -r reply <&3 || true
    exec 3<&-
  fi
  printf '%s' "$reply"
}

IS_MAC=0
[ "$(uname -s)" = "Darwin" ] && IS_MAC=1
if [ $IS_MAC = 0 ] && [ -z "${UMS_INSTALL_ROOT:-}" ]; then
  die "This installer is for macOS. On other systems, clone the source and run npm start."
fi

stop_server() {
  local pidfile="$ROOT/run/server.pid"
  [ -f "$pidfile" ] || return 0
  local pid
  pid=$(cat "$pidfile" 2>/dev/null || true)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    say "Stopping the running app…"
    kill -TERM "$pid" 2>/dev/null || true
    for _ in $(seq 1 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
  fi
  rm -f "$pidfile"
}

# ---------------------------------------------------------------- uninstall
if [ $UNINSTALL = 1 ]; then
  stop_server
  rm -rf "$APP" "${ROOT:?}/app" "${ROOT:?}/bin" "${ROOT:?}/run"
  ok "Removed the app."
  if [ $PURGE = 1 ]; then
    answer=$(ask "Delete your library, settings and backups in \"$ROOT\" too? This can't be undone. [y/N]")
    if [[ "$answer" =~ ^[Yy] ]]; then
      rm -rf "$ROOT" "$LOGS"
      ok "Deleted your data."
    else
      echo "Kept your data in $ROOT"
    fi
  else
    echo "Your library and settings are still in $ROOT/data (run with --uninstall --purge to delete them)."
  fi
  exit 0
fi

# ---------------------------------------------------------------- Node.js
find_node() {
  for n in "$(command -v node 2>/dev/null || true)" /opt/homebrew/bin/node /usr/local/bin/node; do
    [ -n "$n" ] && [ -x "$n" ] && { echo "$n"; return 0; }
  done
  return 1
}
node_major() { "$1" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0; }

NODE=$(find_node || true)
if [ -z "$NODE" ] || [ "$(node_major "$NODE")" -lt 20 ]; then
  if [ -n "$NODE" ]; then echo "Node.js $("$NODE" -v) is too old; Update My Spool needs version 20 or newer."
  else echo "Update My Spool needs Node.js (version 20 or newer), which isn't installed."; fi
  BREW=$(command -v brew || ls /opt/homebrew/bin/brew /usr/local/bin/brew 2>/dev/null | head -1 || true)
  [ -n "$BREW" ] || die "Install Node.js from https://nodejs.org (LTS) or install Homebrew first, then run this again."
  answer=$(ask "Install Node.js with Homebrew now? [Y/n]")
  [[ -z "$answer" || "$answer" =~ ^[Yy] ]] || die "Node.js is needed. Run: brew install node"
  "$BREW" install node
  NODE=$(find_node) || die "Node.js still not found after installing."
fi
NPM="$(dirname "$NODE")/npm"
[ -x "$NPM" ] || NPM=$(command -v npm) || die "npm not found next to $NODE."
ok "Node.js $("$NODE" -v) at $NODE"

# ---------------------------------------------------------------- download
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if [ -n "$LOCAL_ZIP" ]; then
  [ -f "$LOCAL_ZIP" ] || die "No such file: $LOCAL_ZIP"
  ZIP_NAME=$(basename "$LOCAL_ZIP")
  VERSION=$(printf '%s' "$ZIP_NAME" | sed -n 's/^update-my-spool-\(.*\)\.zip$/\1/p')
  [ -n "$VERSION" ] || die "Expected a file named update-my-spool-<version>.zip"
  cp "$LOCAL_ZIP" "$TMP/$ZIP_NAME"
  cp "$(dirname "$LOCAL_ZIP")/SHA256SUMS" "$TMP/SHA256SUMS" || die "SHA256SUMS must be next to the zip."
else
  if [ -n "$WANT_VERSION" ]; then URL="$API/repos/$REPO/releases/tags/v$WANT_VERSION"; else URL="$API/repos/$REPO/releases/latest"; fi
  say "Looking up the ${WANT_VERSION:+v$WANT_VERSION }release on GitHub…"
  curl -fsSL -H 'Accept: application/vnd.github+json' "$URL" -o "$TMP/release.json" ||
    die "Couldn't get the release from GitHub ($URL). Check your internet connection${WANT_VERSION:+ and that v$WANT_VERSION exists}."
  INFO=$("$NODE" -e '
    const r = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const a = r.assets || [];
    const z = a.find((x) => /^update-my-spool-.*\.zip$/.test(x.name));
    const s = a.find((x) => x.name === "SHA256SUMS");
    if (!z || !s) process.exit(3);
    console.log([String(r.tag_name).replace(/^v/, ""), z.name, z.browser_download_url, s.browser_download_url].join("\t"));
  ' "$TMP/release.json") || die "The release is missing its zip or SHA256SUMS file."
  IFS=$'\t' read -r VERSION ZIP_NAME ZIP_URL SUMS_URL <<< "$INFO"
  say "Downloading Update My Spool v$VERSION…"
  curl -fSL --progress-bar "$ZIP_URL" -o "$TMP/$ZIP_NAME" || die "Download failed."
  curl -fsSL "$SUMS_URL" -o "$TMP/SHA256SUMS" || die "Couldn't download SHA256SUMS."
fi

WANT_SUM=$(awk -v f="$ZIP_NAME" '{ n = $2; sub(/^\*/, "", n); if (n == f) print $1 }' "$TMP/SHA256SUMS")
if command -v shasum >/dev/null; then GOT_SUM=$(shasum -a 256 "$TMP/$ZIP_NAME" | awk '{print $1}')
else GOT_SUM=$(sha256sum "$TMP/$ZIP_NAME" | awk '{print $1}'); fi
[ -n "$WANT_SUM" ] && [ "$WANT_SUM" = "$GOT_SUM" ] || die "The download doesn't match its checksum. Nothing was installed."
ok "Checksum verified"

# ---------------------------------------------------------------- install the app files
say "Installing v$VERSION…"
mkdir -p "$ROOT/app/versions" "$ROOT/data" "$ROOT/backups" "$ROOT/bin" "$ROOT/run" "$LOGS"
chmod 700 "$ROOT" "$ROOT/data" "$ROOT/backups"
DEST="$ROOT/app/versions/$VERSION"
STAGE="$DEST.partial"
rm -rf "$STAGE" "$TMP/unzipped"
mkdir -p "$TMP/unzipped"
unzip -q "$TMP/$ZIP_NAME" -d "$TMP/unzipped"
TOP=$(find "$TMP/unzipped" -mindepth 1 -maxdepth 1 -type d | head -1)
[ -f "$TOP/server/index.js" ] || die "The zip doesn't contain the app."
mv "$TOP" "$STAGE"

say "Installing libraries (npm ci, about a minute)…"
(cd "$STAGE" && PATH="$(dirname "$NODE"):$PATH" "$NPM" ci --omit=dev --no-audit --no-fund --loglevel=error) ||
  { rm -rf "$STAGE"; die "npm ci failed. Nothing was changed."; }

stop_server
PREV=$(readlink "$ROOT/app/current" 2>/dev/null || true)
rm -rf "$DEST"
mv "$STAGE" "$DEST"
ln -sfn "versions/$VERSION" "$ROOT/app/current"
rm -f "$ROOT/run/failed-version"
if [ -n "$PREV" ] && [ "$(basename "$PREV")" != "$VERSION" ] && [ -d "$ROOT/app/$PREV" ]; then
  ln -sfn "$PREV" "$ROOT/app/previous"
fi
# Keep only the current and previous versions.
PREV_NAME=""
[ -n "$PREV" ] && PREV_NAME=$(basename "$PREV")
for d in "$ROOT/app/versions"/*; do
  n=$(basename "$d")
  if [ "$n" != "$VERSION" ] && [ "$n" != "$PREV_NAME" ]; then rm -rf "$d"; fi
done
ok "App files in $ROOT/app"

# ---------------------------------------------------------------- your data
if [ -z "$IMPORT" ] && [ ! -f "$ROOT/data/db.json" ]; then
  IMPORT=$(ask "Import a library from an earlier copy? Paste its data folder path, or press Enter to start fresh:")
  IMPORT="${IMPORT/#\~/$HOME}"
fi
if [ -n "$IMPORT" ]; then
  [ -f "$IMPORT/db.json" ] || die "No db.json in $IMPORT (point --import at the data folder)."
  if [ -f "$ROOT/data/db.json" ]; then
    echo "Skipped the import: $ROOT/data already has a library."
  else
    for f in db.json settings.json cloud-session.json; do
      [ -f "$IMPORT/$f" ] && cp -p "$IMPORT/$f" "$ROOT/data/$f"
    done
    chmod 600 "$ROOT/data"/*.json 2>/dev/null || true
    ok "Imported your library from $IMPORT"
  fi
fi

if [ ! -f "$ROOT/config.env" ]; then
  cat > "$ROOT/config.env" <<EOF
# Update My Spool settings for the installed app. Restart the app after changing them.
# Most settings are chosen in the app itself (Settings tab).
PORT=$DEFAULT_PORT
# 127.0.0.1 = only this Mac. 0.0.0.0 = also phones and tablets on your Wi-Fi.
HOST=127.0.0.1
EOF
fi

# ---------------------------------------------------------------- background scripts
cat > "$ROOT/bin/run.sh" <<EOF
#!/bin/bash
# Keeps the Update My Spool server running (started by launch.sh, in the background).
# Exit code 75 = the app updated itself: start it again with the new version.
# If a freshly updated version fails straight away, switch back to the previous one.
ROOT="$ROOT"
NODE="$NODE"
EOF
cat >> "$ROOT/bin/run.sh" <<'EOF'
set -a
[ -f "$ROOT/config.env" ] && . "$ROOT/config.env"
set +a
export UMS_INSTALL_ROOT="$ROOT" UMS_DATA_DIR="$ROOT/data"
export PATH="$(dirname "$NODE"):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
mkdir -p "$ROOT/run"
echo $$ > "$ROOT/run/server.pid"
child=""
trap '[ -n "$child" ] && kill -TERM "$child" 2>/dev/null; wait "$child" 2>/dev/null; rm -f "$ROOT/run/server.pid"; exit 0' TERM INT
while true; do
  cd "$ROOT/app/current" || { echo "$(date) app/current is missing"; break; }
  echo "$(date) starting v$("$NODE" -p 'require("./package.json").version')"
  "$NODE" server/index.js &
  child=$!
  wait "$child"
  code=$?
  child=""
  if [ "$code" -eq 75 ]; then continue; fi
  if [ "$code" -ne 0 ] && [ -f "$ROOT/run/just-updated" ] && [ -L "$ROOT/app/previous" ]; then
    bad=$(readlink "$ROOT/app/current")
    good=$(readlink "$ROOT/app/previous")
    echo "$(date) the updated version failed to start (exit $code); going back to $good"
    ln -sfn "$good" "$ROOT/app/current"
    rm -f "$ROOT/run/just-updated" "$ROOT/app/previous"
    # Remember it so the app doesn't offer the same broken version again.
    basename "$bad" > "$ROOT/run/failed-version"
    [ "$bad" != "$good" ] && rm -rf "$ROOT/app/$bad"
    continue
  fi
  echo "$(date) stopped (exit $code)"
  break
done
rm -f "$ROOT/run/server.pid"
EOF

cat > "$ROOT/bin/launch.sh" <<EOF
#!/bin/bash
# Run when you open "Update My Spool": starts the server in the background if it
# isn't running yet, then opens the app in your browser.
ROOT="$ROOT"
LOGS="$LOGS"
EOF
cat >> "$ROOT/bin/launch.sh" <<'EOF'
set -a
[ -f "$ROOT/config.env" ] && . "$ROOT/config.env"
set +a
PORT="${PORT:-4560}"
health() { /usr/bin/curl -fsS -m 2 "http://127.0.0.1:$PORT/api/health" 2>/dev/null | grep -q '"app":"update-my-spool"'; }
if ! health; then
  mkdir -p "$LOGS"
  # Keep the log small: start a new one past 5 MB.
  if [ -f "$LOGS/server.log" ] && [ "$(wc -c < "$LOGS/server.log")" -gt 5000000 ]; then mv -f "$LOGS/server.log" "$LOGS/server.old.log"; fi
  nohup "$ROOT/bin/run.sh" >> "$LOGS/server.log" 2>&1 < /dev/null &
  for _ in $(seq 1 120); do health && break; sleep 0.25; done
fi
if health; then
  [ "${UMS_NO_BROWSER:-}" = 1 ] || open "http://localhost:$PORT"
else
  msg="Details are in ~/Library/Logs/Update My Spool/server.log"
  grep -q "already in use" "$LOGS/server.log" 2>/dev/null && msg="Port $PORT is used by another app. Change PORT in ~/Library/Application Support/Update My Spool/config.env."
  /usr/bin/osascript -e "display alert \"Update My Spool couldn't start\" message \"$msg\"" >/dev/null 2>&1 || echo "Couldn't start: $msg" >&2
  exit 1
fi
EOF
chmod 755 "$ROOT/bin/run.sh" "$ROOT/bin/launch.sh"

# ---------------------------------------------------------------- the clickable app (macOS)
if [ $IS_MAC = 1 ]; then
  say "Creating $APP…"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Update My Spool</string>
  <key>CFBundleDisplayName</key><string>Update My Spool</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>UpdateMySpool</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Update My Spool connects to your Bambu Lab printer on your Wi-Fi to read its status and load or unload filament.</string>
</dict>
</plist>
EOF
  # A tiny compiled launcher when the Xcode command line tools are there (Homebrew
  # installs them), so macOS sees a real app for the Local Network permission.
  # Otherwise a shell script does the same job.
  EXE="$APP/Contents/MacOS/UpdateMySpool"
  if xcode-select -p >/dev/null 2>&1 && command -v cc >/dev/null; then
    LAUNCH_C=$(printf '%s' "$ROOT/bin/launch.sh" | sed 's/\\/\\\\/g; s/"/\\"/g')
    cat > "$TMP/launcher.c" <<EOF
#include <spawn.h>
#include <sys/wait.h>
extern char **environ;
int main(void) {
  char *argv[] = { "/bin/bash", "$LAUNCH_C", 0 };
  pid_t pid;
  int status = 1;
  if (posix_spawn(&pid, "/bin/bash", 0, 0, argv, environ) != 0) return 1;
  waitpid(pid, &status, 0);
  return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}
EOF
    cc -O2 -o "$EXE" "$TMP/launcher.c" 2>/dev/null || EXE_FALLBACK=1
  else
    EXE_FALLBACK=1
  fi
  if [ "${EXE_FALLBACK:-0}" = 1 ]; then
    printf '#!/bin/bash\nexec /bin/bash "%s"\n' "$ROOT/bin/launch.sh" > "$EXE"
  fi
  chmod 755 "$EXE"

  # App icon (optional): built from icon.png in the UMS-releases repo.
  if curl -fsSL -m 20 "$RAW/assets/icon.png" -o "$TMP/icon.png" 2>/dev/null; then
    ICONSET="$TMP/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
      sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1 || true
      sips -z $((s * 2)) $((s * 2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null 2>&1 || true
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
  fi

  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
  # Make Finder, Launchpad and Spotlight notice the new app straight away.
  touch "$APP"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" >/dev/null 2>&1 || true
  ok "Created $APP"
fi

echo
printf '%sUpdate My Spool v%s is installed.%s\n' "$bold" "$VERSION" "$off"
if [ $IS_MAC = 1 ]; then
  echo "Open it any time from ${bold}Applications${off} (your home folder's Applications), Launchpad or Spotlight."
  echo "It runs in the background and opens in your browser at http://localhost:$(sed -n 's/^PORT=//p' "$ROOT/config.env" | head -1)"
  echo "${dim}Data: $ROOT/data   Logs: $LOGS${off}"
  if [ $OPEN = 1 ]; then
    say "Opening Update My Spool…"
    open "$APP"
  fi
else
  echo "Start it with: \"$ROOT/bin/launch.sh\""
fi
