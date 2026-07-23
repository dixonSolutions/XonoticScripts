#!/usr/bin/env bash
# xonotic-cheats.sh — apply stock engine cheats to YOU in an already-running game
#
# Research summary (Xonotic QuakeC server/cheats.qc + cvars):
#   • god / give all  → per-player commands; require sv_cheats (set before map or restart)
#   • g_use_ammunition 0 → infinite ammo for EVERYONE (server-wide) — we avoid this
#     when other humans are present; use repeated per-player "give all" instead
#   • Weapon refire/cooldown → server balance cvars; no stock per-player "no cooldown"
#     cheat exists. We document that limit instead of applying global fire-rate hacks.
#
# Remote public servers with sv_cheats 0: engine rejects cheats. This script will NOT
# implement memory/packet hacks to bypass that.
#
# Does NOT start or host a game — only uses xonotic-detect-games.sh on a live session.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"
DETECT="${LIB_DIR}/xonotic-detect-games.sh"
# shellcheck source=lib/xonotic-discover.sh
source "${LIB_DIR}/xonotic-discover.sh"

APP_ID="${XONOTIC_FLATPAK_ID:-org.xonotic.Xonotic}"
RCON_PASS="${XONOTIC_RCON_PASSWORD:-xonoticscripts}"
RCON_PY="${LIB_DIR}/xonotic-rcon.py"
SKIP_RCON=0
DO_RELAUNCH=0
ASSUME_YES=0
ACTION="on"                               # on | off | status

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

# Never run as root: sudo makes HOME=/root so detection looks in the wrong profile
# while Xonotic is running as your normal user.
refuse_sudo() {
  if [[ "$(id -u)" -eq 0 ]] || [[ -n "${SUDO_USER:-}" ]]; then
    local real="${SUDO_USER:-}"
    die "Do NOT run this with sudo.

Xonotic runs as your user; sudo makes the script look under /root/ and miss it.
Re-run as yourself (no sudo):
  ./xonotic-cheats.sh
${real:+# detected sudo from: ${real}}"
  fi
}

usage() {
  cat <<INNER
xonotic-cheats.sh — god + all weapons (+ refill) for YOU in a running game

Uses stock Xonotic cheat commands only (sv_cheats / god / give all).
Does not create a match — detects an existing one first.
Do NOT use sudo (breaks detection / wrong profile).

Usage:
  $0 [on|off|status] [--no-rcon] [--relaunch] [-y]

  on       Enable cheats for the local player (default)
  off      Turn god off
  status   Show detection + whether cheats can be applied

Options:
  --no-rcon    Only write cfg files; do not UDP-rcon into the live game
  --relaunch   Quit + relaunch Flatpak Xonotic so autoexec enables RCON
               (terminal-only; then re-enter a match and run on again)
  -y, --yes    Do not ask before --relaunch

How it works (terminal only — no window focus):
  1) Detect running Xonotic / local listen match
  2) Ensure localhost RCON password in autoexec (for this + future sessions)
  3) UDP RCON → stuffto <you> \"exec lan-cheats-on.cfg\"
     (uses scripts/lib/xonotic-rcon.py — not xdotool/ydotool)

First live session: if that process started before RCON bootstrap existed,
UDP RCON cannot work yet. From the terminal:
  ./xonotic-cheats.sh on --relaunch
then re-enter a match and run ./xonotic-cheats.sh on
(or once in console: exec lan-rcon-bootstrap.cfg).

Limits (engine, not this script):
  • Needs sv_cheats (campaign / listen you control / servers that allow cheats)
  • Infinite ammo for ONE player = repeated give all (not g_use_ammunition 0)
  • Unlimited weapon cooldown is NOT available per-player in stock Xonotic
  • Public servers with cheats off: cannot apply (by design)

Env: XONOTIC_RCON_PASSWORD (default: xonoticscripts)

See docs/CHEATS.md
INNER
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    on|off|status) ACTION="$1"; shift ;;
    --no-rcon|--no-inject) SKIP_RCON=1; shift ;;
    --relaunch) DO_RELAUNCH=1; shift ;;
    -y|--yes) ASSUME_YES=1; shift ;;
    -h|--help|help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

