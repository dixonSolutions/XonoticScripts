# Detecting currently playing Xonotic games

## What “reliable” means here

Xonotic has **no account presence API**. You cannot ask the engine “list every match this player is in worldwide.”

What *is* reliable (DarkPlaces / Xonotic networking):

| Signal | Meaning |
|--------|---------|
| Process + session lock | Client (or listen host) is running on this machine |
| UDP listen on game port | Something is hosting (listen or dedicated) |
| `getinfo` / `getstatus` UDP reply | Authoritative map, hostname, players |
| LAN broadcast `getstatus` | Other hosts on the subnet answering on scanned ports |

## Protocol (researched)

Send a UDP packet to `host:port` (default **26000**):

```text
\xff\xff\xff\xffgetstatus [<challenge>]
\xff\xff\xff\xffgetinfo  [<challenge>]
```

Reply:

```text
\xff\xff\xff\xffstatusResponse
\<key>\<value>\<key>\<value>...
<score> <ping> "<player name>"
...
```

DarkPlaces’ own server browser uses an HMAC’d challenge for ping anti-cheat; **servers still accept plain `getstatus` / `getinfo`** (optional challenge string). That is what our detector sends.

### `sv_public` caveat (critical)

From DarkPlaces `netconn.c`: getinfo/getstatus are answered only when:

```text
islocal || sv_public > -1
```

So:

- `sv_public -1` → **only localhost** can query (LAN friends’ detectors won’t see you)
- `sv_public 0` or `1` → remote/LAN queries work  

`xonotic-lan.sh` writes `sv_public 0` in `lan-match.cfg` for this reason.

## Script

```bash
./scripts/lib/xonotic-detect-games.sh              # all
./scripts/lib/xonotic-detect-games.sh local
./scripts/lib/xonotic-detect-games.sh lan --json
./scripts/lib/xonotic-detect-games.sh query 172.20.10.2:26000
```

### Modes

| Mode | Behaviour |
|------|-----------|
| `all` | Local process/ports + localhost query + explicit args + LAN broadcast |
| `local` | This machine only |
| `lan` | Broadcast scan (ports `26000`–`26005` by default) |
| `query` | Only the `host[:port]` list you pass |

### Interpreting “user is in a game”

| Observation | Interpretation |
|-------------|----------------|
| `Client running: yes` + local listen answers getstatus | You are almost certainly **in** that listen match |
| LAN/explicit server answers with your name in the player list | You are **in** that match (name match is best-effort) |
| Client running, no getstatus anywhere | In menus / single-player / connecting — not a detectable MP match |
| Friend’s host only visible via `query IP` not `lan` | Broadcast blocked; direct query still works |

## Limits

- Cannot see matches on other networks without knowing `IP:port` (or using Tailscale IPs).
- Broadcast may be blocked on campus / guest Wi‑Fi (same class of problem as join failures).
- A second local client (`--second-instance`) uses another session; detection still sees processes/ports.
- Requires `python3` and `ss` (iproute2).
