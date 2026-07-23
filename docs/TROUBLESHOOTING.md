# Troubleshooting

## `couldn't exec lan-match.cfg` / looks like a new install

**Cause:** Match cfg was written outside the real Flatpak profile dir.

Real profile:

```bash
ls ~/.var/app/org.xonotic.Xonotic/.xonotic/data/config.cfg
```

Update to the latest scripts (they locate this path by finding `config.cfg`). Host again; you should see:

```text
Using profile: /home/…/.var/app/org.xonotic.Xonotic/.xonotic/data
Wrote match rules: …/lan-match.cfg
```

Your nickname / touch setup are in that `config.cfg` — they were not wiped; the failed exec just never started the match.

## Session lock / same machine as host

```text
session lock … could not be acquired. Please run with -sessionid …
```

Only one Xonotic instance can use the default profile lock. If you are **already hosting** on this PC and want a second client to test join:

```bash
./scripts/xonotic-lan.sh join --second-instance 127.0.0.1:26000
# or your LAN IP:
./scripts/xonotic-lan.sh join --second-instance 172.20.10.2:26000
```

Friends on another computer should use plain `join` (no `--second-instance`) so they keep their own profile.

## Game opens but never connects

**Symptom:** `join` only launches the Xonotic menu.

**Cause:** Flatpak ate the `+connect` arguments.

**Fix:** Use this repo’s script (it passes `--` and writes `lan-join.cfg`), or run:

```bash
flatpak run org.xonotic.Xonotic -- +connect HOST:26000
```

In-game console always works:

```text
connect HOST:26000
```

## Connection refused

Check layers in order:

1. **Host still in the match?** Closing the host client kills the listen server.
2. **Port open on host?**

   ```bash
   ss -ulnp | grep 26000
   # expect 0.0.0.0:26000
   sudo ufw allow 26000/udp && sudo ufw reload
   ```

3. **Friend using the right IP?** Use the address printed by `host`, not a guess.

4. **UDP vs ping:** `ping` only tests ICMP. Xonotic needs **UDP 26000**. Campus / corp Wi‑Fi often allows ping but blocks peer UDP.

## Server does not show in Multiplayer browser

Expected on many LANs. The Internet list will not show a private listen server (`sv_public 0`).

Use **direct connect** / this script’s `join` command. LAN browser discovery uses broadcasts and often fails across VLANs or guest Wi‑Fi.

## Ping works, game does not

Very common on campus networks (`10.x` Wi‑Fi with client isolation or UDP filters).

**Workaround:** put both players on [Tailscale](https://tailscale.com/) (or a phone hotspot), then join the Tailscale IP:

```bash
# host
tailscale ip -4

# friend
./scripts/xonotic-lan.sh join 100.x.y.z:26000
```

## See if join packets arrive (host)

While the friend connects:

```bash
sudo tcpdump -n -i any udp port 26000
```

| Result | Meaning |
|--------|---------|
| No packets | Wrong IP or network blocking UDP |
| Packets appear | Firewall/Xonotic side — re-check ufw and that host is still in-game |

## Name or service not known

You probably pinged `ip:port` as one string:

```bash
# wrong
ping 10.177.200.38:26000

# right
ping -c 2 10.177.200.38
```

## Wrong nc test

```bash
# TCP — useless for Xonotic, often "Connection refused"
nc -v -z HOST 26000

# UDP
nc -u -v -w 3 HOST 26000
```

## Confirm Flatpak has network

```bash
flatpak info --show-permissions org.xonotic.Xonotic | grep -i network
# should include shared=network
```

If missing:

```bash
flatpak override --user --share=network org.xonotic.Xonotic
```
