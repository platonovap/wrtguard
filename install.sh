#!/bin/sh
# WrtGuard universal POSIX installer / updater / uninstaller for OpenWrt 24.x (opkg) & 25.x (apk)
set -eu

REPO_OWNER="platonovap"
REPO_NAME="wrtguard"
DEFAULT_VERSION="latest"

MODE="install"
NO_DEPS=0
WITH_DNSMASQ_FULL=0
PROXY_URL=""
MIRROR_URL=""
TARGET_VERSION="$DEFAULT_VERSION"
OFFLINE_PATH=""
LANG_CODE="ru"
TMP_DIR=""

cleanup() {
	if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
		rm -rf "$TMP_DIR"
	fi
}
trap cleanup EXIT INT TERM

msg() {
	key="$1"
	shift || true
	if [ "$LANG_CODE" = "en" ]; then
		case "$key" in
			banner) printf '=== WrtGuard Installer (OpenWrt 24/25) ===\n' ;;
			help)
				cat <<'EOF'
Usage: install.sh [OPTIONS]
  --uninstall          Remove WrtGuard packages (keep /etc/config/wrtguard & stats)
  --purge              Remove WrtGuard packages, configs, and statistics completely
  --no-deps            Install packages without fetching dependencies
  --with-dnsmasq-full  Opt-in: replace dnsmasq with dnsmasq-full for native nftset
  --proxy <url>        HTTP/HTTPS/SOCKS5 proxy URL
  --mirror <url>       GitHub mirror URL (e.g. https://gh-proxy.com/https://github.com)
  --version <vX.Y.Z>   Install a specific release tag
  --offline <path>     Install from local .ipk/.apk directory without internet
  --lang <ru|en>       Output language (ru or en)
  --help               Show this help
EOF
				;;
			err_arg) printf 'Error: missing or invalid value for %s\n' "$1" >&2 ;;
			err_root) printf 'Error: run as root on OpenWrt\n' >&2 ;;
			err_pkgmgr) printf 'Error: neither opkg nor apk was found\n' >&2 ;;
			err_fetch) printf 'Error: failed to download %s\n' "$1" >&2 ;;
			err_sha) printf 'Error: SHA256 checksum verification failed for %s\n' "$1" >&2 ;;
			err_no_pkgs) printf 'Error: no matching .%s packages found in %s\n' "$1" "$2" >&2 ;;
			detected) printf 'Detected: OpenWrt %s | pkg=%s | arch=%s\n' "$1" "$2" "$3" ;;
			deps_install) printf 'Installing missing dependencies (%s)...\n' "$1" ;;
			dnsmasq_note) printf 'Note: dnsmasq lacks nftset; WrtGuard will use built-in DNS cache mode (safe for existing apps). Use --with-dnsmasq-full to opt in.\n' ;;
			downloading) printf 'Downloading release %s...\n' "$1" ;;
			verifying) printf 'Verifying SHA256 checksums...\n' ;;
			installing) printf 'Installing %s...\n' "$1" ;;
			uninstalling) printf 'Removing WrtGuard (preserving config)...\n' ;;
			purging) printf 'Purging WrtGuard and all configs/stats...\n' ;;
			done_install) printf 'Done! WrtGuard is installed and running. LuCI: Services -> WrtGuard\n' ;;
			done_uninstall) printf 'Done! WrtGuard removed cleanly without touching other apps.\n' ;;
		esac
	else
		case "$key" in
			banner) printf '=== Установщик WrtGuard (OpenWrt 24/25) ===\n' ;;
			help)
				cat <<'EOF'
