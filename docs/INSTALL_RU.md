# Руководство по установке и удалению WrtGuard

[English version (INSTALL.md)](INSTALL.md)

Скрипт `install.sh` совместим со стандартным `ash`/`sh` OpenWrt и автоматически определяет:
- **OpenWrt 24.x** -> `opkg` (`.ipk`)
- **OpenWrt 25.x** -> `apk` (`.apk`)
- Архитектуру роутера и установленные сервисы (`dnsmasq`, `forkop`), не нарушая работу других приложений.

---

## 1. Стандартная установка одной командой

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)"
```

*(или через `curl`)*:

```sh
curl -fsSL https://github.com/platonovap/wrtguard/releases/latest/download/install.sh | sh
```

---

## 2. Установка через зеркало (`gh-proxy.com`)

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --mirror https://gh-proxy.com/https://github.com
```

---

## 3. Установка через прокси (`--proxy`)

Поддерживаются HTTP, HTTPS и SOCKS5 прокси:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --proxy http://192.168.1.10:8080
```

Через SOCKS5:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --proxy socks5h://127.0.0.1:1080
```

---

## 4. Установка без доустановки зависимостей (`--no-deps`)

Подходит, если `ucode`, `nftables`, `luci-base` и `rpcd-mod-ucode` уже установлены или репозитории недоступны:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --no-deps
```

---

## 5. Установка конкретной версии (`--version`)

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --version v1.0.0
```

Если зеркало возвращает старый последний релиз, загрузите установщик из нужного
релиза и укажите тот же тег, заменив `v1.0.4` на нужную версию:

```sh
sh -c "$(wget -qO- https://gh-proxy.com/https://github.com/platonovap/wrtguard/releases/download/v1.0.4/install.sh)" -- --mirror https://gh-proxy.com/https://github.com --version v1.0.4
```

---

## 6. Офлайн-установка (`--offline`)

1. Скачайте `install.sh`, пакеты `wrtguard_*.ipk` + `luci-app-wrtguard_*.ipk` (OpenWrt 24.x) или `*.apk` (OpenWrt 25.x) и файл `sha256sums.txt` из [GitHub Releases](https://github.com/platonovap/wrtguard/releases) в папку `/tmp/wg-pkgs/` на роутере.
2. Выполните:

```sh
sh /tmp/wg-pkgs/install.sh --offline /tmp/wg-pkgs
```

---

## 7. Удаление (`--uninstall` и `--purge`)

### Удаление с сохранением настроек и статистики:

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --uninstall
```

### Полное удаление (пакеты, конфиги и статистика):

```sh
sh -c "$(wget -qO- https://github.com/platonovap/wrtguard/releases/latest/download/install.sh)" -- --purge
```

Оба режима удаляют таблицу `inet wrtguard`, очищают `/tmp/dnsmasq.d/wrtguard.conf` (перезагружая `dnsmasq` только если файл существовал) и полностью восстанавливают исходную работу сети и `forkop`/`fw4`.
