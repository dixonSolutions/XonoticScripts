# scripts/lib/

Shared helpers used by `../xonotic-lan.sh` (and runnable on their own where noted).

| Script | Purpose |
|--------|---------|
| [`multiplayer_game_options.sh`](multiplayer_game_options.sh) | Interactive / defaults / random **match rules** (`--emit` for env export) |
| [`xonotic-discover.sh`](xonotic-discover.sh) | Sourced library: maps, gametypes, user profile data dir |
| [`xonotic-detect-games.sh`](xonotic-detect-games.sh) | Detect local/LAN/queried matches via process + `getstatus` |
| [`xonotic-rcon.py`](xonotic-rcon.py) | Localhost UDP RCON (used by `../xonotic-cheats.sh`) |

```bash
./scripts/lib/multiplayer_game_options.sh wizard
eval "$(./scripts/lib/multiplayer_game_options.sh random --emit)"
./scripts/lib/xonotic-detect-games.sh
./scripts/lib/xonotic-detect-games.sh query 172.20.10.2:26000 --json
./scripts/xonotic-cheats.sh on   # terminal RCON inject, no window focus
```