refuse_sudo
[[ -x "$DETECT" || -f "$DETECT" ]] || die "missing $DETECT"
command -v python3 >/dev/null 2>&1 || die "python3 required"

detect_json() {
  # Capture a single JSON object (detector may exit 1 when idle — still OK).
  local out=""
  out="$("$DETECT" local --json --timeout "${XONOTIC_DETECT_TIMEOUT:-0.8}" 2>/dev/null)" && true
  if [[ -n "$out" ]]; then
    printf '%s\n' "$out"
    return 0
  fi
  out="$("$DETECT" query 127.0.0.1 --json --timeout "${XONOTIC_DETECT_TIMEOUT:-0.8}" 2>/dev/null)" && true
  printf '%s\n' "$out"
}

classify_session() {
  # Arg: detect JSON string. (Do not pipe into a <<heredoc — that steals stdin.)
  DETECT_JSON="${1-}" python3 - <<'PY'
import json, os, sys
raw = os.environ.get("DETECT_JSON", "").strip()
if not raw:
    print("none")
    raise SystemExit(0)
try:
    d = json.loads(raw)
except Exception:
    print("none")
    raise SystemExit(0)

running = bool(d.get("client_running"))
games = d.get("games") or []
local_games = [
    g for g in games
    if g.get("discovery") == "local-listen"
    or str(g.get("query", "")).startswith("127.0.0.1")
]
humans = 0
for g in local_games:
    for p in g.get("players") or []:
        # ping 0 = bot or listen host; ping 1 is often campaign bots too.
        # Real remote humans are usually ping >= 2.
        if int(p.get("ping") or 0) >= 2:
            humans += 1

if local_games or (running and d.get("listen_ports")):
    print("local_with_humans" if humans > 0 else "local_ok")
elif running:
    print("local_ok")
elif games:
    print("remote_only")
else:
    print("none")
PY
}

write_cheat_cfgs() {
  local data="$1"
  local on_cfg="${data}/lan-cheats-on.cfg"
  local off_cfg="${data}/lan-cheats-off.cfg"

  cat >"$on_cfg" <<'INNER'
// =============================================================================
// lan-cheats-on.cfg — PER-PLAYER stock cheats for the local client only
// Generated by scripts/xonotic-cheats.sh
// -----------------------------------------------------------------------------
// Requires: sv_cheats enabled for this map (set sv_cheats 1 then restart map
// if god/give are ignored).
// Does NOT set g_use_ammunition 0 (that would give infinite ammo to everyone).
// Does NOT change global weapon refire/cooldown (no per-player stock cheat).
// =============================================================================

// Enable cheats for this session if we are allowed to (listen/campaign).
// If the map started with sv_cheats 0, you must restart the map after this.
sv_cheats 1

// Per-player: invulnerability toggle for YOU (the player running this cfg)
god

// Per-player: all weapons + filled ammo for YOU
give all

// Convenience: re-run give all (refill ammo / weapons) without re-toggling god
alias xcheat_refill "give all"
alias xcheat_status "echo [xcheat] god toggled via god; weapons via give all; refill: xcheat_refill"

echo "[xcheat] Applied: sv_cheats 1, god, give all"
echo "[xcheat] Refill ammo/weapons: xcheat_refill"
echo "[xcheat] If nothing happened, restart the map (sv_cheats must be on at map start)"
echo "[xcheat] Unlimited weapon cooldown is NOT available per-player in stock Xonotic"
INNER

  cat >"$off_cfg" <<'INNER'
// lan-cheats-off.cfg — turn off god for the local player
god
echo "[xcheat] god toggled (run again or ensure godmode OFF in console)"
echo "[xcheat] Weapons/ammo keep whatever you already have (drop manually if desired)"
INNER
}

