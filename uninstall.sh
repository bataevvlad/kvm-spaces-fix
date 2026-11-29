#!/bin/bash
# Removes kvm-spaces-fix from THIS Mac:  bash uninstall.sh   (from the downloaded folder)
# Hammerspoon itself stays installed (drag it to the Trash if you don't need it).
set -uo pipefail
HS_DIR="$HOME/.hammerspoon"
INIT="$HS_DIR/init.lua"
MARK="-- kvm-spaces-fix (added by install.sh)"
LOG="$HOME/Library/Logs/kvm-spaces-fix-install.log"
exec > >(tee -a "$LOG") 2>&1
echo "=== kvm-spaces-fix uninstall $(date '+%Y-%m-%d %H:%M:%S')"

if [[ -f "$INIT" ]] && grep -qF "$MARK" "$INIT"; then
  cp "$INIT" "$INIT.backup-$(date +%Y%m%d-%H%M%S)"
  # drop the marker line and the two lines install.sh added after it
  awk -v m="$MARK" '$0==m {skip=2; next} skip>0 {skip--; next} {print}' "$INIT" > "$INIT.tmp" && mv "$INIT.tmp" "$INIT"
  echo "Removed kvm-spaces-fix lines from $INIT (backup kept next to it)"
fi
rm -f "$HS_DIR/kvm-spaces-fix.lua" && echo "Removed $HS_DIR/kvm-spaces-fix.lua"

if pgrep -xq Hammerspoon; then
  osascript -e 'quit app "Hammerspoon"' >/dev/null 2>&1
  sleep 2
  open -a Hammerspoon
  echo "Hammerspoon restarted without kvm-spaces-fix"
fi
echo "=== uninstall finished"
