#!/usr/bin/env bash
# xonotic-lan.sh — Flatpak-friendly LAN host/join for Xonotic
# Opens local firewall (ufw/firewalld) and uses reliable Flatpak arg passing.
# Host flow can load match rules via lib/multiplayer_game_options.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OPTIONS_SCRIPT="${SCRIPT_DIR}/lib/multiplayer_game_options.sh"
# shellcheck source=lib/xonotic-discover.sh
source "${SCRIPT_DIR}/lib/xonotic-discover.sh"

APP_ID="${XONOTIC_FLATPAK_ID:-org.xonotic.Xonotic}"
PORT="${XONOTIC_PORT:-26000}"

# Game settings (overridden by options script / env)
MAP="${XONOTIC_MAP:-stormkeep}"
MODE="${XONOTIC_MODE:-dm}"
NAME="${XONOTIC_NAME:-LAN Duel}"
MAXPLAYERS="${XONOTIC_MAXPLAYERS:-8}"
BOTS="${XONOTIC_BOTS:-0}"
SKILL="${XONOTIC_SKILL:-4}"
FRAGLIMIT="${XONOTIC_FRAGLIMIT:--1}"
TIMELIMIT="${XONOTIC_TIMELIMIT:--1}"
SHUFFLE="${XONOTIC_MAPLIST_SHUFFLE:-1}"
MINPLAYERS="${XONOTIC_MINPLAYERS:-0}"
BALANCE="${XONOTIC_BALANCE_TEAMS:-1}"

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }

need_flatpak() {
  command -v flatpak >/dev/null 2>&1 || die "flatpak not found"
  flatpak info "$APP_ID" >/dev/null 2>&1 || die "Flatpak app not installed: $APP_ID
Install with: flatpak install flathub $APP_ID"
}

lan_ip() {
  local ip
  ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)"
  [[ -z "${ip:-}" ]] && ip="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
  [[ -n "${ip:-}" ]] || die "could not detect LAN IP"
  printf '%s\n' "$ip"
}

# Flatpak needs "--" so args reach Xonotic (otherwise it just opens the menu).
# Default: no -sessionid — use the user's real installed profile (touch/binds/video).
# Same-machine join must pass -sessionid (see cmd_join --second-instance).
run_xonotic() {
  exec flatpak run "$APP_ID" -- "$@"
}

xonotic_data_dir() {
  # Must be the real profile gamedir (config.cfg). Wrong guesses made Flatpak
  # miss lan-match.cfg and look like a brand-new install.
  xonotic_user_data_dir
}

open_firewall() {
  local opened=0

  if command -v ufw >/dev/null 2>&1; then
    info "Opening UDP ${PORT} via ufw (may ask for sudo password)..."
    if sudo ufw allow "${PORT}/udp" comment 'Xonotic LAN' \
      && sudo ufw reload; then
      info "ufw: allowed ${PORT}/udp"
      sudo ufw status | grep -E "${PORT}|Status" || true
      opened=1
    else
      info "warning: ufw rule failed (continuing anyway)"
    fi
  fi

  if command -v firewall-cmd >/dev/null 2>&1 && sudo firewall-cmd --state >/dev/null 2>&1; then
    info "Opening UDP ${PORT} via firewalld..."
    if sudo firewall-cmd --add-port="${PORT}/udp"; then
      sudo firewall-cmd --runtime-to-permanent >/dev/null 2>&1 || true
      info "firewalld: allowed ${PORT}/udp"
      opened=1
    fi
  fi

  if [[ "$opened" -eq 0 ]]; then
    info "note: no ufw/firewalld change applied (open ${PORT}/udp manually if join fails)"
  fi
}