ensure_rcon_autoexec() {
  local data="$1"
  local boot="${data}/lan-rcon-bootstrap.cfg"
  local auto="${data}/autoexec.cfg"
  local marker="lan-rcon-bootstrap.cfg"
  local tmp

  # Order matters: changing rcon_secure clears rcon_password.
  # Only rewrite when content changes so mtime stays meaningful for diagnostics.
  tmp="$(mktemp)"
  cat >"$tmp" <<INNER
// Enable localhost RCON for XonoticScripts terminal automation (no GUI inject)
rcon_secure 0
rcon_password "${RCON_PASS}"
echo "[xcheat] RCON ready (password from XONOTIC_RCON_PASSWORD / default)"
INNER
  if [[ ! -f "$boot" ]] || ! cmp -s "$tmp" "$boot"; then
    mv "$tmp" "$boot"
  else
    rm -f "$tmp"
  fi

  if [[ -f "$auto" ]] && grep -qF "$marker" "$auto" 2>/dev/null; then
    return 0
  fi
  {
    echo ""
    echo "// Added by xonotic-cheats.sh — terminal RCON automation"
    echo "exec ${marker}"
  } >>"$auto"
  info "Patched ${auto} to exec ${marker} on startup"
}

# True when the live xonotic-sdl process started before bootstrap/autoexec existed.
session_predates_rcon_bootstrap() {
  local data="$1"
  local boot="${data}/lan-rcon-bootstrap.cfg"
  local pid="" start_epoch=0 boot_epoch=0

  pid="$(pgrep -n -x xonotic-sdl 2>/dev/null || true)"
  [[ -n "$pid" && -r "/proc/${pid}/stat" ]] || return 1
  # /proc/pid/stat field 22 = starttime (clock ticks since boot) — compare via lstart instead
  start_epoch="$(date -d "$(ps -o lstart= -p "$pid")" +%s 2>/dev/null || echo 0)"
  [[ "$start_epoch" -gt 0 ]] || return 1
  [[ -f "$boot" ]] || return 0
  boot_epoch="$(stat -c %Y "$boot" 2>/dev/null || echo 0)"
  [[ "$start_epoch" -lt "$boot_epoch" ]]
}

explain_rcon_bootstrap_needed() {
  local data="$1"
  local pid="" started="" boot_m=""

  pid="$(pgrep -n -x xonotic-sdl 2>/dev/null || true)"
  if [[ -n "$pid" ]]; then
    started="$(ps -o lstart= -p "$pid" 2>/dev/null | sed 's/^ *//')"
  fi
  if [[ -f "${data}/lan-rcon-bootstrap.cfg" ]]; then
    boot_m="$(stat -c %y "${data}/lan-rcon-bootstrap.cfg" 2>/dev/null | cut -d. -f1)"
  fi

  warn "RCON not active in this live session yet."
  if session_predates_rcon_bootstrap "$data"; then
    info "Why: this Xonotic process started before RCON bootstrap was written."
    [[ -n "$started" ]] && info "  process started:  ${started}"
    [[ -n "$boot_m" ]] && info "  bootstrap written: ${boot_m}"
    info "  (autoexec only runs at game launch — the live engine never saw rcon_password)"
  else
    info "Why: rcon_password is not set in the running engine (UDP RCON stays silent)."
  fi
  info ""
  info "Terminal-only fix (no window focus):"
  info "  ./xonotic-cheats.sh ${ACTION} --relaunch"
  info "  → quits Flatpak Xonotic, relaunches so autoexec enables RCON,"
  info "  → then re-enter a match and run:  ./xonotic-cheats.sh ${ACTION}"
  info ""
  info "Or once in the in-game console:  exec lan-rcon-bootstrap.cfg"
  info "  then re-run:  ./xonotic-cheats.sh ${ACTION}"
}

relaunch_for_rcon() {
  local data="$1"

  ensure_rcon_autoexec "$data"
  write_cheat_cfgs "$data"

  if [[ "$ASSUME_YES" -ne 1 ]]; then
    info "This will QUIT your current Xonotic session and relaunch the Flatpak app"
    info "so autoexec can set rcon_password (required for terminal UDP inject)."
    read -r -p "Continue? [y/N] " ans || true
    case "${ans:-}" in
      y|Y|yes|YES) ;;
      *) die "aborted (relaunch cancelled)" ;;
    esac
  fi

  info "Stopping ${APP_ID}…"
  flatpak kill "$APP_ID" 2>/dev/null || true
  # Flatpak kill is best-effort; also clear leftover sdl if needed
  sleep 0.4
  if pgrep -x xonotic-sdl >/dev/null 2>&1; then
    pkill -x xonotic-sdl 2>/dev/null || true
    sleep 0.6
  fi
  if pgrep -x xonotic-sdl >/dev/null 2>&1; then
    die "Xonotic is still running — quit it manually, then re-run with --relaunch"
  fi

  info "Relaunching Flatpak (autoexec → lan-rcon-bootstrap.cfg)…"
  # Launch detached; user picks campaign / host from the menu.
  flatpak run "$APP_ID" >/dev/null 2>&1 &
  disown || true
  sleep 1.2
  if pgrep -x xonotic-sdl >/dev/null 2>&1; then
    info "Xonotic is starting."
  else
    warn "Did not see xonotic-sdl yet — start the Flatpak app if it did not open."
  fi
  info ""
  info "Next:"
  info "  1) Get back into a campaign or listen match"
  info "  2) Run:  ./xonotic-cheats.sh ${ACTION}"
  info "After that, inject stays pure UDP from the terminal (no relaunch)."
}