Использование: install.sh [ПАРАМЕТРЫ]
  --uninstall          Удалить WrtGuard (сохранив /etc/config/wrtguard и статистику)
  --purge              Полное удаление WrtGuard вместе с конфигами и статистикой
  --no-deps            Установка без автоматической доустановки зависимостей
  --with-dnsmasq-full  Опционально: заменить dnsmasq на dnsmasq-full для nftset
  --proxy <url>        Загрузка через HTTP/HTTPS/SOCKS5 прокси
  --mirror <url>       Зеркало GitHub (например, https://gh-proxy.com/https://github.com)
  --version <vX.Y.Z>   Установить конкретную версию (тег релиза)
  --offline <path>     Офлайн-установка из локальной папки с .ipk/.apk
  --lang <ru|en>       Язык вывода (ru или en)
  --help               Показать справку
EOF
				;;
			err_arg) printf 'Ошибка: не указано или некорректно значение для %s\n' "$1" >&2 ;;
			err_root) printf 'Ошибка: запустите скрипт от имени root на OpenWrt\n' >&2 ;;
			err_pkgmgr) printf 'Ошибка: не найден менеджер пакетов opkg или apk\n' >&2 ;;
			err_fetch) printf 'Ошибка: не удалось загрузить %s\n' "$1" >&2 ;;
			err_sha) printf 'Ошибка: не совпала контрольная сумма SHA256 для %s\n' "$1" >&2 ;;
			err_no_pkgs) printf 'Ошибка: не найдены пакеты .%s в %s\n' "$1" "$2" >&2 ;;
			detected) printf 'Обнаружено: OpenWrt %s | пакеты=%s | арх=%s\n' "$1" "$2" "$3" ;;
			deps_install) printf 'Проверка/установка зависимостей (%s)...\n' "$1" ;;
			dnsmasq_note) printf 'Примечание: dnsmasq без nftset; WrtGuard использует встроенный DNS-кэш (безопасно для других приложений). Для nftset добавьте --with-dnsmasq-full.\n' ;;
			downloading) printf 'Загрузка релиза %s...\n' "$1" ;;
			verifying) printf 'Проверка контрольных сумм SHA256...\n' ;;
			installing) printf 'Установка %s...\n' "$1" ;;
			uninstalling) printf 'Удаление WrtGuard (конфиги сохраняются)...\n' ;;
			purging) printf 'Полное удаление WrtGuard, конфигов и статистики...\n' ;;
			done_install) printf 'Готово! WrtGuard установлен и запущен. LuCI: Сервисы -> WrtGuard\n' ;;
			done_uninstall) printf 'Готово! WrtGuard удален без нарушения работы других приложений.\n' ;;
		esac
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--uninstall)
			MODE="uninstall"
			shift
			;;
		--purge)
			MODE="purge"
			shift
			;;
		--no-deps)
			NO_DEPS=1
			shift
			;;
		--with-dnsmasq-full)
			WITH_DNSMASQ_FULL=1
			shift
			;;
		--proxy)
			[ $# -ge 2 ] || { msg err_arg "$1"; exit 1; }
			PROXY_URL="$2"
			shift 2
			;;
		--mirror)
			[ $# -ge 2 ] || { msg err_arg "$1"; exit 1; }
			MIRROR_URL="$2"
			shift 2
			;;
		--version)
			[ $# -ge 2 ] || { msg err_arg "$1"; exit 1; }
			TARGET_VERSION="$2"
			shift 2
			;;
		--offline)
			[ $# -ge 2 ] || { msg err_arg "$1"; exit 1; }
			OFFLINE_PATH="$2"
			shift 2
			;;
		--lang)
			[ $# -ge 2 ] || { msg err_arg "$1"; exit 1; }
			case "$2" in
				ru|en) LANG_CODE="$2" ;;
				*) msg err_arg "$1"; exit 1 ;;
			esac
			shift 2
			;;
		--help|-h)
			MODE="help"
			shift
			;;
		*)
			msg err_arg "$1"
			exit 1
			;;
	esac
done

if [ "$MODE" = "help" ]; then
	msg help
	exit 0
fi

msg banner

if [ "$(id -u)" -ne 0 ]; then
	msg err_root
	exit 1
fi

OW_REL="unknown"
OW_ARCH="all"
if [ -f /etc/openwrt_release ]; then
	# shellcheck disable=SC1091
	. /etc/openwrt_release || true
	OW_REL="${DISTRIB_RELEASE:-unknown}"
	OW_ARCH="${DISTRIB_ARCH:-all}"
fi

PKG_MGR=""
PKG_EXT=""
if command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
	PKG_EXT="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
	PKG_EXT="ipk"
else
	msg err_pkgmgr
	exit 1
fi

msg detected "$OW_REL" "$PKG_MGR" "$OW_ARCH"

