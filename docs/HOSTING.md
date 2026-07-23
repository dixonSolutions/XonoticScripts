# Hosting & joining

## What the script does

`scripts/xonotic-lan.sh` is built for **Flatpak** Xonotic (`org.xonotic.Xonotic`).

| Command | Actions |
|---------|---------|
| `host` | Opens UDP port, loads **match rules** into `lan-match.cfg`, starts a listen server using your normal Flatpak profile (touch/binds/video untouched) |
| `join <ip[:port]>` | Opens the firewall port, writes `lan-join.cfg` with **connect only**, launches Flatpak with `--` |

Default port: **UDP 26000**.

## Host

```bash
./scripts/xonotic-lan.sh host
```

Before starting, you get a **game settings** menu (defaults / random / wizard / skip).  
Details: [GAME_OPTIONS.md](GAME_OPTIONS.md).

Non-interactive:

```bash
./scripts/xonotic-lan.sh host --defaults
./scripts/xonotic-lan.sh host --random
./scripts/xonotic-lan.sh host --wizard
```

You should see something like:

```text
Join address:  10.177.200.38:26000
Server listening on address 0.0.0.0:26000
```

Stay in that game window. Closing Xonotic stops the server.

### Optional env overrides

```bash
XONOTIC_MAP=drain XONOTIC_MODE=tdm XONOTIC_BOTS=2 \
  ./scripts/xonotic-lan.sh host --skip
```

| Variable | Default | Meaning |
|----------|---------|---------|
| `XONOTIC_PORT` | `26000` | UDP listen / connect port |
| `XONOTIC_FLATPAK_ID` | `org.xonotic.Xonotic` | Flatpak app id |
| `XONOTIC_MAP` / `MODE` / `BOTS` / … | see [GAME_OPTIONS.md](GAME_OPTIONS.md) | Game session settings |

## Join

```bash
./scripts/xonotic-lan.sh join 10.177.200.38
# or
./scripts/xonotic-lan.sh join 10.177.200.38:26000
```

### Why `--` and a cfg file?

Flatpak often **drops** leading `+cvar` arguments unless they appear after `--`:

```bash
# unreliable
flatpak run org.xonotic.Xonotic +connect 10.0.0.1:26000

# reliable
flatpak run org.xonotic.Xonotic -- +connect 10.0.0.1:26000
```

The script also writes `lan-join.cfg` under the Flatpak data dir with:

```text
connect 10.0.0.1:26000
```

and runs `+exec lan-join.cfg` as a second path into the game.

### Manual join (in-game)

Press `` ` `` (console) and type:

```text
connect 10.177.200.38:26000
```

## Firewall

On `host` and `join`, the script tries:

```bash
sudo ufw allow 26000/udp comment 'Xonotic LAN'
sudo ufw reload
```

and, if firewalld is active:

```bash
sudo firewall-cmd --add-port=26000/udp
```

Xonotic only needs **UDP** (not TCP) on that port.

## Dedicated server note

The Flatpak build typically **does not** ship `xonotic-dedicated`. This script uses a **listen server** (client hosts). For a headless dedicated server, download the official Linux zip from [xonotic.org](https://xonotic.org) instead.