# Pick UDP port + local player name from detector JSON
parse_detect_targets() {
  DETECT_JSON="${1-}" python3 - <<'PY'
import json, os, re
d = json.loads(os.environ.get("DETECT_JSON") or "{}")
ports = list(d.get("listen_ports") or [])
# prefer 26000-ish game port
port = 26000
for p in ports:
    if 26000 <= int(p) <= 26050:
        port = int(p)
        break
else:
    if ports:
        port = int(ports[0])

names = []
for g in d.get("games") or []:
    q = str(g.get("query") or "")
    if g.get("discovery") == "local-listen" or q.startswith("127.0.0.1"):
        for pl in g.get("players") or []:
            n = pl.get("name") or ""
            # strip color codes ^xHHH and ^N
            n = re.sub(r"\^x[0-9A-Fa-f]{3}", "", n)
            n = re.sub(r"\^[0-9]", "", n)
            n = n.replace("^7", "").strip()
            if n:
                names.append(n)
print(port)
print("\n".join(names))
PY
}

rcon_cmd() {
  local port="$1" mode="$2" command="$3"
  python3 "$RCON_PY" -s "127.0.0.1:${port}" -p "$RCON_PASS" -t "$mode" --timeout 0.9 \
    "$command" 2>/dev/null
}

# Terminal-only inject: UDP RCON → stuffto <player> "exec <cfg>"
# (stuffto runs the command on that client — required for per-player god/give)
try_rcon_stuff_exec() {
  local cfg_name="$1"
  local port names_raw name mode cmd ok=0

  [[ "$SKIP_RCON" -eq 1 ]] && return 1
  [[ -f "$RCON_PY" ]] || die "missing $RCON_PY"

  port="$(parse_detect_targets "$RAW" | head -1)"
  names_raw="$(parse_detect_targets "$RAW" | tail -n +2)"
  [[ -n "$port" ]] || port=26000

  info "Injecting via UDP RCON on 127.0.0.1:${port} (no window focus)…"

  # Ensure server-side cheats + rcon password if we can talk at all
  for mode in 0 1; do
    if rcon_cmd "$port" "$mode" "rcon_secure 0" >/dev/null 2>&1 \
      || rcon_cmd "$port" "$mode" "status" >/dev/null 2>&1; then
      # If status works, password already accepted for this mode
      rcon_cmd "$port" "$mode" "rcon_secure 0" >/dev/null 2>&1 || true
      rcon_cmd "$port" "$mode" "rcon_password ${RCON_PASS}" >/dev/null 2>&1 || true
      # after secure flip, prefer mode 0
      mode=0
      rcon_cmd "$port" "$mode" "sv_cheats 1" >/dev/null 2>&1 || true

      # Prefer stuffing exec to each known local player name, then numeric slots
      local targets=()
      while IFS= read -r name; do
        [[ -n "$name" ]] && targets+=("$name")
      done <<<"$names_raw"
      targets+=("1" "2" "3" "4" "5" "6" "7" "8")

      for name in "${targets[@]}"; do
        cmd="stuffto ${name} \"exec ${cfg_name}\""
        if out="$(rcon_cmd "$port" "$mode" "$cmd")"; then
          info "RCON ok (mode ${mode}): ${cmd}"
          [[ -n "$out" ]] && info "  server: ${out//$'\n'/ | }"
          ok=1
          # also fire god/give directly via stuffto in case exec is blocked
          rcon_cmd "$port" "$mode" "stuffto ${name} \"god\"" >/dev/null 2>&1 || true
          rcon_cmd "$port" "$mode" "stuffto ${name} \"give all\"" >/dev/null 2>&1 || true
          break
        fi
      done
      [[ "$ok" -eq 1 ]] && return 0
    fi
  done

  return 1
}

