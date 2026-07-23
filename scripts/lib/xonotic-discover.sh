#!/usr/bin/env bash
# Shared discovery helpers for Flatpak (and zip) Xonotic installs.
# shellcheck shell=bash
# Sourced by other scripts — do not exec.

: "${XONOTIC_FLATPAK_ID:=org.xonotic.Xonotic}"

_xonotic_die() { printf 'error: %s\n' "$*" >&2; return 1; }

# User profile gamedir (where config.cfg lives — NOT the install pk3 dir).
# Flatpak Xonotic uses: ~/.var/app/<id>/.xonotic/data
# Native uses:          ~/.xonotic/data
# Prefer a directory that already contains config.cfg so we never invent a
# fresh empty profile path (that caused "couldn't exec" + first-run UI).
xonotic_user_data_dir() {
  local d
  local -a candidates=(
    "${HOME}/.var/app/${XONOTIC_FLATPAK_ID}/.xonotic/data"
    "${HOME}/.xonotic/data"
  )

  if [[ -n "${XONOTIC_USER_DATA:-}" ]]; then
    mkdir -p "${XONOTIC_USER_DATA}"
    printf '%s\n' "${XONOTIC_USER_DATA}"
    return 0
  fi

  for d in "${candidates[@]}"; do
    if [[ -f "${d}/config.cfg" ]]; then
      printf '%s\n' "$d"
      return 0
    fi
  done

  for d in "${candidates[@]}"; do
    if [[ -d "$d" ]]; then
      printf '%s\n' "$d"
      return 0
    fi
  done

  # Last resort: canonical Flatpak path (only if the app is installed)
  d="${HOME}/.var/app/${XONOTIC_FLATPAK_ID}/.xonotic/data"
  mkdir -p "$d"
  printf '%s\n' "$d"
}

# Locate the installed game data/ directory that contains *.pk3 packs.
xonotic_share_data_dir() {
  local d candidates=()

  if [[ -n "${XONOTIC_SHARE_DATA:-}" && -d "${XONOTIC_SHARE_DATA}" ]]; then
    printf '%s\n' "${XONOTIC_SHARE_DATA}"
    return 0
  fi

  candidates+=(
    "/var/lib/flatpak/app/${XONOTIC_FLATPAK_ID}/x86_64/stable/active/files/share/xonotic/data"
    "${HOME}/.local/share/flatpak/app/${XONOTIC_FLATPAK_ID}/x86_64/stable/active/files/share/xonotic/data"
    "${HOME}/Xonotic/data"
    "${HOME}/Games/Xonotic/data"
    /usr/share/xonotic/data
    /usr/local/share/xonotic/data
  )

  # Prefer whatever commit directory currently holds maps.pk3
  while IFS= read -r d; do
    candidates+=("$d")
  done < <(find "/var/lib/flatpak/app/${XONOTIC_FLATPAK_ID}" \
      "${HOME}/.local/share/flatpak/app/${XONOTIC_FLATPAK_ID}" \
      -type d -path '*/share/xonotic/data' 2>/dev/null | head -20)

  for d in "${candidates[@]}"; do
    [[ -d "$d" ]] || continue
    if compgen -G "$d/xonotic-*-maps.pk3" >/dev/null 2>&1 \
      || compgen -G "$d/*maps*.pk3" >/dev/null 2>&1; then
      printf '%s\n' "$d"
      return 0
    fi
  done

  # Last resort: ask Flatpak where /app/share/xonotic/data is (read-only view)
  if command -v flatpak >/dev/null 2>&1 && flatpak info "$XONOTIC_FLATPAK_ID" >/dev/null 2>&1; then
    d="$(flatpak run --command=sh "$XONOTIC_FLATPAK_ID" -c 'printf %s /app/share/xonotic/data' 2>/dev/null || true)"
    # That path only exists inside the sandbox; resolve host path via active/
    d="/var/lib/flatpak/app/${XONOTIC_FLATPAK_ID}/x86_64/stable/active/files/share/xonotic/data"
    [[ -d "$d" ]] && { printf '%s\n' "$d"; return 0; }
  fi

  return 1
}

