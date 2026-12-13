# WrtGuard HTTP/JSON & ubus API Specification

[Русская версия (API_RU.md)](API_RU.md)

This document is the single source of truth for remote management clients (including `wrtguard-android`).

- **Base URL (default router):** `http://192.168.1.1/cgi-bin/wrtguard-api` (or `https://192.168.1.1/cgi-bin/wrtguard-api`)
- **Routing:** Supports `PATH_INFO` (`/cgi-bin/wrtguard-api/v1/rules`) as well as query fallback (`?route=/v1/rules`).
- **Content-Type:** `application/json; charset=utf-8`
- **Alternative IPC:** Native OpenWrt `ubus` object `wrtguard` (`ubus call wrtguard <method> '<json>'`).

---

## 1. Authentication

Controlled by `wrtguard.settings.api_auth_mode` (`both`, `token`, `ubus`):

1. **Bearer / Custom Header Token:**
   - `Authorization: Bearer <token>` or `X-WrtGuard-Token: <token>`
   - Accepts either the pre-shared `api_token` configured in WrtGuard Settings OR an active `ubus_rpc_session` obtained from `/v1/auth/login`.
2. **OpenWrt Login (`/v1/auth/login`):**
   - Authenticates against OpenWrt `rpcd` `session.login` and returns a session token valid for 3600 seconds.

### Error Codes

| HTTP Status | `code` | Description |
|---|---|---|
| `400` | `VALIDATION_ERROR` / `INVALID_ARGUMENT` / `INVALID_JSON` | Invalid input field (`field` property indicates offending field) |
| `401` | `UNAUTHORIZED` | Missing or invalid token / credentials |
| `403` | `API_DISABLED` | HTTP API disabled in WrtGuard settings |
| `404` | `NOT_FOUND` | Rule, group, preset, or endpoint not found |
| `413` | `PAYLOAD_TOO_LARGE` | Request body exceeds 1 MB |
| `502` | — | Upstream GitHub / mirror unreachable during update check |

Standard error payload:
```json
{
  "ok": false,
  "error": "Unsafe regular expression (ReDoS risk / nested quantifiers)",
  "field": "regexes",
  "code": "VALIDATION_ERROR"
}
```

---

## 2. Endpoints

### 2.1. `auth` / `ping` / `version`

#### `GET /v1/ping` *(public)*
Response `200`:
```json
{
  "ok": true,
  "service": "wrtguard",
  "version": "1.0.0",
  "timestamp": 1765560000
}
```

#### `GET /v1/version` *(public)*
Response `200`:
```json
{
  "ok": true,
  "version": "1.0.0",
  "openwrt": {
    "distrib_release": "24.10.0",
    "distrib_target": "x86/64",
    "distrib_arch": "x86_64",
    "pkg_mgr": "opkg"
  }
}
```

#### `POST /v1/auth/login` *(public)*
Request:
```json
{
  "username": "root",
  "password": "your-router-password"
}
```
Response `200`:
```json
{
  "ok": true,
  "token": "0123456789abcdef0123456789abcdef",
  "auth_type": "ubus",
  "expires": 3600
}
```

---

### 2.2. `devices` & `groups`

#### `GET /v1/devices`
Returns discovered LAN devices (DHCP leases, `ip neigh`, UCI static hosts) annotated with active rules and live status.

Response `200`:
```json
{
  "ok": true,
  "lang": "en",
  "devices": [
    {
      "mac": "aa:bb:cc:dd:ee:01",
      "hostname": "notebook",
      "display_name": "notebook",
      "ip": "192.168.1.50",
      "ips": ["192.168.1.50"],
      "ipv6s": [],
      "online": true,
      "iface": "br-lan",
      "sources": ["dhcp", "neigh"],
      "status": "allowed",
      "rules": [
        {
          "id": "rule_kids_video",
          "name": "Kids Video",
          "enabled": true,
          "paused": false,
          "status": "allowed",
          "blocking": false,
          "used_sec": 1800,
          "limit_sec": 7200,
          "remaining_sec": 5400,
          "bonus_remaining_sec": 0
        }
      ]
    }
  ],
  "groups": [
    {
      "id": "grp_kids",
      "name": "Kids Devices",
      "members": ["notebook", "aa:bb:cc:dd:ee:02"]
    }
  ]
}
```

