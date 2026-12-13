<img src="docs/assets/logo.png" alt="WrtGuard logo" width="220">

# WrtGuard — Parental Control for OpenWrt 24 & 25

[Русская версия / Russian version](README_RU.md)

**WrtGuard** is a lightweight parental-control system for **OpenWrt 24.x (`opkg` / `.ipk`)** and **OpenWrt 25.x (`apk` / `.apk`)**. This guide describes the LuCI interface, rules, presets, statistics, settings, and remote management.

## Quick install

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)"
```

Via the `gh-proxy.com` mirror:

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --mirror https://gh-proxy.com/https://github.com
```

See [docs/INSTALL.md](docs/INSTALL.md) for proxy, `--no-deps`, `--offline`, `--uninstall`, and `--purge` options. The companion [WrtGuard Android app](https://github.com/platonovap/wrtguard-android) manages the router through the API described in [docs/API.md](docs/API.md).

## What WrtGuard does

- Controls internet access for selected devices or groups by schedule, daily time quota, domain, category, IP address, port, or an emergency block.
- Shows discovered devices and live rule status in LuCI.
- Applies DNS and encrypted-DNS restrictions to help prevent bypassing domain rules.
- Keeps live counters in RAM and periodically saves aggregated statistics to persistent storage.
- **Enforces restrictions early in the packet path.** WrtGuard uses its own `nftables` table (`inet wrtguard`) and an early-priority prerouting hook (`-180`), ahead of typical TPROXY/NFQUEUE/DNAT processing used by `forkop`, `podkop`, `zapret`, and similar routing or DPI-bypass tools. A packet dropped by a matching WrtGuard rule cannot be restored by a later proxy or firewall chain; a second forward hook (`-10`) also runs before the usual fw4 forward filter (`0`). The compatibility logic detects `forkop`/`podkop` and adjusts DNS interception ordering where needed.
- **Does not disrupt the rest of the router.** WrtGuard never flushes the firewall ruleset or modifies the `fw4`/third-party tables, and uncontrolled devices are not targeted by its rules.

These protections apply when WrtGuard is enabled, the device matches the rule, and the traffic reaches the router. Domain rules also depend on DNS-based domain tracking: enable DNS interception and the DoH/DoT/QUIC controls to reduce encrypted-DNS and QUIC bypass paths.
- Provides an HTTP/JSON API and an OpenWrt `ubus` interface for remote clients.

## Open the interface

After installation, open **LuCI → Services → WrtGuard**. The interface has five sections: **Overview**, **Rules & Devices**, **Presets**, **Statistics**, and **Settings & Update**. The interface language can be selected as Russian or English in settings.

## Overview

The overview lists discovered LAN devices, their online/offline state, and their current WrtGuard status. For each rule it shows the selected targets, time used, remaining quota or bonus time, and a quota progress bar when a daily limit is set. The page refreshes periodically and has a manual refresh button.

Quick actions are available directly on a rule card:

- Grant **+15 minutes**, **+30 minutes**, **+1 hour**, or a custom bonus from **1 to 1440 minutes**.
- Pause a rule temporarily or resume it.
- Enable or disable a rule.
- Apply or clear an emergency block immediately.

The device table includes discovered host name, IP address(es), MAC address, online status, and WrtGuard status.

## Rules & Devices

Create or edit a rule with **Add rule**. Give it a name, choose its target type, then select discovered devices or enter targets manually. Targets can be host names, MAC addresses, IP addresses/CIDR ranges, or a device group. One rule can apply to multiple targets.

### Rule types

- **Preset** — match one or more selected built-in categories, such as video, games, or social networks.
- **Domain** — block listed domains. URL entries are normalized to their domain names.
- **Regular expression** — match domains using regular expressions. Unsafe expressions with a ReDoS risk are rejected.
- **IP/port** — match IPv4/IPv6 addresses or CIDR ranges, optionally with TCP/UDP ports or port ranges.
- **Full block** — apply access restrictions to all internet traffic for the selected target.

### Schedules, quotas, and bypass protection

- Add one or more time windows by selecting weekdays and start/end times. Overnight windows (for example, `22:00–07:00`) are supported. Invalid or overlapping schedules are rejected.
- Set a daily time quota from **0 to 1440 minutes**. **0** means no daily quota. A reached quota blocks the rule until its daily allowance resets; bonus time can extend access.
- Per-rule settings can intercept DNS for the controlled target, block DNS-over-HTTPS (DoH) and DNS-over-TLS (DoT), and control QUIC over UDP 443. QUIC can be blocked only for sites denied by the rule, blocked for all traffic of the controlled device (strict mode), or left unchanged.
- Rules can be enabled/disabled, paused/resumed, and emergency-blocked from the Overview or Rules & Devices page.
- Input validation checks target formats, domains/URLs, IP/CIDR, ports, schedules, and regular-expression safety before saving.

![WrtGuard rule configuration](docs/assets/rute_en.png)

### Device groups

Create a named group and add host names, MAC addresses, or other supported device identifiers as members. Select the group as a target when creating a rule to apply the same policy to its members. Groups can be deleted from the Rules & Devices page.

## Presets

Presets are ready-made sets of domains, regular expressions, IP ranges, and ports. Select a device or group in **Apply to device**, then use **Apply** on a scenario or category card to create and apply its rule. Built-in categories can be edited in LuCI; the editor lets you update their domains and regular expressions. The preset list and contents are available to API clients as well.

![WrtGuard presets and scenarios](docs/assets/presets_en.png)

### Built-in categories

- **Video & Streaming** — YouTube, TikTok, Twitch, VK Video, Rutube, Netflix, and other video services.
- **Games & Gaming Platforms** — Roblox, Steam, Epic Games, Minecraft, Discord, and other game services.
- **Social Networks** — Instagram, X/Twitter, Reddit, VK, OK, and other social platforms.
- **Telegram (optional)** — Telegram domains, CDN, and IP ranges.
- **MAX Messenger (optional)** — MAX and Oneme domains and service endpoints.

Category contents are best-effort lists of known service domains and addresses; services may change their infrastructure.

### One-click scenarios

- **Entertainment: max 2 hours per day** — limit video, games, and social networks together to 120 minutes per day.
- **All Internet: max 3 hours per day** — limit all internet access for the target to 180 minutes per day.
- **School Mode** — block entertainment Monday–Friday from 08:00 to 17:00 and every day from 21:30 to 07:00.
- **Block All Entertainment** — always block video, games, and social networks.

## Statistics

The Statistics page summarizes recorded time by date, device, and service/rule. Filter by a date range and choose a device or service, or enter text filters. The page displays total time and matching rows; it does not report network traffic volume.

Available maintenance actions:

- **Flush now** — save live counters from RAM to persistent storage.
- **Clear device** — remove statistics for the entered device.
- **Clear older** — remove records older than the selected number of days.
- **Clear all** — remove all statistics.

Live counters are kept in `/tmp/wrtguard/`. Aggregated records are periodically written to `/etc/wrtguard/`; the flush interval, storage limit, and retention period are configurable in Settings.

## Settings & Update

The settings page displays the WrtGuard/OpenWrt versions and a compatibility summary, including whether the WrtGuard firewall table, `dnsmasq` nftset support, and `forkop` are detected.

Available settings and what they control:

- **WrtGuard service** — the master enable switch. When disabled, WrtGuard does not enforce its rules. Default: on.
- **Interface language** — `ru` or `en`. Default: Russian.
- **LAN interface** — the LAN interface(s) whose clients are controlled; the default is `br-lan`.
- **UI polling interval** — how often the LuCI page refreshes live device/rule status and counters. Range: 10–300 seconds; default: 30 seconds.
- **Statistics flush interval** — how often live RAM counters are written to persistent storage. Range: 5–120 minutes; default: 15 minutes. A flush also occurs on service stop and daily rollover.
- **Statistics retention** — how long saved records are kept before old entries are removed. Range: 1–365 days; default: 30 days.
- **Maximum statistics size** — storage limit for the statistics database. Range: 64–102400 KB; default: 1024 KB (1 MB). Live counters remain in RAM between flushes.
- **DNS interception** — redirects external DNS requests (UDP/TCP port 53) from controlled devices to the router's resolver, so domain rules can track requested domains. Default: on.
- **Block DoH / DoT** — block known DNS-over-HTTPS resolvers and DNS-over-TLS (TCP port 853) for controlled traffic, reducing the ability to bypass DNS-based rules with encrypted DNS. Both default to on. Per-rule switches are also available.
- **QUIC mode** — controls QUIC over UDP port 443: **Only for blocked sites** (default/recommended) limits only destinations blocked by a rule; **All QUIC for device** is stricter and blocks QUIC for a controlled device while its rule is blocking; **Disabled** leaves QUIC unchanged. Per-rule settings can override the global mode.
- **`forkop` compatibility** — enabled by default. When `forkop`/`podkop` is detected, WrtGuard adjusts DNS interception ordering to avoid a DNS redirect conflict; it does not disable WrtGuard's earlier packet-filtering hook.
- **HTTP API** — master switch for the remote HTTP/JSON API; enabled by default. Authentication can accept both supported methods, a configured token only, or an OpenWrt `ubus` login session only (default: both). An optional API token is stored on the router; it is never returned in status responses. Keep it private and use HTTPS when managing the router over an untrusted network.
- **Update mirror and proxy** — optional download mirror and HTTP/HTTPS/SOCKS5 proxy used for update checks and downloads. The default mirror is `https://gh-proxy.com/https://github.com`; the proxy is empty unless configured.
- **Log level** — `off`, `error`, `warn`, `info`, or `debug`; higher levels include more diagnostic detail. Default: `info`.
- **Maximum log size** — per active log file limit. Range: 16–4096 KB; default: 256 KB.
- **Rotated log files** — number of previous log files to keep. Range: 0–10; default: 3. Logs reside in RAM under `/tmp/wrtguard/`; the page can filter by level, show a chosen number of recent lines, refresh, or clear all log files.

The status card at the top reports the OpenWrt/package-manager version and whether the WrtGuard table, `dnsmasq` nftset support, and `forkop` are detected. These indicators help diagnose the environment; they do not replace checking a rule against the target device.

## Remote management API

The HTTP/JSON API and `ubus` expose device/group discovery, rule and preset management, quota status and bonus time, statistics, system settings/status, update operations, and logs. API requests are validated by the router. The companion [WrtGuard Android app](https://github.com/platonovap/wrtguard-android) uses this API to manage the router. See the full endpoint and authentication reference in [docs/API.md](docs/API.md); the installation and removal procedures are in [docs/INSTALL.md](docs/INSTALL.md).

## License

WrtGuard is distributed under the [MIT License](LICENSE).
