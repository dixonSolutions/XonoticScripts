#!/usr/bin/env bash
# multiplayer_game_options.sh — choose Xonotic MATCH RULES only
# (map, mode, bots, frag/time limits, hostname for the listen server).
#
# NEVER touches the user's installed profile: touch controls, binds, input,
# video, audio, HUD, etc. "random" means random match rules — not a random
# client setup.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/xonotic-discover.sh
source "${SCRIPT_DIR}/lib/xonotic-discover.sh"

# --- defaults (game session only) ---
DEFAULT_MAP="${XONOTIC_MAP:-stormkeep}"
DEFAULT_MODE="${XONOTIC_MODE:-dm}"
DEFAULT_BOTS="${XONOTIC_BOTS:-0}"
DEFAULT_SKILL="${XONOTIC_SKILL:-4}"
DEFAULT_MAXPLAYERS="${XONOTIC_MAXPLAYERS:-8}"
DEFAULT_FRAGLIMIT="${XONOTIC_FRAGLIMIT:--1}"   # -1 = map default
DEFAULT_TIMELIMIT="${XONOTIC_TIMELIMIT:--1}"   # minutes; -1 = map default
DEFAULT_NAME="${XONOTIC_NAME:-LAN Duel}"
DEFAULT_SHUFFLE="${XONOTIC_MAPLIST_SHUFFLE:-1}"
DEFAULT_MINPLAYERS="${XONOTIC_MINPLAYERS:-0}"
DEFAULT_BALANCE="${XONOTIC_BALANCE_TEAMS:-1}"

EMIT=0
MODE=""   # defaults | random | wizard

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*" >&2; }  # status on stderr so stdout stays clean for --emit

usage() {
  cat <<INNER
multiplayer_game_options.sh — multiplayer MATCH RULES for Xonotic

Chooses map / mode / bots / limits only.
Does NOT change touch controls, binds, video, or other user settings.
Those always come from your installed Xonotic profile.

Usage:
  $0 [defaults|random|wizard] [--emit]
  $0                        # interactive: pick defaults / random / wizard

Modes:
  defaults   Default match rules (or existing XONOTIC_* env overrides)
  random     Random match rules from discovered maps/modes (not user prefs)
  wizard     Step through map, mode, bots, limits, …

Options:
  --emit     Print export lines on stdout (for eval/source by xonotic-lan.sh)
  -h, help   This help

Examples:
  $0 wizard
  eval "\$($0 random --emit)"
  $0 defaults --emit > /tmp/xonotic-game.env && source /tmp/xonotic-game.env

See docs/GAME_OPTIONS.md
INNER
}

# --- interactive helpers ---

ask_menu() {
  # ask_menu "Prompt" "default_index" "label1" "label2" ...
  # prints selected 1-based index on stdout; status on stderr
  local prompt="$1" def="$2"
  shift 2
  local -a labels=("$@")
  local i choice
  info ""
  info "$prompt"
  for i in "${!labels[@]}"; do
    info "  $((i + 1))) ${labels[$i]}"
  done
  while true; do
    printf 'Choice [%s]: ' "$def" >&2
    read -r choice || choice="$def"
    [[ -z "$choice" ]] && choice="$def"
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#labels[@]} )); then
      printf '%s\n' "$choice"
      return
    fi
    info "Enter a number 1-${#labels[@]}"
  done
}

ask_value() {
  local prompt="$1" def="$2" value
  printf '%s [%s]: ' "$prompt" "$def" >&2
  read -r value || value="$def"
  [[ -z "$value" ]] && value="$def"
  printf '%s\n' "$value"
}

ask_yes_no() {
  local prompt="$1" def="${2:-y}" ans
  printf '%s [%s]: ' "$prompt" "$def" >&2
  read -r ans || ans="$def"
  [[ -z "$ans" ]] && ans="$def"
  [[ "$ans" =~ ^[Yy1] ]]
}

ensure_map_exists() {
  local want="$1" map
  while IFS= read -r map; do
    [[ "$map" == "$want" ]] && return 0
  done < <(xonotic_list_maps)
  return 1
}

