# XonoticScripts

Small Linux helpers for playing **Xonotic** over a LAN when both players use the **Flatpak** build.

The main tool is `scripts/xonotic-lan.sh`: one person hosts a listen server, the other joins by IP. The script opens the local firewall (ufw / firewalld) and passes Flatpak arguments correctly so `+connect` actually reaches the game.

## Requirements

- Linux
- [Flatpak](https://flatpak.org/) Xonotic: `flatpak install flathub org.xonotic.Xonotic`
- `sudo` access to add a firewall rule (ufw and/or firewalld)
- Both players on a network that allows **UDP peer traffic** (same LAN, hotspot, or Tailscale)

## Quick start

```bash
git clone https://github.com/dixonSolutions/XonoticScripts.git
cd XonoticScripts
chmod +x scripts/xonotic-lan.sh
```

**Host:**

```bash
./scripts/xonotic-lan.sh host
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
```

More detail:

| Doc | Topic |
|-----|--------|
| [docs/HOSTING.md](docs/HOSTING.md) | Host / join flow, env vars, Flatpak quirks |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Connection refused, browser empty, campus Wi‑Fi |

## Layout

```text
XonoticScripts/
├── README.md
├── LICENSE
├── docs/
│   ├── HOSTING.md
│   └── TROUBLESHOOTING.md
└── scripts/
    └── xonotic-lan.sh
```

## License

MIT — see [LICENSE](LICENSE).