normalize_target() {
  local target="${1:-}"
  [[ -n "$target" ]] || die "usage: $0 join <ip[:port]>"

  target="${target#+connect}"
  target="${target#connect}"
  target="${target#"${target%%[![:space:]]*}"}"
  target="${target%"${target##*[![:space:]]}"}"

  [[ "$target" == *:* ]] || target="${target}:${PORT}"
  printf '%s\n' "$target"
}

load_game_settings_from_options() {
  local opt_mode="${1:-}"
  local emitted

  [[ -x "$OPTIONS_SCRIPT" || -f "$OPTIONS_SCRIPT" ]] \
    || die "missing $OPTIONS_SCRIPT"

  if [[ -z "$opt_mode" ]]; then
    if [[ -t 0 ]]; then
      local choice
      printf '\n'
      printf 'Match rules before host (does NOT change touch/video/binds):\n'
      printf '  1) Default match rules\n'
      printf '  2) Random match rules (map/mode/bots/limits only)\n'
      printf '  3) Guided match setup (wizard)\n'
      printf '  4) Skip (keep current XONOTIC_* match env)\n'
      printf 'Choice [1]: '
      read -r choice || choice=1
      [[ -z "$choice" ]] && choice=1
      case "$choice" in
        1) opt_mode=defaults ;;
        2) opt_mode=random ;;
        3) opt_mode=wizard ;;
        4) info "Keeping existing match-rule env."; return 0 ;;
        *) die "invalid choice: $choice" ;;
      esac
    else
      opt_mode=defaults
    fi
  fi

  case "$opt_mode" in
    defaults|random|wizard) ;;
    skip) info "Keeping existing match-rule env."; return 0 ;;
    *) die "unknown settings mode: $opt_mode (defaults|random|wizard|skip)" ;;
  esac

  info "Loading match rules ($opt_mode) — user profile left alone..."
  emitted="$("$OPTIONS_SCRIPT" "$opt_mode" --emit)" || die "game options failed"
  eval "$emitted"

  MAP="${XONOTIC_MAP}"
  MODE="${XONOTIC_MODE}"
  NAME="${XONOTIC_NAME}"
  MAXPLAYERS="${XONOTIC_MAXPLAYERS}"
  BOTS="${XONOTIC_BOTS}"
  SKILL="${XONOTIC_SKILL}"
  FRAGLIMIT="${XONOTIC_FRAGLIMIT}"
  TIMELIMIT="${XONOTIC_TIMELIMIT}"
  SHUFFLE="${XONOTIC_MAPLIST_SHUFFLE}"
  MINPLAYERS="${XONOTIC_MINPLAYERS}"
  BALANCE="${XONOTIC_BALANCE_TEAMS}"
}

# Write match-only cfg. Never touch/client/video/bind cvars.
# Applied with +exec AFTER the user's config.cfg has loaded.
write_match_cfg() {
  local cfg="$1"
  # Quote hostname safely for the cfg language (escape " and \)
  local host_q="${NAME//\\/\\\\}"
  host_q="${host_q//\"/\\\"}"

  cat > "$cfg" <<INNER
// =============================================================================
// lan-match.cfg — MATCH RULES ONLY (generated by xonotic-lan.sh)
// -----------------------------------------------------------------------------
// This file intentionally sets ONLY multiplayer match / listen-server rules.
// It does NOT change user profile settings such as:
//   touch controls, binds, input, video, audio, HUD, player name cosmetics, …
// Those come from your normal Xonotic config (config.cfg) and stay yours.
// =============================================================================

sv_public 0
port ${PORT}
hostname "${host_q}"
maxplayers ${MAXPLAYERS}
gametype ${MODE}
bot_number ${BOTS}
skill ${SKILL}
minplayers ${MINPLAYERS}
fraglimit_override ${FRAGLIMIT}
timelimit_override ${TIMELIMIT}
g_maplist_shuffle ${SHUFFLE}
g_balance_teams ${BALANCE}

// Localhost RCON for terminal cheats helper (xonotic-cheats.sh) — not a profile/UI change
exec lan-rcon-bootstrap.cfg

// Start the match last (after rules above)
map ${MAP}
INNER
}

cmd_host() {
  local settings_mode=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --defaults) settings_mode=defaults; shift ;;
      --random)   settings_mode=random; shift ;;
      --wizard)   settings_mode=wizard; shift ;;
      --skip-settings|--skip) settings_mode=skip; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown host option: $1" ;;
    esac
  done

  need_flatpak
  load_game_settings_from_options "$settings_mode"
  open_firewall

  local ip
  ip="$(lan_ip)"

  local data cfg
  data="$(xonotic_data_dir)"
  cfg="${data}/lan-match.cfg"

  if [[ ! -f "${data}/config.cfg" ]]; then
    die "No config.cfg in ${data}
Refusing to host against an empty/unknown profile.
Set XONOTIC_USER_DATA to your real gamedir if needed."
  fi

  write_match_cfg "$cfg"
  [[ -f "$cfg" ]] || die "failed to write $cfg"

  # Ensure RCON bootstrap exists for lan-match.cfg's "exec lan-rcon-bootstrap.cfg"
  # (same password default as xonotic-cheats.sh; only creates if missing).
  local boot="${data}/lan-rcon-bootstrap.cfg"
  if [[ ! -f "$boot" ]]; then
    local rcon_pass="${XONOTIC_RCON_PASSWORD:-xonoticscripts}"
    cat >"$boot" <<INNER
// Enable localhost RCON for XonoticScripts terminal automation (no GUI inject)
rcon_secure 0
rcon_password "${rcon_pass}"
echo "[xcheat] RCON ready (password from XONOTIC_RCON_PASSWORD / default)"
INNER
    info "Wrote ${boot} (for terminal cheats / RCON)"
  fi

  info "Using profile: ${data}"
  info "Wrote match rules: ${cfg}"

  cat <<INNER

