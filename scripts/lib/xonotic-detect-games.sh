#!/usr/bin/env bash
# xonotic-detect-games.sh — detect Xonotic matches currently running / reachable
#
# Reliable signals (researched from DarkPlaces netconn):
#   1) Local process + session lock  → client/host is running
#   2) UDP listen ports (ss)         → likely listen/dedicated server
#   3) UDP getinfo / getstatus       → authoritative match snapshot
#        packet:  \xff\xff\xff\xffgetstatus [<challenge>]
#        reply:   \xff\xff\xff\xffstatusResponse\n\<key>\<val>...\nscore ping "name"
#   4) LAN broadcast getstatus       → other hosts on the subnet (port 26000+)
#
# Important engine rule:
#   sv_public -1  → getinfo/getstatus only answered for *local* queriers
#   sv_public 0/1 → remote queries work (our lan-match.cfg uses 0)
#
# This cannot magically list every match a Steam-like account is in worldwide.
# It detects: local client, local hosting, queried hosts, and LAN responders.
set -euo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=xonotic-discover.sh
source "${LIB_DIR}/xonotic-discover.sh"

DEFAULT_PORT="${XONOTIC_PORT:-26000}"
TIMEOUT="${XONOTIC_DETECT_TIMEOUT:-1.0}"
BROADCAST_PORTS="${XONOTIC_DETECT_BROADCAST_PORTS:-26000 26001 26002 26003 26004 26005}"
JSON=0
MODE=""   # all | local | lan | query
QUERY_TARGETS=()

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*" >&2; }

usage() {
  cat <<INNER
xonotic-detect-games.sh — detect currently playing / hosting Xonotic games

Usage:
  $0 [all|local|lan|query] [host[:port] ...] [--json] [--timeout SEC]

Modes:
  all      Local client/host + query known ports + LAN broadcast (default)
  local    Process, session lock, local UDP listeners, localhost queries
  lan      Broadcast getstatus on the LAN (default ports 26000–26005)
  query    Only query the given host:port list (required)

Examples:
  $0
  $0 local
  $0 lan --json
  $0 query 172.20.10.2:26000 127.0.0.1
  $0 all 10.177.200.38 --timeout 1.5

Env:
  XONOTIC_PORT                     default game port (26000)
  XONOTIC_DETECT_TIMEOUT           UDP wait seconds (default 1.0)
  XONOTIC_DETECT_BROADCAST_PORTS   space-separated ports for LAN scan
  XONOTIC_FLATPAK_ID               Flatpak app id

See docs/DETECTING_GAMES.md
INNER
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    all|local|lan|query) MODE="$1"; shift ;;
    --json) JSON=1; shift ;;
    --timeout) TIMEOUT="${2:-}"; [[ -n "$TIMEOUT" ]] || die "--timeout needs a value"; shift 2 ;;
    -h|--help|help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) QUERY_TARGETS+=("$1"); shift ;;
  esac
done

