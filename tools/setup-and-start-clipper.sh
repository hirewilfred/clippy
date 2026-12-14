#!/usr/bin/env bash
# Clippy Club: one-shot setup + start of the live clipper on Windows (WSL Ubuntu).
# - gets/updates the clippy-club code in ~/clippy-club
# - installs ffmpeg + a Python environment with the clipper's packages
# - connects it to the portal (live/.env), never printing the token
# - saves clips to the D drive, starts it now and at every Windows logon
set -euo pipefail
OLD="/mnt/c/Users/Vince Greco/clippy-club-repo"
REPO="$HOME/clippy-club"
step() { echo; echo "== $*"; }

step "1/6 Code"
if [ -d "$REPO/.git" ]; then git -C "$REPO" pull --ff-only; else git clone https://github.com/hirewilfred/clippy-club "$REPO"; fi
CLIP="$REPO/clipper"; echo "Clipper folder: $CLIP"

step "2/6 System tools (may ask for your Ubuntu password)"
need=""; for p in ffmpeg python3-venv git curl; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
if [ -n "$need" ]; then sudo apt-get update -qq && sudo apt-get install -y $need; else echo "ffmpeg, python3-venv: already installed"; fi

step "3/6 Python packages (first time takes a few minutes)"
[ -x "$CLIP/.venv/bin/python" ] || python3 -m venv "$CLIP/.venv"
"$CLIP/.venv/bin/pip" install -q --upgrade pip
"$CLIP/.venv/bin/pip" install -q -r "$CLIP/requirements-live.txt" Pillow
echo "Packages installed."

step "4/6 Portal connection (live/.env)"
ENV="$CLIP/live/.env"
if [ ! -f "$ENV" ] && [ -f "$OLD/clipper/live/.env" ]; then cp "$OLD/clipper/live/.env" "$ENV"; echo "Copied settings from $OLD"; fi
[ -f "$ENV" ] || cp "$CLIP/live/.env.example" "$ENV"
chmod 600 "$ENV"
setkv() { if grep -qE "^\s*$1=" "$ENV"; then sed -i "s|^\s*$1=.*|$1=$2|" "$ENV"; else echo "$1=$2" >> "$ENV"; fi; }
getv() { grep -E "^\s*$1=" "$ENV" | tail -1 | cut -d= -f2- | tr -d "\"' "; }
[ -n "$(getv GCC_DASHBOARD_URL)" ] || setkv GCC_DASHBOARD_URL https://gta-click-club.vercel.app
[ -n "$(getv CLIPPY_DATA)" ] || setkv CLIPPY_DATA /mnt/d/Video_projects/ClippyClub
if [ -z "$(getv GCC_WORKER_TOKEN)" ]; then
  echo "No worker token yet. A new one is being created and copied to your Windows clipboard."
  TOK=$(openssl rand -hex 32); setkv GCC_WORKER_TOKEN "$TOK"
  printf %s "$TOK" | clip.exe; unset TOK
  echo ">>> In Vercel: gta-click-club > Settings > Environment Variables > WORKER_TOKEN > Edit,"
  echo ">>> paste (Ctrl+V) as the new value, Save, then Deployments > ... > Redeploy."
  read -rp ">>> Press Enter once that redeploy is finished... " _
fi
echo "Checking the portal accepts the clipper..."
URL=$(getv GCC_DASHBOARD_URL); CODE=$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(getv GCC_WORKER_TOKEN)" "$URL/api/worker/watchlist" || true)
case "$CODE" in
  200) echo "Portal connection OK." ;;
  401|403) echo "The portal rejected the token (HTTP $CODE). Make sure Vercel's WORKER_TOKEN matches and was redeployed, then run this script again."; exit 1 ;;
  *) echo "Couldn't reach the portal (HTTP $CODE). Check your internet and run again."; exit 1 ;;
esac

step "5/6 D drive"
[ -d /mnt/d ] || { echo "D drive not found at /mnt/d."; exit 1; }
mkdir -p /mnt/d/Video_projects/ClippyClub && echo "Clips folder: D:\\Video_projects\\ClippyClub ($(df -h --output=avail /mnt/d | tail -1 | tr -d ' ') free)"

step "6/6 Start now + at every Windows logon"
pkill -INT -f "live/supervise.py" 2>/dev/null && { echo "Stopping the old clipper..."; sleep 8; } || true
TMP=$(mktemp); curl -fsSL "https://raw.githubusercontent.com/hirewilfred/clippy/tools/clipper-autostart/tools/install-clipper-autostart.sh?v=$(date +%s)" -o "$TMP"
bash "$TMP" "$REPO"; rm -f "$TMP"
echo; echo "Waiting 45 s for it to come up..."; sleep 45
pgrep -af "live/supervise.py" >/dev/null && echo "RUNNING. Click 'Clippy Clipper - Status' on your desktop any time." \
  || { echo "Not running yet. Latest log:"; tail -n 30 /mnt/d/Video_projects/ClippyClub/live/sessions/service.log 2>/dev/null; }