========================================
  Hosting from Flatpak (listen server)
  Join address:  ${ip}:${PORT}
  Mode / map:    ${MODE} / ${MAP}
  Bots / skill:  ${BOTS} / ${SKILL}
  Limits:        frag ${FRAGLIMIT}, time ${TIMELIMIT}
  Profile:       ${data}
========================================
Friend runs:
  ./scripts/xonotic-lan.sh join ${ip}:${PORT}

Your installed profile is used as-is (touch controls, binds, video, …).
Only match rules were written to lan-match.cfg for this session.
You play IN this same window. Quit the game to stop the server.

INNER

  # +exec runs after config.cfg — overlays match rules without replacing the profile.
  run_xonotic +exec lan-match.cfg
}

cmd_join() {
  local second=0
  local target=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --second-instance|--local|-2)
        second=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        target="$1"
        shift
        ;;
    esac
  done

  need_flatpak
  open_firewall
  target="$(normalize_target "$target")"

  if [[ "$second" -eq 1 ]]; then
    # Host already holds the default session lock. A second client on the same
    # machine needs its own -sessionid. That uses a separate config dir — fine
    # for a connectivity test; friends on another PC should NOT use this flag.
    info "Second instance on this machine (−sessionid lanjoin)"
    info "Connecting to ${target}"
    info "Note: this joiner uses a temporary session profile (not your touch setup)."
    run_xonotic -sessionid lanjoin +connect "$target"
  fi

  local data cfg
  data="$(xonotic_data_dir)"
  cfg="${data}/lan-join.cfg"

  if [[ ! -f "${data}/config.cfg" ]]; then
    die "No config.cfg in ${data}
Refusing to join with an empty/unknown profile.
Set XONOTIC_USER_DATA to your real gamedir if needed."
  fi

  # Join cfg: connect only. No match/user cvars.
  cat > "$cfg" <<INNER
// lan-join.cfg — connect only (generated by xonotic-lan.sh)
// Does not change touch controls, binds, video, or other user settings.
connect ${target}
INNER
  [[ -f "$cfg" ]] || die "failed to write $cfg"

  info "Using profile: ${data}"
  info "Connecting to ${target}"
  info "Wrote ${cfg} (connect only — user profile untouched)"

  run_xonotic +exec lan-join.cfg +connect "$target"
}

usage() {
  cat <<INNER
xonotic-lan.sh — host or join a Flatpak Xonotic LAN game

Usage:
  $0 host [--defaults|--random|--wizard|--skip]
  $0 join <ip[:port]>
  $0 join --second-instance <ip[:port]>   # same machine as host (test only)
  $0 help

Host match-rule options (via lib/multiplayer_game_options.sh):
  --defaults   Default match rules (no prompts)
  --random     Random map/mode/bots/limits ONLY (not user prefs)
  --wizard     Guided match setup
  --skip       Keep current XONOTIC_* match env
  (no flag)    Interactive menu if stdin is a TTY

User profile (touch controls, binds, video, audio, HUD) always comes from
your installed Xonotic config. These scripts never randomize or reset that.

Examples:
  ./scripts/xonotic-lan.sh host
  ./scripts/xonotic-lan.sh host --wizard
  ./scripts/xonotic-lan.sh host --random
  ./scripts/xonotic-lan.sh join 10.177.200.38:26000

  # Same laptop as the host (session lock workaround):
  ./scripts/xonotic-lan.sh join --second-instance 127.0.0.1:26000

  # Standalone settings, then host with those env vars:
  eval "\$(./scripts/lib/multiplayer_game_options.sh wizard --emit)"
  ./scripts/xonotic-lan.sh host --skip

Network:
  XONOTIC_PORT              UDP port (default: 26000)
  XONOTIC_FLATPAK_ID        Flatpak app id

Game (see docs/GAME_OPTIONS.md):
  XONOTIC_MAP XONOTIC_MODE XONOTIC_BOTS XONOTIC_SKILL
  XONOTIC_MAXPLAYERS XONOTIC_FRAGLIMIT XONOTIC_TIMELIMIT
  XONOTIC_NAME XONOTIC_MAPLIST_SHUFFLE XONOTIC_MINPLAYERS
  XONOTIC_BALANCE_TEAMS

See also: docs/HOSTING.md, docs/TROUBLESHOOTING.md
INNER
}

case "${1:-}" in
  host) shift; cmd_host "$@" ;;
  join) shift; cmd_join "$@" ;;
  -h|--help|help|"") usage ;;
  *) die "unknown command: $1 (try: host | join | help)" ;;
esac
