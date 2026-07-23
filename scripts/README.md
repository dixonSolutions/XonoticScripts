# scripts/

| Path | Purpose |
|------|---------|
| [`xonotic-lan.sh`](xonotic-lan.sh) | Flatpak LAN host / join (entry point) |
| [`xonotic-cheats.sh`](xonotic-cheats.sh) | Stock per-player cheats on a running game |
| [`lib/multiplayer_game_options.sh`](lib/multiplayer_game_options.sh) | Defaults / random / wizard for **match rules** |
| [`lib/xonotic-discover.sh`](lib/xonotic-discover.sh) | Shared map, gametype, and profile-path discovery |
| [`lib/xonotic-detect-games.sh`](lib/xonotic-detect-games.sh) | Detect games currently running / reachable |

## Typical flow

```bash
# Host: pick match rules, open firewall, start listen server
./scripts/xonotic-lan.sh host

# Or non-interactive
./scripts/xonotic-lan.sh host --random
./scripts/xonotic-lan.sh host --wizard

# Friend
./scripts/xonotic-lan.sh join <host-ip>:26000

# Same machine as host (test only)
./scripts/xonotic-lan.sh join --second-instance 127.0.0.1:26000
```

Match rules / detection:

```bash
./scripts/lib/multiplayer_game_options.sh help
./scripts/lib/multiplayer_game_options.sh wizard --emit
./scripts/lib/xonotic-detect-games.sh
./scripts/lib/xonotic-detect-games.sh lan --json
```

```bash
./scripts/xonotic-cheats.sh on
```
