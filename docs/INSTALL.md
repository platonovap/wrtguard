# WrtGuard Installation & Removal Guide

[Русская версия (INSTALL_RU.md)](INSTALL_RU.md)

`install.sh` is a POSIX-compatible script (`ash`/`sh`) that automatically detects:
- **OpenWrt 24.x** -> `opkg` (`.ipk`)
- **OpenWrt 25.x** -> `apk` (`.apk`)
- Router architecture and existing `dnsmasq` / `forkop` setup (never breaking existing services).

---

## 1. Standard One-Line Installation

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --lang en
```

*(or with `curl`)*:

```sh
curl -fsSL https://github.com/platonovap/wrtguard/releases/latest/download/install.sh | sh -s -- --lang en
```

---

## 2. Installation via Mirror (`gh-proxy.com`)

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --mirror https://gh-proxy.com/https://github.com --lang en
```

---

## 3. Installation via Proxy (`--proxy`)

Supports HTTP, HTTPS, and SOCKS5 proxies:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --proxy http://192.168.1.10:8080 --lang en
```

With SOCKS5:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --proxy socks5h://127.0.0.1:1080 --lang en
```

---

## 4. Installation Without Dependency Resolution (`--no-deps`)

Useful if dependencies (`ucode`, `nftables`, `luci-base`, `rpcd-mod-ucode`) are already installed or feeds are unavailable:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --no-deps --lang en
```

---

## 5. Specific Version (`--version`)

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --version v1.0.0 --lang en
```

If a mirror returns an older latest release, download the installer from the
specific release and pass the same tag, replacing `v1.0.4` with the desired version:

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/download/v1.0.4/install.sh)" -- --mirror https://gh-proxy.com/https://github.com --version v1.0.4 --lang en
```

---

## 6. Offline Installation (`--offline`)

1. Download `install.sh`, `wrtguard_*.ipk` + `luci-app-wrtguard_*.ipk` (OpenWrt 24.x) or `*.apk` (OpenWrt 25.x), and `sha256sums.txt` from [GitHub Releases](https://github.com/platonovap/wrtguard/releases) into `/tmp/wg-pkgs/` on the router.
2. Run:

```sh
sh /tmp/wg-pkgs/install.sh --offline /tmp/wg-pkgs --lang en
```

---

## 7. Uninstall & Full Purge

### Uninstall (keep `/etc/config/wrtguard` and statistics):

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --uninstall --lang en
```

### Full Purge (remove packages, configs, and statistics):

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --purge --lang en
```

Both `--uninstall` and `--purge` cleanly delete `table inet wrtguard`, remove `/tmp/dnsmasq.d/wrtguard.conf` (reloading `dnsmasq` only if that file existed), and restore pre-install network behavior without affecting `fw4` or `forkop`.