apply_defaults() {
  MAP="$DEFAULT_MAP"
  MODE="$DEFAULT_MODE"
  BOTS="$DEFAULT_BOTS"
  SKILL="$DEFAULT_SKILL"
  MAXPLAYERS="$DEFAULT_MAXPLAYERS"
  FRAGLIMIT="$DEFAULT_FRAGLIMIT"
  TIMELIMIT="$DEFAULT_TIMELIMIT"
  NAME="$DEFAULT_NAME"
  SHUFFLE="$DEFAULT_SHUFFLE"
  MINPLAYERS="$DEFAULT_MINPLAYERS"
  BALANCE="$DEFAULT_BALANCE"

  # If default map missing from install, fall back to first discovered
  if ! ensure_map_exists "$MAP" 2>/dev/null; then
    MAP="$(xonotic_list_maps | head -1 || true)"
    [[ -n "$MAP" ]] || die "no maps discovered (is Xonotic / unzip installed?)"
    info "Default map not in install; using discovered map: $MAP"
  fi
}

apply_random() {
  local -a types=() maps=()
  local t

  while IFS= read -r t; do
    [[ -n "$t" ]] && types+=("$t")
  done < <(xonotic_list_gametypes)
  [[ "${#types[@]}" -gt 0 ]] || die "could not discover gametypes"

  MODE="${types[RANDOM % ${#types[@]}]}"

  while IFS= read -r t; do
    [[ -n "$t" ]] && maps+=("$t")
  done < <(xonotic_maps_for_gametype "$MODE")
  [[ "${#maps[@]}" -gt 0 ]] || die "no maps for gametype $MODE"
  MAP="${maps[RANDOM % ${#maps[@]}]}"

  BOTS=$((RANDOM % 5))             # 0–4
  SKILL=$((1 + RANDOM % 8))        # 1–8
  MAXPLAYERS=$((6 + RANDOM % 7))   # 6–12
  case $((RANDOM % 4)) in
    0) FRAGLIMIT=-1 ;;
    1) FRAGLIMIT=15 ;;
    2) FRAGLIMIT=20 ;;
    3) FRAGLIMIT=30 ;;
  esac
  case $((RANDOM % 4)) in
    0) TIMELIMIT=-1 ;;
    1) TIMELIMIT=5 ;;
    2) TIMELIMIT=10 ;;
    3) TIMELIMIT=15 ;;
  esac
  NAME="LAN Random $((RANDOM % 900 + 100))"
  SHUFFLE=1
  MINPLAYERS=0
  BALANCE=1
}

run_wizard() {
  apply_defaults

  info "========================================"
  info " Xonotic match rules"
  info " map / mode / bots / limits only"
  info " Your touch controls & profile stay as installed"
  info "========================================"

  # --- gametype first so map list can be filtered ---
  local -a gts=() labels=() 
  local gt i choice title

  while IFS= read -r gt; do
    [[ -n "$gt" ]] && gts+=("$gt")
  done < <(xonotic_list_gametypes)
  [[ "${#gts[@]}" -gt 0 ]] || die "could not discover gametypes from Xonotic data"

  for gt in "${gts[@]}"; do
    labels+=("$(xonotic_gametype_label "$gt")  ($gt)")
  done

  # Pre-select default mode index if present
  local def_idx=1
  for i in "${!gts[@]}"; do
    if [[ "${gts[$i]}" == "$MODE" ]]; then
      def_idx=$((i + 1))
      break
    fi
  done

  choice="$(ask_menu "Game mode" "$def_idx" "${labels[@]}")"
  MODE="${gts[$((choice - 1))]}"

  # --- map ---
  local -a maps=()
  labels=()
  while IFS= read -r gt; do
    [[ -n "$gt" ]] && maps+=("$gt")
  done < <(xonotic_maps_for_gametype "$MODE")
  [[ "${#maps[@]}" -gt 0 ]] || die "no maps available"

  info ""
  info "Maps supporting $(xonotic_gametype_label "$MODE") ($MODE): ${#maps[@]} found"

  for i in "${!maps[@]}"; do
    title="$(xonotic_mapinfo "${maps[$i]}" title 2>/dev/null || true)"
    [[ -z "$title" ]] && title="${maps[$i]}"
    labels+=("${maps[$i]}  —  ${title}")
  done

  def_idx=1
  for i in "${!maps[@]}"; do
    if [[ "${maps[$i]}" == "$MAP" ]]; then
      def_idx=$((i + 1))
      break
    fi
  done

  # If many maps, offer random / type name / pick from list
  local map_method
  map_method="$(ask_menu "How do you want to pick the map?" "1" \
    "Pick from list" \
    "Type map name" \
    "Random map for this mode")"

  case "$map_method" in
    1)
      choice="$(ask_menu "Map" "$def_idx" "${labels[@]}")"
      MAP="${maps[$((choice - 1))]}"
      ;;
    2)
      MAP="$(ask_value "Map name" "$MAP")"
      ensure_map_exists "$MAP" || info "warning: '$MAP' not in discovered map list (Xonotic may still load it)"
      ;;
    3)
      MAP="${maps[RANDOM % ${#maps[@]}]}"
      info "Random map: $MAP"
      ;;
  esac

  # --- bots ---
  BOTS="$(ask_value "Number of bots (bot_number)" "$BOTS")"
  [[ "$BOTS" =~ ^[0-9]+$ ]] || die "bots must be a number"
  if (( BOTS > 0 )); then
    SKILL="$(ask_value "Bot skill 0–10 (skill)" "$SKILL")"
  fi
  MINPLAYERS="$(ask_value "minplayers (bots fill up to this many players; 0=off)" "$MINPLAYERS")"

  # --- limits / slots ---
  MAXPLAYERS="$(ask_value "Max players (maxplayers)" "$MAXPLAYERS")"
  FRAGLIMIT="$(ask_value "Frag/score limit (-1 map default, 0 unlimited)" "$FRAGLIMIT")"
  TIMELIMIT="$(ask_value "Time limit minutes (-1 map default, 0 unlimited)" "$TIMELIMIT")"
  NAME="$(ask_value "Server display name (hostname)" "$NAME")"

  if ask_yes_no "Shuffle map rotation between matches? (g_maplist_shuffle)" "y"; then
    SHUFFLE=1
  else
    SHUFFLE=0
  fi

  case "$MODE" in
    tdm|ctf|ft|kh|dom|as|ons|tka|tmayhem|ca)
      if ask_yes_no "Auto-balance teams? (g_balance_teams)" "y"; then
        BALANCE=1
      else
        BALANCE=0
      fi
      ;;
    *)
      BALANCE=0
      ;;
  esac
}