xonotic_maps_pk3() {
  local data
  data="$(xonotic_share_data_dir)" || return 1
  local f
  for f in "$data"/xonotic-*-maps.pk3 "$data"/*maps*.pk3; do
    [[ -f "$f" ]] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

xonotic_data_pk3() {
  local data
  data="$(xonotic_share_data_dir)" || return 1
  local f
  for f in "$data"/xonotic-*-data.pk3 "$data"/*data*.pk3; do
    [[ -f "$f" ]] || continue
    [[ "$(basename "$f")" == *maps* ]] && continue
    [[ "$(basename "$f")" == *music* ]] && continue
    [[ "$(basename "$f")" == *font* ]] && continue
    [[ "$(basename "$f")" == *compat* ]] && continue
    printf '%s\n' "$f"
    return 0
  done
  return 1
}

# Print playable map basenames (one per line), skipping engine/private maps.
xonotic_list_maps() {
  local pk3 map
  pk3="$(xonotic_maps_pk3)" || return 1
  command -v unzip >/dev/null 2>&1 || { _xonotic_die "unzip is required to list maps"; return 1; }

  while IFS= read -r map; do
    [[ -z "$map" ]] && continue
    [[ "$map" == _* ]] && continue
    printf '%s\n' "$map"
  done < <(unzip -l "$pk3" 2>/dev/null | awk '/\.bsp$/ {print $NF}' \
    | sed 's|.*/||; s|\.bsp$||' | sort -u)
}

# Gametype shortnames discovered from gamemodes-server.cfg hooks.
xonotic_list_gametypes() {
  local pk3
  pk3="$(xonotic_data_pk3)" || return 1
  command -v unzip >/dev/null 2>&1 || { _xonotic_die "unzip is required to list gametypes"; return 1; }

  unzip -p "$pk3" gamemodes-server.cfg 2>/dev/null \
    | sed -n 's/^alias sv_hook_gamestart_\([a-z0-9][a-z0-9]*\).*/\1/p' \
    | grep -v '^all$' \
    | sort -u
}

# Read maps/<name>.mapinfo fields: title / gametype lines.
# Usage: xonotic_mapinfo <map> title|gametypes|description
xonotic_mapinfo() {
  local map="$1" field="${2:-title}" pk3 info
  pk3="$(xonotic_maps_pk3)" || return 1
  info="$(unzip -p "$pk3" "maps/${map}.mapinfo" 2>/dev/null || true)"
  [[ -n "$info" ]] || return 1

  case "$field" in
    title)
      printf '%s\n' "$info" | awk -F' ' '/^title /{sub(/^title /,""); print; exit}'
      ;;
    description)
      printf '%s\n' "$info" | awk -F' ' '/^description /{sub(/^description /,""); print; exit}'
      ;;
    gametypes)
      printf '%s\n' "$info" | awk '/^gametype /{print $2}' | sort -u
      ;;
    *)
      return 1
      ;;
  esac
}

# Maps that declare support for a gametype (falls back to all maps if none match).
xonotic_maps_for_gametype() {
  local gt="$1" map supported any=0
  local -a all=() matched=()

  while IFS= read -r map; do
    [[ -z "$map" ]] && continue
    all+=("$map")
    supported="$(xonotic_mapinfo "$map" gametypes 2>/dev/null || true)"
    if [[ -z "$supported" ]]; then
      # No mapinfo → allow
      matched+=("$map")
      any=1
      continue
    fi
    if printf '%s\n' "$supported" | grep -qx "$gt"; then
      matched+=("$map")
      any=1
    fi
  done < <(xonotic_list_maps)

  if [[ "$any" -eq 1 ]]; then
    printf '%s\n' "${matched[@]}"
  else
    printf '%s\n' "${all[@]}"
  fi
}

# Soft display label for a gametype shortname (not a hardcoded allow-list of modes —
# unknown codes just get uppercased).
xonotic_gametype_label() {
  local gt="$1"
  case "$gt" in
    dm) printf 'Deathmatch' ;;
    tdm) printf 'Team Deathmatch' ;;
    ctf) printf 'Capture the Flag' ;;
    ca) printf 'Clan Arena' ;;
    ft) printf 'Freeze Tag' ;;
    lms) printf 'Last Man Standing' ;;
    kh) printf 'Key Hunt' ;;
    ka) printf 'Keepaway' ;;
    tka) printf 'Team Keepaway' ;;
    dom) printf 'Domination' ;;
    as) printf 'Assault' ;;
    ons) printf 'Onslaught' ;;
    nb) printf 'Nexball' ;;
    rc) printf 'Race' ;;
    cts) printf 'Race CTS' ;;
    inv) printf 'Invasion' ;;
    duel) printf 'Duel' ;;
    mayhem) printf 'Mayhem' ;;
    tmayhem) printf 'Team Mayhem' ;;
    surv) printf 'Survival' ;;
    *) printf '%s' "$gt" | tr '[:lower:]' '[:upper:]' ;;
  esac
}

pick_random_line() {
  local -a items=()
  local line
  while IFS= read -r line; do
    [[ -n "$line" ]] && items+=("$line")
  done
  [[ "${#items[@]}" -gt 0 ]] || return 1
  printf '%s\n' "${items[RANDOM % ${#items[@]}]}"
}