#### `POST /v1/groups`
Request:
```json
{
  "id": "grp_kids",
  "name": "Kids Devices",
  "members": ["notebook", "aa:bb:cc:dd:ee:02"]
}
```

#### `DELETE /v1/groups/{id}`
Response `200`: `{"ok": true, "deleted": "grp_kids"}`

---

### 2.3. `rules`

#### Rule Schema
- `id`: string (optional on `POST`, required in `PUT /v1/rules/{id}`)
- `name`: string (1..80 chars)
- `enabled`: boolean
- `paused`: boolean
- `emergency_block`: boolean
- `target_type`: `"hostname" | "mac" | "ip" | "group"`
- `targets`: string[]
- `rule_type`: `"preset" | "domain" | "regex" | "ip_port" | "full_block"`
- `domains`: string[] (URLs automatically normalized to domains)
- `regexes`: string[] (ReDoS-validated)
- `ips`: string[] (IPv4/IPv6/CIDR)
- `ports`: string[] (`"443"`, `"tcp/8080"`, `"udp/50000-50100"`)
- `presets`: string[]
- `schedules`: array of `{ "days": [1..7], "start": "HH:MM", "end": "HH:MM" }` or `"1,2,3,4,5|22:00-07:00"` (1=Mon..7=Sun; overnight supported; overlaps rejected)
- `daily_limit_min`: integer `0..1440` (`0` = no daily quota)
- `doh_block`: boolean (default `true`)
- `dot_block`: boolean (default `true`)
- `quic_block`: `"blocked" | "all" | "off"`

#### `GET /v1/rules`
Returns `{"ok": true, "rules": [...]}` with live `state` (`status`: `allowed | schedule_blocked | quota_exceeded | active_blocked | bonus | paused | disabled | emergency`).

#### `POST /v1/rules/validate`
Validates a rule payload without persisting.

#### `POST /v1/rules` / `PUT /v1/rules/{id}`
Creates or updates a rule, commits UCI, and reloads `nftables` atomically.

#### `DELETE /v1/rules/{id}`
Deletes rule and updates `nftables`.

#### `POST /v1/rules/{id}/toggle`
Request:
```json
{
  "mode": "paused",
  "value": true
}
```
`mode` can be `"enabled"`, `"paused"`, or `"emergency_block"`. If `value` is omitted, toggles current state.

---

### 2.4. `presets`

#### `GET /v1/presets`
Returns built-in categories (`video_streaming`, `games`, `social`, `telegram`), scenarios (`tpl_entertainment_2h`, `tpl_internet_3h`, `tpl_school_mode`, `tpl_entertainment_block`), and custom/overridden presets.

#### `POST /v1/presets`
Creates or overrides a preset's `domains`, `regexes`, `ips`, `ports`, and localized titles.

#### `POST /v1/presets/apply`
Applies a preset to a device or group in 1 request:
```json
{
  "preset_id": "tpl_entertainment_2h",
  "target_type": "hostname",
  "targets": ["notebook"]
}
```

---

### 2.5. `quota`

#### `GET /v1/quota` (optional `?rule_id=...`)
Response `200`:
```json
{
  "ok": true,
  "date": "2026-12-12",
  "quotas": [
    {
      "rule_id": "rule_kids_video",
      "rule_name": "Kids Video",
      "targets": ["notebook"],
      "target_type": "hostname",
      "status": "allowed",
      "blocking": false,
      "used_sec": 1800,
      "limit_sec": 7200,
      "remaining_sec": 5400,
      "bonus_remaining_sec": 0
    }
  ]
}
```

