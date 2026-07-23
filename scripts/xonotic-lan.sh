#!/usr/bin/env bash
# xonotic-lan.sh — Flatpak-friendly LAN host/join for Xonotic
# Opens local firewall (ufw/firewalld) and uses reliable Flatpak arg passing.
set -euo pipefail

APP_ID="${XONOTIC_FLATPAK_ID:-org.xonotic.Xonotic}"
PORT="${XONOTIC_PORT:-26000}"
MAP="${XONOTIC_MAP:-stormkeep}"
MODE="${XONOTIC_MODE:-dm}"
NAME="${XONOTIC_NAME:-LAN Duel}"
MAXPLAYERS="${XONOTIC_MAXPLAYERS:-8}"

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

# Flatpak needs "--" so +cvars reach Xonotic (otherwise it just opens the menu).
run_xonotic() {
  exec flatpak run "$APP_ID" -- "$@"
}

xonotic_data_dir() {
  local d
  for d in \
    "${HOME}/.var/app/${APP_ID}/config/xonotic/data" \
    "${HOME}/.var/app/${APP_ID}/data/xonotic/data" \
    "${HOME}/.var/app/${APP_ID}/data/.xonotic/data"
  do
    mkdir -p "$d" 2>/dev/null || true
    [[ -d "$d" ]] && { printf '%s\n' "$d"; return; }
  done
  d="${HOME}/.var/app/${APP_ID}/config/xonotic/data"
  mkdir -p "$d"
  printf '%s\n' "$d"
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

  # Strip accidental prefixes friends sometimes type
  target="${target#+connect}"
  target="${target#connect}"
  target="${target#"${target%%[![:space:]]*}"}"
  target="${target%"${target##*[![:space:]]}"}"

  [[ "$target" == *:* ]] || target="${target}:${PORT}"
  printf '%s\n' "$target"
}

cmd_host() {
  need_flatpak
  open_firewall

  local ip
  ip="$(lan_ip)"

  cat <<INNER

========================================
  Hosting from Flatpak (listen server)
  Join address:  ${ip}:${PORT}
  Map / mode:    ${MAP} / ${MODE}
========================================
Friend runs:
  ./scripts/xonotic-lan.sh join ${ip}:${PORT}

You play IN this same window. Quit the game to stop the server.

INNER

  run_xonotic \
    +sv_public 0 \
    +port "$PORT" \
    +hostname "$NAME" \
    +maxplayers "$MAXPLAYERS" \
    +gametype "$MODE" \
    +map "$MAP"
}

cmd_join() {
  need_flatpak
  open_firewall

  local target data cfg
  target="$(normalize_target "${1:-}")"
  data="$(xonotic_data_dir)"
  cfg="${data}/lan-join.cfg"

  # cfg exec is the most reliable Flatpak join path
  printf 'connect %s\n' "$target" > "$cfg"

  info "Connecting to ${target}"
  info "Wrote ${cfg}"
  info "Launching: flatpak run ${APP_ID} -- +exec lan-join.cfg +connect ${target}"

  run_xonotic +exec lan-join.cfg +connect "$target"
}

usage() {
  cat <<INNER
xonotic-lan.sh — host or join a Flatpak Xonotic LAN game

Usage:
  $0 host                 Open firewall + host LAN game
  $0 join <ip[:port]>     Open firewall + join (reliable Flatpak connect)

Examples:
  ./scripts/xonotic-lan.sh host
  ./scripts/xonotic-lan.sh join 10.177.200.38
  ./scripts/xonotic-lan.sh join 10.177.200.38:26000

Environment:
  XONOTIC_PORT          UDP port (default: 26000)
  XONOTIC_MAP           map name (default: stormkeep)
  XONOTIC_MODE          gametype (default: dm)
  XONOTIC_NAME          hostname shown in browser
  XONOTIC_MAXPLAYERS    max players (default: 8)
  XONOTIC_FLATPAK_ID    Flatpak app id (default: org.xonotic.Xonotic)

See docs/HOSTING.md and docs/TROUBLESHOOTING.md for more help.
INNER
}

case "${1:-}" in
  host) shift; cmd_host "$@" ;;
  join) shift; cmd_join "$@" ;;
  -h|--help|help|"") usage ;;
  *) die "unknown command: $1 (try: host | join | help)" ;;
esac
