# XonoticScripts

Small Linux helpers for playing **Xonotic** over a LAN when both players use the **Flatpak** build.

Two main tools:

| Script | Purpose |
|--------|---------|
| `scripts/xonotic-lan.sh` | Host or join a Flatpak LAN game (firewall + reliable `+connect`) |
| `scripts/multiplayer_game_options.sh` | Choose **match rules** only (defaults / random / wizard) — never touch/video/binds |

Maps and gametypes are **discovered** from your Xonotic install (not a hardcoded list).

## Requirements

- Linux
- [Flatpak](https://flatpak.org/) Xonotic: `flatpak install flathub org.xonotic.Xonotic`
- `unzip` (to list maps / modes from `.pk3`)
- `sudo` access to add a firewall rule (ufw and/or firewalld)
- Both players on a network that allows **UDP peer traffic** (same LAN, hotspot, or Tailscale)

## Quick start

```bash
git clone https://github.com/dixonSolutions/XonoticScripts.git
cd XonoticScripts
chmod +x scripts/*.sh
```

**Host:**

```bash
./scripts/xonotic-lan.sh host
# menu: 1 defaults · 2 random · 3 wizard · 4 skip
```

Or skip the menu:

```bash
./scripts/xonotic-lan.sh host --defaults
./scripts/xonotic-lan.sh host --random
./scripts/xonotic-lan.sh host --wizard
```

Note the printed join address (e.g. `10.177.200.38:26000`).

**Friend:**

```bash
./scripts/xonotic-lan.sh join 10.177.200.38:26000
```

Both commands may ask for your sudo password once to run `ufw allow 26000/udp` (or firewalld equivalent).

## Help

```bash
./scripts/xonotic-lan.sh help
./scripts/multiplayer_game_options.sh help
```

More detail:

| Doc | Topic |
|-----|--------|
| [docs/HOSTING.md](docs/HOSTING.md) | Host / join flow, Flatpak quirks |
| [docs/GAME_OPTIONS.md](docs/GAME_OPTIONS.md) | Defaults / random / wizard, env vars |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Connection refused, browser empty, campus Wi‑Fi |

## Layout

```text
XonoticScripts/
├── README.md
├── LICENSE
├── docs/
│   ├── HOSTING.md
│   ├── GAME_OPTIONS.md
│   └── TROUBLESHOOTING.md
└── scripts/
    ├── xonotic-lan.sh
    ├── multiplayer_game_options.sh
    ├── README.md
    └── lib/
        └── xonotic-discover.sh
```

## License

MIT — see [LICENSE](LICENSE).