# --- main ---

DATA="$(xonotic_user_data_dir)"
[[ -f "${DATA}/config.cfg" ]] || die "No config.cfg in ${DATA}"

# --relaunch can run even if detection is weird (goal: enable RCON via autoexec)
if [[ "$DO_RELAUNCH" -eq 1 ]]; then
  info "=== Xonotic cheat helper (relaunch for RCON) ==="
  relaunch_for_rcon "$DATA"
  exit 0
fi

RAW="$(detect_json)"
CLASS="$(classify_session "$RAW")"

info "=== Xonotic cheat helper ==="
info "Detection class: ${CLASS}"

if [[ "$ACTION" == status ]]; then
  info "Profile: ${DATA}"
  info "client_running / games:"
  if [[ -n "$RAW" ]]; then
    printf '%s\n' "$RAW" | python3 -m json.tool 2>/dev/null | head -80 || printf '%s\n' "$RAW"
  else
    info "  (no detector output)"
  fi
  info ""
  info "Capabilities:"
  info "  god / give all     → yes if sv_cheats (per-player), on a running local session"
  info "  infinite ammo      → per-player refill via give all (not global cvar)"
  info "  no weapon cooldown → NOT available per-player in stock Xonotic"
  if [[ "$CLASS" == none ]]; then
    info "  session            → none detected (start a game first for on/off)"
  elif [[ "$CLASS" == local_with_humans ]]; then
    info "  note: other humans on listen server — will NOT set g_use_ammunition 0"
  fi
  if session_predates_rcon_bootstrap "$DATA"; then
    info "  rcon               → bootstrap on disk, but THIS process started earlier (needs relaunch)"
  elif [[ -f "${DATA}/lan-rcon-bootstrap.cfg" ]]; then
    info "  rcon               → bootstrap present (works after password is live in engine)"
  else
    info "  rcon               → bootstrap not written yet (will be on first on/off)"
  fi
  exit 0
fi

case "$CLASS" in
  none)
    die "No running Xonotic session detected.
Start campaign or a listen/multiplayer game first, then re-run.
(This script never creates a match.)
To enable RCON without a match: ./xonotic-cheats.sh on --relaunch"
    ;;
  remote_only)
    die "Only remote server(s) answered — no local client/listen session.
Cheats only work where YOU can run console commands with sv_cheats.
Join/host locally, or on a server that allows cheats, then re-run."
    ;;
esac

case "$ACTION" in
  off)
    ensure_rcon_autoexec "$DATA"
    write_cheat_cfgs "$DATA"
    info "Wrote ${DATA}/lan-cheats-off.cfg"
    if try_rcon_stuff_exec "lan-cheats-off.cfg"; then
      info "Applied via UDP RCON (god toggle stuffed to your client)."
    else
      explain_rcon_bootstrap_needed "$DATA"
      exit 1
    fi
    exit 0
    ;;
  on)
    ensure_rcon_autoexec "$DATA"
    write_cheat_cfgs "$DATA"
    info "Wrote ${DATA}/lan-cheats-on.cfg"
    if [[ "$CLASS" == local_with_humans ]]; then
      warn "Other players detected — applying ONLY per-player god/give (not global infinite ammo)."
    fi
    info ""
    info "Engine limits: unlimited cooldown is not available per-player in stock Xonotic."
    info ""
    if try_rcon_stuff_exec "lan-cheats-on.cfg"; then
      info "Applied via UDP RCON → stuffto exec lan-cheats-on.cfg"
      info "Refill later: ./xonotic-cheats.sh on   (or in-game: xcheat_refill)"
    else
      explain_rcon_bootstrap_needed "$DATA"
      exit 1
    fi
    exit 0
    ;;
  *)
    die "unknown action: $ACTION"
    ;;
esac
