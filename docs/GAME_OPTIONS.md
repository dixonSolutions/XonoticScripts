# Multiplayer match options

**Match rules only** (map, mode, bots, frag/time limits, listen hostname).

## User profile is sacred

Your installed Xonotic profile is always used as-is:

- touch controls  
- binds / input  
- video / audio / HUD  
- other client prefs in `config.cfg`

`random` means **random match rules**, not a random client setup.  
`xonotic-lan.sh` never launches with `-sessionid` or `-nohome` (those would ignore your profile). Match rules are applied with a one-shot `lan-match.cfg` via `+exec` after your normal config loads.

### Profile path (important)

Flatpak Xonotic keeps your real profile at:

```text
~/.var/app/org.xonotic.Xonotic/.xonotic/data/   ← config.cfg lives here
```

Scripts write `lan-match.cfg` / `lan-join.cfg` **into that same directory** (detected by finding `config.cfg`).  
If the cfg is written elsewhere, the game logs `couldn't exec lan-match.cfg` and you only get the menu / first-run prompts — your real setup is still on disk, it just wasn’t used for the exec file.

Override with `XONOTIC_USER_DATA=/path/to/data` if needed.

## Scripts

| Script | Role |
|--------|------|
| [`scripts/lib/multiplayer_game_options.sh`](../scripts/lib/multiplayer_game_options.sh) | Defaults / random / guided wizard |
| [`scripts/xonotic-lan.sh`](../scripts/xonotic-lan.sh) | Asks for settings mode, then hosts |
| [`scripts/lib/xonotic-discover.sh`](../scripts/lib/xonotic-discover.sh) | Discovers maps & gametypes from the install |

## Modes

| Mode | Behaviour |
|------|-----------|
| `defaults` | Project defaults (or existing `XONOTIC_*` env) |
| `random` | Random **match rules** only: mode from discovered gametypes, map filtered by `.mapinfo`, bots/limits rolled — never user prefs |
| `wizard` | Interactive prompts |
| `skip` | (host only) keep current env / built-ins |

## Usage

Standalone:

```bash
./scripts/lib/multiplayer_game_options.sh              # pick mode interactively
./scripts/lib/multiplayer_game_options.sh wizard
./scripts/lib/multiplayer_game_options.sh random --emit
eval "$(./scripts/lib/multiplayer_game_options.sh defaults --emit)"
```

Via host:

```bash
./scripts/xonotic-lan.sh host              # menu: defaults / random / wizard / skip
./scripts/xonotic-lan.sh host --defaults
./scripts/xonotic-lan.sh host --random
./scripts/xonotic-lan.sh host --wizard
./scripts/xonotic-lan.sh host --skip       # use env already set
```

## Discovery (not hardcoded lists)

- **Maps** — read `.bsp` entries from the installed `xonotic-*-maps.pk3` (Flatpak `share/xonotic/data`). Private maps (`_*`) are skipped.
- **Map titles / supported modes** — parsed from each `maps/<name>.mapinfo` inside that pk3.
- **Gametypes** — parsed from `alias sv_hook_gamestart_*` in `gamemodes-server.cfg` inside `xonotic-*-data.pk3`.

Requires `unzip` on `PATH`. Override data location with `XONOTIC_SHARE_DATA` if needed.

## Exported variables

| Variable | Xonotic cvar | Notes |
|----------|--------------|-------|
| `XONOTIC_MAP` | `map` | Starting map |
| `XONOTIC_MODE` | `gametype` | Shortname (`dm`, `tdm`, …) |
| `XONOTIC_BOTS` | `bot_number` | Fixed bot count |
| `XONOTIC_SKILL` | `skill` | Bot skill 0–10 |
| `XONOTIC_MINPLAYERS` | `minplayers` | Fill with bots up to N (0=off) |
| `XONOTIC_MAXPLAYERS` | `maxplayers` | Slot cap |
| `XONOTIC_FRAGLIMIT` | `fraglimit_override` | `-1` map default, `0` unlimited |
| `XONOTIC_TIMELIMIT` | `timelimit_override` | Minutes; `-1` / `0` as above |
| `XONOTIC_NAME` | `hostname` | Server browser name |
| `XONOTIC_MAPLIST_SHUFFLE` | `g_maplist_shuffle` | `0` / `1` |
| `XONOTIC_BALANCE_TEAMS` | `g_balance_teams` | Team modes |

## Defaults

| Setting | Default |
|---------|---------|
| Map | `stormkeep` (else first discovered map) |
| Mode | `dm` |
| Bots | `0` |
| Skill | `4` |
| Max players | `8` |
| Frag / time | `-1` (map default) |
| Hostname | `LAN Duel` |