stop_and_clean_runtime() {
	if [ -x /etc/init.d/wrtguard ]; then
		/etc/init.d/wrtguard stop >/dev/null 2>&1 || true
		/etc/init.d/wrtguard disable >/dev/null 2>&1 || true
	fi
	if command -v nft >/dev/null 2>&1; then
		nft delete table inet wrtguard >/dev/null 2>&1 || true
	fi
	dnsmasq_cleaned=0
	for conf_f in /tmp/dnsmasq.d/wrtguard.conf /tmp/dnsmasq.*.d/wrtguard.conf; do
		if [ -f "$conf_f" ]; then
			rm -f "$conf_f"
			dnsmasq_cleaned=1
		fi
	done
	if [ "$dnsmasq_cleaned" -eq 1 ] && [ -x /etc/init.d/dnsmasq ]; then
		/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	fi
	rm -rf /tmp/wrtguard
}

do_uninstall() {
	if [ "$MODE" = "purge" ]; then
		msg purging
	else
		msg uninstalling
	fi

	stop_and_clean_runtime

	if [ "$PKG_MGR" = "apk" ]; then
		apk del luci-i18n-wrtguard-ru luci-app-wrtguard wrtguard >/dev/null 2>&1 || true
	else
		opkg remove luci-i18n-wrtguard-ru luci-app-wrtguard wrtguard >/dev/null 2>&1 || true
	fi

	if [ "$MODE" = "purge" ]; then
		rm -rf /etc/wrtguard /etc/config/wrtguard
	fi

	if [ -x /etc/init.d/rpcd ]; then
		/etc/init.d/rpcd reload >/dev/null 2>&1 || true
	fi

	msg done_uninstall
}

if [ "$MODE" = "uninstall" ] || [ "$MODE" = "purge" ]; then
	do_uninstall
	exit 0
fi

fetch_to_file() {
	url="$1"
	out="$2"
	if command -v curl >/dev/null 2>&1; then
		if [ -n "$PROXY_URL" ]; then
			curl -fsSL --connect-timeout 15 --max-time 120 -x "$PROXY_URL" -o "$out" "$url"
		else
			curl -fsSL --connect-timeout 15 --max-time 120 -o "$out" "$url"
		fi
	elif command -v uclient-fetch >/dev/null 2>&1; then
		if [ -n "$PROXY_URL" ]; then
			ALL_PROXY="$PROXY_URL" http_proxy="$PROXY_URL" https_proxy="$PROXY_URL" uclient-fetch -q -O "$out" "$url"
		else
			uclient-fetch -q -O "$out" "$url"
		fi
	elif command -v wget >/dev/null 2>&1; then
		if [ -n "$PROXY_URL" ]; then
			ALL_PROXY="$PROXY_URL" http_proxy="$PROXY_URL" https_proxy="$PROXY_URL" wget -q -O "$out" "$url"
		else
			wget -q -O "$out" "$url"
		fi
	else
		return 1
	fi
}

build_github_url() {
	orig="$1"
	if [ -z "$MIRROR_URL" ]; then
		printf '%s' "$orig"
		return 0
	fi
	m="${MIRROR_URL%/}"
	case "$m" in
		*github.com)
			suffix="${orig#https://github.com}"
			printf '%s%s' "$m" "$suffix"
			;;
		*)
			printf '%s/%s' "$m" "$orig"
			;;
	esac
}

install_deps() {
	[ "$NO_DEPS" -eq 1 ] && return 0
	[ -n "$OFFLINE_PATH" ] && return 0

	msg deps_install "$PKG_MGR"
	DEPS="ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus ucode-mod-math nftables kmod-nft-core luci-base rpcd rpcd-mod-ucode"
	if [ "$PKG_MGR" = "apk" ]; then
		apk update >/dev/null 2>&1 || true
		for p in $DEPS; do
			apk add "$p" >/dev/null 2>&1 || true
		done
	else
		opkg update >/dev/null 2>&1 || true
		for p in $DEPS; do
			opkg install "$p" >/dev/null 2>&1 || true
		done
	fi

	if command -v dnsmasq >/dev/null 2>&1; then
		if ! dnsmasq -v 2>&1 | grep -Eq '(^|[[:space:]])nftset([[:space:]]|$)'; then
			if [ "$WITH_DNSMASQ_FULL" -eq 1 ]; then
				if [ "$PKG_MGR" = "apk" ]; then
					apk add dnsmasq-full >/dev/null 2>&1 || {
						apk del dnsmasq >/dev/null 2>&1 || true
						apk add dnsmasq-full >/dev/null 2>&1 || true
					}
				else
					opkg download dnsmasq-full >/dev/null 2>&1 && {
						opkg remove dnsmasq >/dev/null 2>&1 || true
						opkg install dnsmasq-full >/dev/null 2>&1 || true
					}
				fi
			else
				msg dnsmasq_note
			fi
		fi
	fi
}