[[ -n "$MODE" ]] || MODE=all
if [[ "$MODE" == query && ${#QUERY_TARGETS[@]} -eq 0 ]]; then
  die "query mode needs at least one host[:port]"
fi

command -v python3 >/dev/null 2>&1 || die "python3 is required for UDP getstatus/getinfo"

# If invoked via sudo, still inspect the real user's Flatpak profile / HOME.
if [[ -n "${SUDO_USER:-}" && "$(id -u)" -eq 0 ]]; then
  info "warning: running as root via sudo — using SUDO_USER=${SUDO_USER} home for detection"
  export HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
  export XDG_RUNTIME_DIR="/run/user/$(id -u "$SUDO_USER")"
fi

# --- local process / lock / listen ports (bash) ---

collect_local_meta_json() {
  python3 - "$DEFAULT_PORT" <<'PY'
import json, os, re, subprocess, sys
from pathlib import Path

default_port = int(sys.argv[1])
flatpak_id = os.environ.get("XONOTIC_FLATPAK_ID", "org.xonotic.Xonotic")
home = Path(os.environ.get("HOME") or Path.home())

def run(cmd):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL)
    except Exception:
        return ""

# Processes (host view of Flatpak often shows xonotic-sdl / bwrap)
procs = []
# Ignore our own scripts / agent noise (paths contain "xonotic")
skip_sub = (
    "xonotic-detect-games",
    "xonotic-cheats",
    "xonotic-lan",
    "multiplayer_game_options",
    "xonotic-discover",
    "xonoticscripts",
    "cursor-agent",
    "xdg-desktop-portal",
)
for line in run(["ps", "-eo", "pid=,args="]).splitlines():
    line = line.strip()
    if not line:
        continue
    low = line.lower()
    if any(s in low for s in skip_sub):
        continue
    # Real game binaries / flatpak app — not arbitrary paths containing "xonotic"
    if not (
        re.search(r"\bxonotic-sdl\b", low)
        or re.search(r"\bxonotic-dedicated\b", low)
        or re.search(r"\bxonotic-glx\b", low)
        or re.search(r"\bxonotic-linux", low)
        or flatpak_id.lower() in low and "flatpak" in low
        or re.search(r"/xonotic[^/]*$", low.split()[0] if low.split() else "")
    ):
        continue
    parts = line.split(None, 1)
    pid = parts[0]
    args = parts[1] if len(parts) > 1 else ""
    procs.append({"pid": int(pid), "args": args})

# Session locks — file presence is NOT enough (stale empty lock files exist).
# Try non-blocking flock: if we cannot acquire, another process holds it.
import fcntl

def lock_is_held(path: Path) -> bool:
    if not path.exists():
        return False
    try:
        fd = os.open(path, os.O_RDWR)
    except OSError:
        return False
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(fd, fcntl.LOCK_UN)
        return False
    except BlockingIOError:
        return True
    finally:
        os.close(fd)

locks = []
for p in (
    home / ".var/app" / flatpak_id / ".xonotic" / "lock",
    home / ".xonotic" / "lock",
):
    held = lock_is_held(p)
    if p.exists():
        locks.append({
            "path": str(p),
            "mtime": p.stat().st_mtime,
            "held": held,
        })

# UDP listeners (prefer xonotic process; also bare :26000-ish)
listeners = []
ss = run(["ss", "-ulnpH"])
for line in ss.splitlines():
    low = line.lower()
    m = re.search(r":(\d+)\s", line)
    if not m:
        continue
    port = int(m.group(1))
    interesting = (
        "xonotic" in low
        or "xonotic-sdl" in low
        or (26000 <= port <= 26050)
    )
    if not interesting:
        continue
    listeners.append({"line": line.strip(), "port": port})

seen = set()
ports = []
for L in listeners:
    if L["port"] not in seen:
        seen.add(L["port"])
        ports.append(L["port"])
if not ports and procs:
    ports = [default_port]

held_locks = [L for L in locks if L.get("held")]
client_running = bool(procs) or bool(held_locks) or bool(ports)

print(json.dumps({
    "processes": procs,
    "locks": locks,
    "listeners": listeners,
    "listen_ports": ports,
    "client_running": client_running,
}))
PY
}

# --- UDP query + broadcast (python) ---

run_detector() {
  local meta_json="$1"
  QUERY_JSON="$(printf '%s\n' "${QUERY_TARGETS[@]-}" | python3 -c 'import json,sys; print(json.dumps([l.strip() for l in sys.stdin if l.strip()]))')"
  META_JSON="$meta_json" MODE="$MODE" TIMEOUT="$TIMEOUT" DEFAULT_PORT="$DEFAULT_PORT" \
  BROADCAST_PORTS="$BROADCAST_PORTS" QUERY_JSON="$QUERY_JSON" JSON_OUT="$JSON" \
  python3 <<'PY'
import json, os, re, socket, struct, sys, time
from typing import Any

meta = json.loads(os.environ["META_JSON"])
mode = os.environ["MODE"]
timeout = float(os.environ["TIMEOUT"])
default_port = int(os.environ["DEFAULT_PORT"])
broadcast_ports = [int(p) for p in os.environ.get("BROADCAST_PORTS", "26000").split() if p.strip()]
extra_targets = json.loads(os.environ.get("QUERY_JSON", "[]"))
json_out = os.environ.get("JSON_OUT", "0") == "1"

OOB = b"\xff\xff\xff\xff"

def parse_infostring(s: str) -> dict[str, str]:
    if s.startswith("\\"):
        s = s[1:]
    parts = s.split("\\")
    out = {}
    for i in range(0, len(parts) - 1, 2):
        out[parts[i]] = parts[i + 1]
    return out

def parse_players(lines: list[str]) -> list[dict[str, Any]]:
    players = []
    # score ping "name"   or  score ping name
    pat = re.compile(r'^(-?\d+)\s+(\d+)\s+"(.*)"\s*$')
    pat2 = re.compile(r'^(-?\d+)\s+(\d+)\s+(\S+)\s*$')
    for line in lines:
        line = line.strip()
        if not line:
            continue
        m = pat.match(line) or pat2.match(line)
        if not m:
            continue
        players.append({
            "score": int(m.group(1)),
            "ping": int(m.group(2)),
            "name": m.group(3),
            "likely_bot_or_listen_host": int(m.group(2)) == 0,
        })
    return players

def query_udp(host: str, port: int, timeout: float) -> dict[str, Any] | None:
    """Try getstatus then getinfo. Plain Q3/DP OOB; challenge optional on server."""
    payloads = [
        OOB + b"getstatus xxx",
        OOB + b"getstatus",
        OOB + b"getinfo xxx",
        OOB + b"getinfo",
    ]
    addr = (host, port)
    last_err = None
    for payload in payloads:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.settimeout(timeout)
        try:
            sock.sendto(payload, addr)
            data, from_addr = sock.recvfrom(65535)
        except OSError as e:
            last_err = str(e)
            sock.close()
            continue
        sock.close()

        if not data.startswith(OOB):
            continue
        body = data[4:]
        try:
            text = body.decode("utf-8", errors="replace")
        except Exception:
            text = body.decode("latin-1", errors="replace")

        kind = None
        rest = text
        if text.startswith("statusResponse"):
            kind = "status"
            rest = text[len("statusResponse"):].lstrip("\n")
        elif text.startswith("infoResponse"):
            kind = "info"
            rest = text[len("infoResponse"):].lstrip("\n")
        else:
            continue

        lines = rest.splitlines()
        if not lines:
            continue
        info = parse_infostring(lines[0])
        players = parse_players(lines[1:]) if kind == "status" else []
        # Prefer qcstatus gametype fragment when present (Xonotic)
        gametype = info.get("gametype") or info.get("g_gametype")
        qc = info.get("qcstatus", "")
        if qc and ":" in qc and not gametype:
            gametype = qc.split(":", 1)[0]

        return {
            "ok": True,
            "query": f"{host}:{port}",
            "from": f"{from_addr[0]}:{from_addr[1]}",
            "kind": kind,
            "hostname": info.get("hostname") or info.get("sv_hostname") or "",
            "map": info.get("mapname") or info.get("map") or "",
            "gametype": gametype or "",
            "clients": info.get("clients") or str(len(players)),
            "maxclients": info.get("sv_maxclients") or info.get("maxclients") or "",
            "gamename": info.get("gamename") or "",
            "players": players,
            "info": info,
            "note": "",
        }

    return {
        "ok": False,
        "query": f"{host}:{port}",
        "error": last_err or "timeout / no response",
        "note": (
            "No reply. Server down, UDP filtered, wrong port, or sv_public -1 "
            "(LAN-only servers only answer local queriers)."
        ),
    }

def broadcast_scan(ports: list[int], timeout: float) -> list[dict[str, Any]]:
    found = []
    seen = set()
    for port in ports:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        sock.settimeout(timeout)
        payload = OOB + b"getstatus xxx"
        try:
            sock.sendto(payload, ("255.255.255.255", port))
            # also subnet-directed broadcast best-effort omitted; 255.255.255.255 is what DP uses
            end = time.time() + timeout
            while time.time() < end:
                try:
                    data, from_addr = sock.recvfrom(65535)
                except socket.timeout:
                    break
                except OSError:
                    break
                key = (from_addr[0], from_addr[1])
                if key in seen:
                    continue
                # re-parse via query to normalize (or parse here)
                result = query_udp(from_addr[0], from_addr[1], min(0.5, timeout))
                if result and result.get("ok"):
                    result["discovery"] = "lan-broadcast"
                    found.append(result)
                    seen.add(key)
                else:
                    seen.add(key)
        finally:
            sock.close()
    return found

def normalize_target(t: str) -> tuple[str, int]:
    t = t.strip()
    if t.startswith("["):
        # [ipv6]:port — rare for LAN scripts
        host, _, rest = t[1:].partition("]")
        port = int(rest[1:]) if rest.startswith(":") and rest[1:] else default_port
        return host, port
    if ":" in t:
        host, port_s = t.rsplit(":", 1)
        if port_s.isdigit():
            return host, int(port_s)
    return t, default_port

games = []
failures = []

# Localhost queries for listen ports
if mode in ("all", "local"):
    ports = meta.get("listen_ports") or []
    if not ports:
        ports = [default_port] if meta.get("client_running") else []
    for port in ports:
        r = query_udp("127.0.0.1", int(port), timeout)
        if r.get("ok"):
            r["discovery"] = "local-listen"
            r["local_user_likely_in_match"] = True
            games.append(r)
        else:
            # Only record failure if we believed something was listening
            if meta.get("listen_ports"):
                failures.append(r)

# Explicit targets
if mode in ("all", "query") or extra_targets:
    for t in extra_targets:
        host, port = normalize_target(t)
        r = query_udp(host, port, timeout)
        if r.get("ok"):
            r["discovery"] = "explicit-query"
            # If querying localhost and clients>0, user may be in it
            if host in ("127.0.0.1", "::1", "localhost"):
                r["local_user_likely_in_match"] = True
            games.append(r)
        else:
            failures.append(r)

# LAN broadcast
if mode in ("all", "lan"):
    for r in broadcast_scan(broadcast_ports, timeout):
        # dedupe by from address
        key = r.get("from") or r.get("query")
        if any((g.get("from") or g.get("query")) == key for g in games):
            continue
        games.append(r)

# Dedupe games by from/query
deduped = []
seen_g = set()
for g in games:
    key = (g.get("from") or g.get("query"), g.get("map"), g.get("hostname"))
    if key in seen_g:
        continue
    seen_g.add(key)
    deduped.append(g)
games = deduped

report = {
    "client_running": meta.get("client_running", False),
    "processes": meta.get("processes", []),
    "locks": meta.get("locks", []),
    "listen_ports": meta.get("listen_ports", []),
    "games": games,
    "failures": failures,
    "summary": {
        "process_count": len(meta.get("processes", [])),
        "game_count": len(games),
        "local_matches": sum(1 for g in games if g.get("discovery") == "local-listen"),
        "lan_matches": sum(1 for g in games if g.get("discovery") == "lan-broadcast"),
    },
}

if json_out:
    print(json.dumps(report, indent=2, ensure_ascii=False))
    sys.exit(0 if games or meta.get("client_running") else 1)

# Human output
print("=== Xonotic activity ===")
print(f"Client running:  {'yes' if report['client_running'] else 'no'}")
if report["processes"]:
    for p in report["processes"]:
        args = p["args"]
        if len(args) > 100:
            args = args[:97] + "..."
        print(f"  pid {p['pid']}: {args}")
else:
    print("  (no xonotic process matched)")
if report["locks"]:
    for L in report["locks"]:
        print(f"  lock: {L['path']}")
if report["listen_ports"]:
    print(f"UDP listen ports: {', '.join(str(p) for p in report['listen_ports'])}")
else:
    print("UDP listen ports: (none detected)")

print()
print(f"=== Matches answering getstatus/getinfo ({len(games)}) ===")
if not games:
    print("  (none)")
    if mode in ("all", "lan"):
        print("  Tip: host must use sv_public 0 (not -1) for remote/LAN queries.")
        print("  Tip: same-machine host answers 127.0.0.1 queries even with sv_public -1.")
else:
    for i, g in enumerate(games, 1):
        print(f"[{i}] {g.get('from') or g.get('query')}  ({g.get('discovery')})")
        print(f"    name:     {g.get('hostname') or '(untitled)'}")
        print(f"    map/mode: {g.get('map') or '?'} / {g.get('gametype') or '?'}")
        print(f"    players:  {g.get('clients')}/{g.get('maxclients') or '?'}")
        if g.get("local_user_likely_in_match"):
            print("    local:    likely THIS machine's active match")
        for pl in g.get("players") or []:
            flag = "  [bot/listen]" if pl.get("likely_bot_or_listen_host") else ""
            print(f"      - {pl['name']}  score={pl['score']} ping={pl['ping']}{flag}")

if failures and mode == "query":
    print()
    print("=== Failed queries ===")
    for f in failures:
        print(f"  {f.get('query')}: {f.get('error')}")
        if f.get("note"):
            print(f"    {f['note']}")

# Exit 0 if we found games or a running client; 1 if completely idle
sys.exit(0 if games or report["client_running"] else 1)
PY
}

META="$(collect_local_meta_json)"
run_detector "$META"