print_summary() {
  local map_title
  map_title="$(xonotic_mapinfo "$MAP" title 2>/dev/null || true)"
  [[ -z "$map_title" ]] && map_title="$MAP"

  cat <<INNER >&2

----------------------------------------
 Match rules (user profile untouched)
----------------------------------------
  Mode:        $(xonotic_gametype_label "$MODE") ($MODE)
  Map:         $MAP ($map_title)
  Bots:        $BOTS  (skill $SKILL, minplayers $MINPLAYERS)
  Max players: $MAXPLAYERS
  Frag limit:  $FRAGLIMIT
  Time limit:  $TIMELIMIT
  Hostname:    $NAME
  Shuffle:     $SHUFFLE
  Team bal.:   $BALANCE
----------------------------------------
INNER
}

emit_env() {
  cat <<INNER
export XONOTIC_MAP=$(printf '%q' "$MAP")
export XONOTIC_MODE=$(printf '%q' "$MODE")
export XONOTIC_BOTS=$(printf '%q' "$BOTS")
export XONOTIC_SKILL=$(printf '%q' "$SKILL")
export XONOTIC_MAXPLAYERS=$(printf '%q' "$MAXPLAYERS")
export XONOTIC_FRAGLIMIT=$(printf '%q' "$FRAGLIMIT")
export XONOTIC_TIMELIMIT=$(printf '%q' "$TIMELIMIT")
export XONOTIC_NAME=$(printf '%q' "$NAME")
export XONOTIC_MAPLIST_SHUFFLE=$(printf '%q' "$SHUFFLE")
export XONOTIC_MINPLAYERS=$(printf '%q' "$MINPLAYERS")
export XONOTIC_BALANCE_TEAMS=$(printf '%q' "$BALANCE")
INNER
}

# --- argv ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    defaults|random|wizard) MODE="$1"; shift ;;
    --emit) EMIT=1; shift ;;
    -h|--help|help) usage; exit 0 ;;
    *) die "unknown argument: $1 (try: help)" ;;
  esac
done

if [[ -z "$MODE" ]]; then
  if [[ ! -t 0 ]]; then
    MODE=defaults
  else
    choice="$(ask_menu "Match rules (not touch/video/binds)" "1" \
      "Default match rules" \
      "Random match rules (map/mode/bots/limits only)" \
      "Guided match setup (wizard)")"
    case "$choice" in
      1) MODE=defaults ;;
      2) MODE=random ;;
      3) MODE=wizard ;;
    esac
  fi
fi

case "$MODE" in
  defaults) apply_defaults ;;
  random)   apply_random ;;
  wizard)   run_wizard ;;
  *) die "unknown mode: $MODE" ;;
esac

print_summary

if [[ "$EMIT" -eq 1 ]]; then
  emit_env
else
  info "Tip: re-run with --emit to export settings for xonotic-lan.sh"
  info "  eval \"\$($0 $MODE --emit)\""
fi
