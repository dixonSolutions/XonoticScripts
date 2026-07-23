# scripts/

| Path | Purpose |
|------|---------|
| [`xonotic-lan.sh`](xonotic-lan.sh) | Flatpak LAN host / join (firewall + reliable connect) |
| [`multiplayer_game_options.sh`](multiplayer_game_options.sh) | Defaults / random / wizard for **game** settings |
| [`lib/xonotic-discover.sh`](lib/xonotic-discover.sh) | Shared map & gametype discovery from the install |

## Typical flow

```bash
# Host: pick settings, open firewall, start listen server
./scripts/xonotic-lan.sh host

# Or non-interactive
./scripts/xonotic-lan.sh host --random
./scripts/xonotic-lan.sh host --wizard

# Friend
./scripts/xonotic-lan.sh join <host-ip>:26000
```

Settings-only:

```bash
./scripts/multiplayer_game_options.sh help
./scripts/multiplayer_game_options.sh wizard --emit
```
