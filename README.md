# WrtGuard — Parental Control for OpenWrt 24 & 25

[Русская версия (README_RU.md)](README_RU.md)

**WrtGuard** is a lightweight, fault-tolerant parental control system for **OpenWrt 24.x (`opkg` / `.ipk`)** and **OpenWrt 25.x (`apk` / `.apk`)**, featuring a modern JavaScript LuCI interface, HTTP/JSON API for Android clients, per-device quotas/schedules/statistics, and full compatibility with DPI-bypass/routing tools (`forkop >= 2.0.0`, `zapret`, `fw4`).

## Key Features

- **Isolated `nftables` Engine (`table inet wrtguard`):**
  - Never flushes or modifies `fw4` or `forkop` tables.
  - Higher priority hooks (`prerouting -180`, `dns_nat -120`, `forward -10`) drop restricted traffic from controlled devices **before** `forkop` `TPROXY`/`NFQUEUE`/`dstnat` rules.
  - Uncontrolled devices pass through untouched with zero degradation.
- **Anti-Bypass Protection:**
  - Forced DNS interception (UDP/TCP 53) to local `dnsmasq` for controlled devices.
  - Blocking of popular DoH resolvers (IPv4/IPv6 + domains), DoT (TCP 853), and QUIC (UDP 443).
  - `dnsmasq` `nftset` integration with automatic RAM DNS cache fallback when `dnsmasq-full` is not installed.
- **Zero-Bloat Flash Protection:**
  - Live counters and state stored in RAM (`/tmp/wrtguard/`).
  - Periodic flush to `/etc/wrtguard/` (default every 15 minutes, on midnight rollover, and on service stop) with configurable retention (default 30 days).
- **Flexible Rules & Presets:**
  - Device identification by hostname (default), MAC, IPv4/IPv6/CIDR, or device groups/profiles.
  - Full internet block, domains/URLs, ReDoS-safe regular expressions, IP/CIDR/ports, built-in RU/EN categories (`video_streaming`, `games`, `social`, `telegram`) and 1-click scenario templates.
  - Schedules (including overnight intervals like `22:00–07:00`), daily time quotas, `+15m`/`+30m`/`+1h`/custom bonus time, pause/resume, and emergency block.
- **Modern LuCI UI & Remote API:**
  - 5 responsive LuCI tabs (`Overview`, `Rules & Devices`, `Presets`, `Statistics`, `Settings & Update`) in Russian and English.
  - RESTful HTTP/JSON API (`/cgi-bin/wrtguard-api/v1/...`) and `ubus` (`wrtguard.*`).

## Quick Install

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)"
```

Via `gh-proxy.com` mirror:

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --mirror https://gh-proxy.com/https://github.com
```

See [docs/INSTALL.md](docs/INSTALL.md) for proxy, `--no-deps`, `--offline`, and `--uninstall` / `--purge` commands, and [docs/API.md](docs/API.md) for the full API specification.