resolve_release_tag() {
	if [ "$TARGET_VERSION" != "latest" ]; then
		case "$TARGET_VERSION" in
			v*) printf '%s' "$TARGET_VERSION" ;;
			*) printf 'v%s' "$TARGET_VERSION" ;;
		esac
		return 0
	fi

	api_orig="https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}/releases/latest?wrtguard_request=${TMP_DIR##*.}"
	if [ -n "$MIRROR_URL" ]; then
		m_base="${MIRROR_URL%/https://github.com*}"
		api_url="${m_base%/}/${api_orig}"
	else
		api_url="$api_orig"
	fi

	meta_file="${TMP_DIR}/release.json"
	if ! fetch_to_file "$api_url" "$meta_file"; then
		msg err_fetch "$api_url"
		return 1
	fi

	tag=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$meta_file" | head -n 1)
	if [ -z "$tag" ]; then
		msg err_fetch "$api_url"
		return 1
	fi
	printf '%s' "$tag"
}

verify_sha256() {
	sums_file="$1"
	target_file="$2"
	base_name=$(basename "$target_file")
	expected=$(awk -v f="$base_name" '$2 == f || $2 == ("*" f) || $2 ~ ("/" f "$") { print $1; exit }' "$sums_file")
	[ -z "$expected" ] && return 0
	actual=$(sha256sum "$target_file" | awk '{ print $1 }')
	if [ "$expected" != "$actual" ]; then
		msg err_sha "$base_name"
		return 1
	fi
	return 0
}

install_package_files() {
	pkg_dir="$1"
	core_pkg=""
	luci_pkg=""
	i18n_pkg=""

	for f in "$pkg_dir"/wrtguard*."$PKG_EXT"; do
		[ -f "$f" ] || continue
		case "$(basename "$f")" in
			wrtguard[-_]*) core_pkg="$f"; break ;;
		esac
	done
	for f in "$pkg_dir"/luci-app-wrtguard*."$PKG_EXT"; do
		[ -f "$f" ] || continue
		luci_pkg="$f"
		break
	done
	for f in "$pkg_dir"/luci-i18n-wrtguard-ru*."$PKG_EXT"; do
		[ -f "$f" ] || continue
		i18n_pkg="$f"
		break
	done

	if [ -z "$core_pkg" ]; then
		msg err_no_pkgs "$PKG_EXT" "$pkg_dir"
		return 1
	fi

	msg installing "$(basename "$core_pkg")"
	if [ "$PKG_MGR" = "apk" ]; then
		if [ "$NO_DEPS" -eq 1 ]; then
			apk add --no-network --allow-untrusted "$core_pkg" ${luci_pkg:+"$luci_pkg"} ${i18n_pkg:+"$i18n_pkg"} || return 1
		else
			apk add --allow-untrusted "$core_pkg" ${luci_pkg:+"$luci_pkg"} ${i18n_pkg:+"$i18n_pkg"} || return 1
		fi
	else
		if [ "$NO_DEPS" -eq 1 ]; then
			opkg install --force-overwrite --nodeps "$core_pkg" || return 1
			[ -n "$luci_pkg" ] && opkg install --force-overwrite --nodeps "$luci_pkg" || true
			[ -n "$i18n_pkg" ] && opkg install --force-overwrite --nodeps "$i18n_pkg" || true
		else
			opkg install --force-overwrite "$core_pkg" || return 1
			[ -n "$luci_pkg" ] && opkg install --force-overwrite "$luci_pkg" || return 1
			[ -n "$i18n_pkg" ] && opkg install --force-overwrite "$i18n_pkg" || true
		fi
	fi
}

TMP_DIR=$(mktemp -d /tmp/wrtguard-install.XXXXXX)

install_deps

