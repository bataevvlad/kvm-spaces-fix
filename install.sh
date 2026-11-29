#!/bin/bash
# Installs the kvm-spaces-fix Hammerspoon module on THIS Mac (a Mac controlled through
# a software KVM such as Dell DDPM Network KVM). Run it from Terminal:   bash install.sh   (from the downloaded folder)
#
# What it does:
#   1. Installs Hammerspoon if missing (Homebrew if present, otherwise the official
#      GitHub release, signature checked) into /Applications or ~/Applications.
#   2. Copies kvm-spaces-fix.lua to ~/.hammerspoon/ and loads it from init.lua
#      (an existing init.lua is backed up first and kept).
#   3. Starts Hammerspoon and opens the Accessibility settings page.
# Log of this run: ~/Library/Logs/kvm-spaces-fix-install.log

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="$HOME/Library/Logs/kvm-spaces-fix-install.log"
HS_TEAM_ID="VQCYSNZB89"        # Hammerspoon's Apple Developer Team ID
HS_DIR="$HOME/.hammerspoon"
INIT="$HS_DIR/init.lua"
MARK="-- kvm-spaces-fix (added by install.sh)"

exec > >(tee -a "$LOG") 2>&1
echo "=== kvm-spaces-fix install $(date '+%Y-%m-%d %H:%M:%S') on $(scutil --get ComputerName 2>/dev/null), macOS $(sw_vers -productVersion)"

fail() { echo "ERROR: $*"; echo "Nothing else was changed. Attach ~/Library/Logs/kvm-spaces-fix-install.log to check."; exit 1; }

[[ -f "$HERE/kvm-spaces-fix.lua" ]] || fail "kvm-spaces-fix.lua is not next to install.sh ($HERE)"

# --- 1. Hammerspoon ----------------------------------------------------------
find_hs() {
  for p in /Applications/Hammerspoon.app "$HOME/Applications/Hammerspoon.app"; do
    [[ -d "$p" ]] && { echo "$p"; return 0; }
  done
  return 1
}

check_signature() {   # check_signature <app path>
  local team
  codesign --verify --deep --strict "$1" 2>/dev/null || return 1
  team="$(codesign -dv "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  [[ "$team" == "$HS_TEAM_ID" ]]
}

HS_APP="$(find_hs)"
if [[ -n "$HS_APP" ]]; then
  echo "Hammerspoon already installed: $HS_APP"
else
  BREW=""
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew "$HOME/.homebrew/bin/brew"; do [[ -x "$b" ]] && BREW="$b" && break; done
  if [[ -n "$BREW" ]]; then
    echo "Installing Hammerspoon with Homebrew ($BREW)…"
    HOMEBREW_NO_INSTALL_CLEANUP=1 "$BREW" install --cask hammerspoon || echo "Homebrew install failed, trying the GitHub release instead"
    HS_APP="$(find_hs)"
  fi
  if [[ -z "$HS_APP" ]]; then
    echo "Downloading Hammerspoon from the official GitHub release…"
    TMP="$(mktemp -d)"
    URL="$(curl -fsSL https://api.github.com/repos/Hammerspoon/hammerspoon/releases/latest \
           | grep -o '"browser_download_url": *"[^"]*Hammerspoon-[^"]*\.zip"' | head -n 1 | sed 's/.*"\(https[^"]*\)"/\1/')"
    [[ -n "$URL" ]] || fail "could not find the Hammerspoon download on GitHub (no internet or GitHub blocked?)"
    echo "  $URL"
    curl -fL --progress-bar -o "$TMP/hs.zip" "$URL" || fail "download failed"
    ditto -x -k "$TMP/hs.zip" "$TMP/unzipped" || fail "could not unzip the download"
    [[ -d "$TMP/unzipped/Hammerspoon.app" ]] || fail "the download does not contain Hammerspoon.app"
    check_signature "$TMP/unzipped/Hammerspoon.app" || fail "the downloaded app is not signed by Hammerspoon (team $HS_TEAM_ID); not installing it"
    DEST=/Applications
    [[ -w /Applications ]] || DEST="$HOME/Applications"
    mkdir -p "$DEST"
    ditto "$TMP/unzipped/Hammerspoon.app" "$DEST/Hammerspoon.app" || fail "could not copy Hammerspoon to $DEST"
    rm -rf "$TMP"
    HS_APP="$DEST/Hammerspoon.app"
  fi
  echo "Hammerspoon installed: $HS_APP"
fi
check_signature "$HS_APP" && echo "Signature OK (team $HS_TEAM_ID)" || echo "WARNING: could not confirm the Hammerspoon signature"

# --- 2. Module + init.lua ----------------------------------------------------
mkdir -p "$HS_DIR"
cp "$HERE/kvm-spaces-fix.lua" "$HS_DIR/kvm-spaces-fix.lua" || fail "could not copy kvm-spaces-fix.lua to $HS_DIR"
echo "Copied kvm-spaces-fix.lua to $HS_DIR"

if [[ -f "$INIT" ]] && grep -qF "$MARK" "$INIT"; then
  echo "init.lua already loads kvm-spaces-fix"
else
  if [[ -f "$INIT" ]]; then
    cp "$INIT" "$INIT.backup-$(date +%Y%m%d-%H%M%S)"
    echo "Backed up existing init.lua"
  fi
  {
    echo ""
    echo "$MARK"
    echo "hs.autoLaunch(true)                    -- start Hammerspoon at login"
    echo "kvmSpacesFix = require(\"kvm-spaces-fix\")   -- global: keeps it alive"
  } >> "$INIT"
  echo "Added kvm-spaces-fix to $INIT"
fi

# --- 3. Start ----------------------------------------------------------------
if pgrep -xq Hammerspoon; then
  echo "Restarting Hammerspoon to load the new config…"
  osascript -e 'quit app "Hammerspoon"' >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Hammerspoon || break; sleep 1; done
fi
open -a "$HS_APP" || fail "could not start Hammerspoon"
sleep 3
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null

cat <<'EOF'

Done. Last steps (by hand):
  1. In the window that opened (Privacy & Security → Accessibility) switch ON
     "Hammerspoon". If it is not in the list, press + and add it from Applications.
  2. Click the Hammerspoon icon in the menu bar → Reload Config.
  3. Move the shared mouse to this Mac and try ⌃← / ⌃→ (and ⌃1 / ⌃2 if you turned them on).
  4. If something does not work, look at ~/Library/Logs/kvm-spaces-fix.log

Dell DDPM users: right after you grant Accessibility to Hammerspoon, DDPM on this
Mac may drop the KVM connection ("lost accessibility"). Fix: in the same settings
page switch DDPM off and on again, then quit and reopen DDPM.
EOF
echo "=== install finished $(date '+%H:%M:%S')"
