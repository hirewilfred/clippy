#!/usr/bin/env bash
# Clippy Club: start the live clipper automatically when you log in to Windows (WSL).
# Saves all clips to the D drive (CLIPPY_DATA, default /mnt/d/Video_projects/ClippyClub).
# Run inside your WSL Ubuntu:  bash install-clipper-autostart.sh
# Adds: Windows logon task "Clippy Clipper", desktop shortcuts Status / Stop / Start.
# Undo: Unregister-ScheduledTask -TaskName "Clippy Clipper" (PowerShell), delete the 3 shortcuts.
set -e
mkdir -p ~/.local/bin ~/.config
# 1) Settings (edit ~/.config/clippy-clipper.env later to change them)
# Where is the clipper? Pass the folder as an argument, or let it search WSL home, D: and C:\Users.
find_sup() { find "$@" -maxdepth 7 \( -name node_modules -o -name AppData -o -name .git -o -name '$Recycle.Bin' \) -prune -o \
  -path '*/clipper/live/supervise.py' -print 2>/dev/null | head -1; }
if [ -n "${1:-}" ]; then
  ARG=$1; case "$ARG" in [A-Za-z]:\\*|[A-Za-z]:/*) ARG=$(wslpath "$ARG");; esac
  SUP=$(find_sup "$ARG")
else
  echo "Looking for the clipper (WSL home, then D:, then C:\\Users)..."
  SUP=$(find_sup "$HOME"); [ -z "$SUP" ] && [ -d /mnt/d ] && SUP=$(find_sup /mnt/d)
  [ -z "$SUP" ] && [ -d /mnt/c/Users ] && SUP=$(find_sup /mnt/c/Users)
fi
[ -n "$SUP" ] || { echo "Couldn't find clipper/live/supervise.py. Run again with the folder, e.g.:"; echo '  bash install-clipper-autostart.sh "D:\\path\\to\\clippy-club"'; exit 1; }
CLIP=$(dirname "$(dirname "$SUP")")
echo "Found the clipper at: $CLIP"
[ -x "$CLIP/.venv/bin/python" ] || echo "Note: no $CLIP/.venv yet; it will use system python3 (see clipper/live/README.md to set up)."
[ -f "$CLIP/live/.env" ] || echo "Note: no $CLIP/live/.env yet; the clipper can't report to the portal without GCC_DASHBOARD_URL and GCC_WORKER_TOKEN."
DATA=$(grep -E '^\s*CLIPPY_DATA=' "$CLIP/live/.env" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d "\"' ")
DATA=${DATA:-/mnt/d/Video_projects/ClippyClub}
cat > ~/.config/clippy-clipper.env <<EOF
CLIP="$CLIP"
DATA="$DATA"
DAYS=7
EOF
# 2) The background service: keeps the clipper running, restarts it if it stops
cat > ~/.local/bin/clippy-clipper-service.sh <<'SVC'
#!/usr/bin/env bash
set -u
. ~/.config/clippy-clipper.env
export CLIPPY_DATA="$DATA"
cd "$CLIP" || exit 1
PY="$CLIP/.venv/bin/python"; [ -x "$PY" ] || PY=python3
SLOG="$DATA/live/sessions/service.log"
say() { mkdir -p "$(dirname "$SLOG")" 2>/dev/null; echo "$(date '+%F %T') $*" >> "$SLOG"; }
exec 9>/tmp/clippy-clipper.lock; flock -n 9 || exit 0      # only one service at a time
say "service started"
while true; do
  [ -f "$DATA/STOP" ] && { say "STOP file found; service exiting"; exit 0; }
  if [ ! -d /mnt/d ]; then say "D drive not found; retry in 5 min"; sleep 300; continue; fi
  mkdir -p "$DATA/live/moments" "$DATA/live/sessions"
  if pgrep -f "live/supervise.py" >/dev/null; then sleep 300; continue; fi   # started some other way
  UNTIL=$(date -d "+${DAYS} days" +%Y-%m-%dT%H:%M:%S%:z)
  LOGDIR="$DATA/live/sessions/run-$(date +%Y-%m-%d-%H%M)"; mkdir -p "$LOGDIR"
  say "starting clipper until $UNTIL, log $LOGDIR"
  "$PY" -u live/supervise.py --all --until "$UNTIL" --reporter http --clips --check-min 3 \
    --max-watchers 6 --quota-per-hour 2 --disk-floor-pct 15 --log-dir "$LOGDIR" >> "$LOGDIR/console.log" 2>&1
  say "clipper exited (code $?); restarting in 60 s"
  sleep 60
done
SVC
chmod +x ~/.local/bin/clippy-clipper-service.sh
# 3) Windows side: hidden launcher, logon task, desktop shortcuts
WAPP=$(powershell.exe -NoProfile -Command '$env:APPDATA' | tr -d '\r')\\ClippyClub
WDESK=$(powershell.exe -NoProfile -Command "[Environment]::GetFolderPath('Desktop')" | tr -d '\r')
mkdir -p "$(wslpath "$WAPP")"
printf 'CreateObject("WScript.Shell").Run "wsl.exe -d %s -e bash -lc ""~/.local/bin/clippy-clipper-service.sh""", 0, False\r\n' "$WSL_DISTRO_NAME" > "$(wslpath "$WAPP")/clippy-clipper.vbs"
cat > ~/.local/bin/clippy-clipper-status.sh <<'ST'
#!/usr/bin/env bash
. ~/.config/clippy-clipper.env
echo "Clips folder: $DATA"; echo
pgrep -af "live/supervise.py" || echo "NOT RUNNING"
[ -f "$DATA/STOP" ] && echo "(stopped on purpose: click 'Clippy Clipper - Start' to resume)"
echo; echo "--- service log ---"; tail -n 15 "$DATA/live/sessions/service.log" 2>/dev/null
L=$(ls -t "$DATA"/live/sessions/run-*/console.log 2>/dev/null | head -1)
[ -n "$L" ] && { echo; echo "--- latest run: $L ---"; tail -n 25 "$L"; }
ST
cat > ~/.local/bin/clippy-clipper-stop.sh <<'SP'
#!/usr/bin/env bash
. ~/.config/clippy-clipper.env
touch "$DATA/STOP"; pkill -INT -f "live/supervise.py" && echo "Stopping the clipper..." || echo "It wasn't running."
echo "It stays off (even after a restart) until you click 'Clippy Clipper - Start'."
SP
cat > ~/.local/bin/clippy-clipper-unstop.sh <<'UP'
#!/usr/bin/env bash
. ~/.config/clippy-clipper.env
rm -f "$DATA/STOP"
UP
chmod +x ~/.local/bin/clippy-clipper-status.sh ~/.local/bin/clippy-clipper-stop.sh ~/.local/bin/clippy-clipper-unstop.sh
D=$(wslpath "$WDESK"); W="wsl.exe -d $WSL_DISTRO_NAME -e bash -l"
printf '@echo off\r\ntitle Clippy Clipper - Status\r\n%s -c "~/.local/bin/clippy-clipper-status.sh"\r\npause\r\n' "$W" > "$D/Clippy Clipper - Status.bat"
printf '@echo off\r\ntitle Clippy Clipper - Stop\r\n%s -c "~/.local/bin/clippy-clipper-stop.sh"\r\npause\r\n' "$W" > "$D/Clippy Clipper - Stop.bat"
printf '@echo off\r\ntitle Clippy Clipper - Start\r\n%s -c "~/.local/bin/clippy-clipper-unstop.sh"\r\nwscript.exe "%s\\clippy-clipper.vbs"\r\necho Started. Use Status to check it.\r\ntimeout /t 5\r\n' "$W" "$WAPP" > "$D/Clippy Clipper - Start.bat"
rm -f "$D/Restart Clippy Clipper.bat"
PS="\$a = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('\"' + '$WAPP\\clippy-clipper.vbs' + '\"')
\$t = New-ScheduledTaskTrigger -AtLogOn -User \$env:USERNAME
\$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName 'Clippy Clipper' -Action \$a -Trigger \$t -Settings \$s -Description 'Starts the Clippy Club live clipper in WSL at logon. Clips go to the D drive.' -Force | Out-Null
'Windows task registered: Clippy Clipper (runs at logon)'"
powershell.exe -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64 -w0)" | tr -d '\r'
rm -f "$DATA/STOP"
(cd "$(wslpath "$WAPP")" && wscript.exe clippy-clipper.vbs)
echo; echo "Done. The clipper starts now and every time you log in to Windows."
echo "Clips folder: $DATA"
echo "Desktop: 'Clippy Clipper - Status', '- Stop', '- Start'."