#### `POST /v1/quota/bonus`
Grants `+15`, `+30`, `+60`, or custom minutes (`1..1440`):
```json
{
  "rule_id": "rule_kids_video",
  "minutes": 30
}
```
Response `200`:
```json
{
  "ok": true,
  "rule_id": "rule_kids_video",
  "added_minutes": 30,
  "bonus_until": 1765561800
}
```

---

### 2.6. `stats`

#### `GET /v1/stats`
Optional query filters: `date_from=YYYY-MM-DD`, `date_to=YYYY-MM-DD`, `device=<substr>`, `service=<substr>`.

Response `200`:
```json
{
  "ok": true,
  "total_seconds": 12300,
  "rows": [
    {
      "date": "2026-12-12",
      "device": "notebook",
      "service": "video_streaming",
      "seconds": 12300
    }
  ],
  "by_device": { "notebook": 12300 },
  "by_service": { "video_streaming": 12300 },
  "by_day": { "2026-12-12": 12300 }
}
```

#### `POST /v1/stats/clear`
Modes:
- Clear all: `{"mode": "all", "reset_quotas": false}`
- Clear device: `{"mode": "device", "device": "notebook"}`
- Clear older than N days: `{"mode": "older_than", "days": 30}`

#### `POST /v1/stats/flush`
Flushes live statistics and daily quota counters from RAM (`/tmp/wrtguard/`) to flash (`/etc/wrtguard/`).
Response `200`: `{"ok": true, "flushed": true}`

---

### 2.7. `system`

#### `GET /v1/system/status`
Returns version, settings (`api_token_set` boolean, never leaks raw token!), OpenWrt release info, and `environment` (`fw4_active`, `wrtguard_table_active`, `dnsmasq_nftset`, `forkop_detected`, `forkop_running`, priorities).

#### `PUT /v1/system/settings`
Updates global settings (`enabled`, `lang`, `poll_interval`, `flush_interval`, `stats_retention_days`, `stats_max_kb`, `dns_intercept`, `block_doh`, `block_dot`, `block_quic`, `forkop_compat`, `api_enabled`, `api_auth_mode`, `api_token`, `update_mirror`, `update_proxy`, `lan_iface`, `log_level`, `log_max_kb`, `log_rotate_count`).

#### `POST /v1/system/update/check`
Request: `{"mirror": "https://gh-proxy.com/https://github.com", "proxy": ""}`
Response `200`:
```json
{
  "ok": true,
  "current_version": "1.0.0",
  "latest_version": "1.0.1",
  "update_available": true,
  "release_url": "https://github.com/platonovap/wrtguard/releases/tag/v1.0.1"
}
```

#### `POST /v1/system/update/apply`
Downloads the installer from the latest GitHub release; `version` selects the package release to install.
Request: `{"mirror": "https://gh-proxy.com/https://github.com", "proxy": "", "version": "v1.0.1"}`
Response `200`: `{"ok": true, "started": true, "log_path": "/tmp/wrtguard/update.log"}`

---

### 2.8. `logs`

#### `GET /v1/logs`
Optional query parameters: `lines=200` (`1..1000`), `level=error|warn|info|debug`.
Response `200`:
```json
{
  "ok": true,
  "log_file": "/tmp/wrtguard/wrtguard.log",
  "log_level": "info",
  "log_max_kb": 256,
  "log_rotate_count": 3,
  "size_bytes": 1024,
  "total_lines": 12,
  "lines": ["2026-12-13 14:00:00 [INFO] [daemon] Starting wrtguard daemon (log_level=info)"],
  "rotated_files": []
}
```

#### `DELETE /v1/logs` / `POST /v1/logs/clear`
Clears active and rotated log files in `/tmp/wrtguard/`.
Response `200`: `{"ok": true}`
