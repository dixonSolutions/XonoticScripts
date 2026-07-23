# Cheats helper (stock engine + terminal RCON)

Script: [`scripts/xonotic-cheats.sh`](../scripts/xonotic-cheats.sh)

## Injection model (no window targeting)

Cheats are applied from the **terminal** via localhost **UDP RCON**:

1. Detect the live listen/campaign session (`xonotic-detect-games.sh`)
2. Ensure `autoexec.cfg` runs `lan-rcon-bootstrap.cfg` (`rcon_secure 0` + password)
3. Send RCON → `stuffto <you> "exec lan-cheats-on.cfg"`

`stuffto` makes **your client** run `god` / `give all` (per-player).  
No xdotool, no ydotool, no “click the game window”.

Helper: [`scripts/lib/xonotic-rcon.py`](../scripts/lib/xonotic-rcon.py)

**Important:** `rcon_password` is only loaded when the engine starts (autoexec) or when you `exec` the bootstrap cfg in-console. A process that was already running before bootstrap was written will **not** answer RCON until relaunch.

## Research: what Xonotic actually allows

| Want | Stock mechanism | Scope |
|------|-----------------|--------|
| God mode | `god` | **Per player** |
| All weapons | `give all` | **Per player** |
| Infinite ammo | `g_use_ammunition 0` | **Everyone** (we avoid this) |
| Infinite ammo (you only) | repeat `give all` / re-run script | **Per player** |
| No weapon cooldown | balance cvars | **Everyone** — not offered |

## Usage

```bash
# Do NOT use sudo
./scripts/xonotic-cheats.sh status
./scripts/xonotic-cheats.sh on
./scripts/xonotic-cheats.sh off
```

### First time (RCON not live yet)

If UDP RCON times out, the live process usually started **before** bootstrap existed:

```bash
# Terminal-only: quit + relaunch Flatpak so autoexec enables RCON
./scripts/xonotic-cheats.sh on --relaunch
# (optional) skip confirm:  ./scripts/xonotic-cheats.sh on --relaunch -y

# Then get into a match again, and:
./scripts/xonotic-cheats.sh on
```

Alternate (one console line): `exec lan-rcon-bootstrap.cfg`, then re-run `on`.

Hosts started via `xonotic-lan.sh host` also `exec lan-rcon-bootstrap.cfg` from `lan-match.cfg`.

Default password: `xonoticscripts`  
Override: `XONOTIC_RCON_PASSWORD=secret ./scripts/xonotic-cheats.sh on`

## Limits

- Public servers with `sv_cheats 0`: cannot apply
- `sv_cheats` may require a map restart if the map started with cheats off
- Unlimited per-player weapon cooldown does not exist in stock Xonotic