if [ -n "$OFFLINE_PATH" ]; then
	if [ ! -d "$OFFLINE_PATH" ]; then
		msg err_no_pkgs "$PKG_EXT" "$OFFLINE_PATH"
		exit 1
	fi
	if [ -f "$OFFLINE_PATH/sha256sums.txt" ]; then
		msg verifying
		for p in "$OFFLINE_PATH"/*."$PKG_EXT"; do
			[ -f "$p" ] && verify_sha256 "$OFFLINE_PATH/sha256sums.txt" "$p"
		done
	fi
	install_package_files "$OFFLINE_PATH"
else
	REL_TAG=$(resolve_release_tag)
	VER_NUM="${REL_TAG#v}"
	msg downloading "$REL_TAG"

	BASE_DL="https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download/${REL_TAG}"
	SUMS_URL=$(build_github_url "${BASE_DL}/sha256sums.txt")
	SUMS_FILE="${TMP_DIR}/sha256sums.txt"

	if ! fetch_to_file "$SUMS_URL" "$SUMS_FILE"; then
		msg err_fetch "$SUMS_URL"
		exit 1
	fi

	# Find exact asset filenames in sha256sums.txt for this pkg format (.ipk or .apk)
	CORE_ASSET=$(awk -v ext="$PKG_EXT" '$2 ~ ("^(\\*|\\./)?wrtguard[-_].*\\." ext "$") { gsub(/^(\*|\.?\/)/, "", $2); print $2; exit }' "$SUMS_FILE")
	LUCI_ASSET=$(awk -v ext="$PKG_EXT" '$2 ~ ("^(\\*|\\./)?luci-app-wrtguard[-_].*\\." ext "$") { gsub(/^(\*|\.?\/)/, "", $2); print $2; exit }' "$SUMS_FILE")
	I18N_ASSET=$(awk -v ext="$PKG_EXT" '$2 ~ ("^(\\*|\\./)?luci-i18n-wrtguard-ru[-_].*\\." ext "$") { gsub(/^(\*|\.?\/)/, "", $2); print $2; exit }' "$SUMS_FILE")

	if [ -z "$CORE_ASSET" ]; then
		# Fallback canonical names
		if [ "$PKG_EXT" = "apk" ]; then
			CORE_ASSET="wrtguard-${VER_NUM}-r1.apk"
			LUCI_ASSET="luci-app-wrtguard-${VER_NUM}-r1.apk"
		else
			CORE_ASSET="wrtguard_${VER_NUM}-1_all.ipk"
			LUCI_ASSET="luci-app-wrtguard_${VER_NUM}-1_all.ipk"
		fi
	fi

	fetch_to_file "$(build_github_url "${BASE_DL}/${CORE_ASSET}")" "${TMP_DIR}/${CORE_ASSET}" || {
		msg err_fetch "$CORE_ASSET"
		exit 1
	}
	if [ -n "$LUCI_ASSET" ]; then
		fetch_to_file "$(build_github_url "${BASE_DL}/${LUCI_ASSET}")" "${TMP_DIR}/${LUCI_ASSET}" || {
			msg err_fetch "$LUCI_ASSET"
			exit 1
		}
	fi
	if [ -n "$I18N_ASSET" ]; then
		fetch_to_file "$(build_github_url "${BASE_DL}/${I18N_ASSET}")" "${TMP_DIR}/${I18N_ASSET}" || {
			I18N_ASSET=""
		}
	fi

	msg verifying
	verify_sha256 "$SUMS_FILE" "${TMP_DIR}/${CORE_ASSET}"
	[ -n "$LUCI_ASSET" ] && verify_sha256 "$SUMS_FILE" "${TMP_DIR}/${LUCI_ASSET}"
	[ -n "$I18N_ASSET" ] && verify_sha256 "$SUMS_FILE" "${TMP_DIR}/${I18N_ASSET}"

	install_package_files "$TMP_DIR"
fi

if [ -x /etc/init.d/rpcd ]; then
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/wrtguard ]; then
	/etc/init.d/wrtguard enable >/dev/null 2>&1 || true
	/etc/init.d/wrtguard restart >/dev/null 2>&1 || /etc/init.d/wrtguard start >/dev/null 2>&1 || true
fi

msg done_install
