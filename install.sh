#!/bin/sh
# Installs or updates TinyVoice from the latest GitHub release.
set -eu
REPO=PGHQdev/TinyVoice
URL=${TINYVOICE_URL:-https://github.com/$REPO/releases/latest/download}

fail() { echo "TinyVoice: $1" >&2; exit 1; }

# The rule that macOS uses to decide that two builds are the same app.
identity() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^.*designated => //p'; }

running() {
  LC_ALL=en_US.UTF-8 ps -axo pid=,comm= | while read -r pid path; do
    if [ "$path" = "$1" ]; then echo "$pid"; fi
  done
}

# All work is in a function, so a download that stops halfway runs nothing.
main() {
  [ "$(uname -s)" = Darwin ] || fail "this app runs on macOS only."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "this app needs a Mac with Apple silicon."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || fail "this app needs macOS 13 or later."

  dir=${TINYVOICE_DIR:-/Applications}
  if [ ! -w "$dir" ]; then
    dir=$HOME/Applications
    mkdir -p "$dir"
  fi
  app=$dir/TinyVoice.app

  # The new copy is unpacked next to the old one, so the swap is a rename.
  tmp=$(mktemp -d "$dir/.tinyvoice.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' HUP INT TERM

  echo "Downloading TinyVoice"
  curl -fsSL -o "$tmp/TinyVoice.zip.sha256" "$URL/TinyVoice.zip.sha256" || fail "the download failed."
  curl -fL --progress-bar -o "$tmp/TinyVoice.zip" "$URL/TinyVoice.zip" || fail "the download failed."
  (cd "$tmp" && shasum -a 256 -c TinyVoice.zip.sha256 >/dev/null 2>&1) || fail "the download is damaged. Try again."
  ditto -x -k "$tmp/TinyVoice.zip" "$tmp/new"
  codesign --verify --strict "$tmp/new/TinyVoice.app" 2>/dev/null || fail "the app signature is not valid."

  old_id=$(identity "$app")
  old_pids=$(running "$app/Contents/MacOS/TinyVoice")
  # From here to the end of the swap, a signal must not leave the Mac without the app.
  trap '' HUP INT TERM
  if [ -e "$app" ]; then mv "$app" "$tmp/old"; fi
  if ! mv "$tmp/new/TinyVoice.app" "$app"; then
    if [ -e "$tmp/old" ]; then mv "$tmp/old" "$app"; fi
    fail "could not write to $dir."
  fi

  # Permission records of another signature look allowed but do not work, so clear them.
  if [ "$old_id" != "$(identity "$app")" ]; then
    tccutil reset Accessibility dev.tinyvoice.TinyVoice >/dev/null 2>&1 || true
    tccutil reset Microphone dev.tinyvoice.TinyVoice >/dev/null 2>&1 || true
  fi

  tries=0
  for pid in $old_pids; do
    kill "$pid" 2>/dev/null || true
    while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 50 ]; do
      sleep 0.1
      tries=$((tries + 1))
    done
  done

  open "$app"
  echo "Installed $app"
  echo "Allow Microphone and Accessibility when macOS asks. Then hold Right Option and speak."
}

main
