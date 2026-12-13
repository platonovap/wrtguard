#!/usr/bin/env bash
set -Eeuo pipefail

# Build wrtguard and luci-app-wrtguard using a stable OpenWrt release SDK (NO snapshot)
# Usage:
#   ./packaging/build-sdk.sh --openwrt 24.10.0 --sdk-url <url> --luci-branch openwrt-24.10
#   ./packaging/build-sdk.sh --openwrt 25.12.0 --sdk-url <url> --luci-branch openwrt-25.12

OPENWRT_VER=""
SDK_URL=""
LUCI_BRANCH=""
PKG_VER=""
WORK_DIR="${WORK_DIR:-$(pwd)/build/sdk}"
OUT_DIR="${OUT_DIR:-$(pwd)/dist}"
REPO_ROOT="$(pwd)"

while [ $# -gt 0 ]; do
	case "$1" in
		--openwrt) OPENWRT_VER="$2"; shift 2 ;;
		--sdk-url) SDK_URL="$2"; shift 2 ;;
		--luci-branch) LUCI_BRANCH="$2"; shift 2 ;;
		--version) PKG_VER="$2"; shift 2 ;;
		--out) OUT_DIR="$2"; shift 2 ;;
		*) echo "Unknown arg: $1" >&2; exit 1 ;;
	esac
done

if [ -z "$PKG_VER" ]; then
	PKG_VER="$(git -C "$REPO_ROOT" describe --tags --exact-match 2>/dev/null || true)"
fi
PKG_VER="${PKG_VER#v}"
if [ -z "$PKG_VER" ] || ! printf '%s' "$PKG_VER" | grep -qE '^[0-9]+\.[0-9]+(\.[0-9]+)?([.-][A-Za-z0-9]+)*$'; then
	PKG_VER="1.0.0"
fi

if [ -z "$OPENWRT_VER" ] || [ -z "$SDK_URL" ] || [ -z "$LUCI_BRANCH" ]; then
	echo "Missing required flags: --openwrt, --sdk-url, --luci-branch" >&2
	exit 1
fi

mkdir -p "$WORK_DIR" "$OUT_DIR"
WORK_DIR="$(cd "$WORK_DIR" && pwd)"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

SDK_TAR="${WORK_DIR}/sdk-${OPENWRT_VER}.tar.zst"
SDK_DIR="${WORK_DIR}/openwrt-sdk-${OPENWRT_VER}"

if [ ! -d "$SDK_DIR" ] || [ ! -f "${SDK_DIR}/rules.mk" ]; then
	echo "==> Downloading OpenWrt ${OPENWRT_VER} SDK..."
	curl -fsSL "$SDK_URL" -o "$SDK_TAR"
	mkdir -p "$SDK_DIR"
	tar --zstd -xf "$SDK_TAR" --strip-components=1 -C "$SDK_DIR"
	rm -f "$SDK_TAR"
fi

cd "$SDK_DIR"

# Handle hosts using Rust uutils-coreutils (e.g. Ubuntu 25.10+/26.04+) where `install --version` lacks "GNU"
if ! install --version 2>&1 | grep -q 'GNU'; then
	if command -v gnuinstall >/dev/null 2>&1; then
		mkdir -p staging_dir/host/bin
		ln -sf "$(command -v gnuinstall)" staging_dir/host/bin/ginstall
	elif [ -f include/prereq-build.mk ] && install --version 2>&1 | grep -qi 'uutils'; then
		sed -i "s/install --version | grep GNU/install --version | grep -E 'GNU|uutils'/g" include/prereq-build.mk
	fi
fi

# Minimal feeds setup: ONLY luci feed (shallow clone) - never feeds update -a / install -a
LUCI_DIR="${WORK_DIR}/luci-${LUCI_BRANCH}"
if [ ! -d "${LUCI_DIR}/.git" ]; then
	echo "==> Shallow cloning luci feed (${LUCI_BRANCH})..."
	git clone --depth=1 --branch "$LUCI_BRANCH" https://git.openwrt.org/project/luci.git "$LUCI_DIR"
fi

# Register ONLY luci feed (for luci.mk / po2lmo); link wrtguard packages directly into package/
cat > feeds.conf <<EOF
src-link luci ${LUCI_DIR}
EOF

if [ -d "${SDK_DIR}/bin/packages" ]; then
	find "${SDK_DIR}/bin/packages" -type f \( -name 'wrtguard*.ipk' -o -name 'luci-app-wrtguard*.ipk' -o -name 'luci-i18n-wrtguard*.ipk' -o -name 'wrtguard*.apk' -o -name 'luci-app-wrtguard*.apk' -o -name 'luci-i18n-wrtguard*.apk' \) -delete
fi
rm -rf "${SDK_DIR}/build_dir/target-"* "${SDK_DIR}/tmp" "${SDK_DIR}/logs"
rm -rf "${OUT_DIR:?}"/*
rm -rf feeds/luci package/wrtguard package/luci-app-wrtguard
./scripts/feeds update luci
./scripts/feeds install -p luci luci-base

ln -s "${REPO_ROOT}/wrtguard" package/wrtguard
ln -s "${REPO_ROOT}/luci-app-wrtguard" package/luci-app-wrtguard

# Disable bulk CONFIG_ALL* / pre-selected kmods in SDK .config so ONLY our packages + direct deps build
if [ -f .config ]; then
	grep -vE '^(CONFIG_ALL(_KMODS|_NONSHARED)?=|# CONFIG_ALL|CONFIG_PACKAGE_|# CONFIG_PACKAGE_)' .config > .config.tmp || true
	mv .config.tmp .config
fi
cat >> .config <<'EOF'
# CONFIG_ALL is not set
# CONFIG_ALL_KMODS is not set
# CONFIG_ALL_NONSHARED is not set
CONFIG_PACKAGE_wrtguard=m
CONFIG_PACKAGE_luci-app-wrtguard=m
CONFIG_PACKAGE_luci-i18n-wrtguard-ru=m
EOF
make defconfig >/dev/null 2>&1 || true

echo "==> Compiling wrtguard & luci-app-wrtguard v${PKG_VER} for OpenWrt ${OPENWRT_VER}..."
make package/wrtguard/compile WRTGUARD_PKG_VERSION="$PKG_VER" V=s
make package/luci-app-wrtguard/compile WRTGUARD_PKG_VERSION="$PKG_VER" V=s

echo "==> Collecting built packages..."
find bin/packages -type f \( -name 'wrtguard*.ipk' -o -name 'luci-app-wrtguard*.ipk' -o -name 'luci-i18n-wrtguard*.ipk' -o -name 'wrtguard*.apk' -o -name 'luci-app-wrtguard*.apk' -o -name 'luci-i18n-wrtguard*.apk' \) -exec cp -v -t "$OUT_DIR" -- {} +

shopt -s nullglob
core_packages=("$OUT_DIR"/wrtguard*.ipk "$OUT_DIR"/wrtguard*.apk)
luci_packages=("$OUT_DIR"/luci-app-wrtguard*.ipk "$OUT_DIR"/luci-app-wrtguard*.apk)
if [ "${#core_packages[@]}" -eq 0 ] || [ "${#luci_packages[@]}" -eq 0 ]; then
	echo "Missing wrtguard or luci-app-wrtguard package in $OUT_DIR" >&2
	exit 1
fi

# Clean temporary build artifacts to minimize disk/cache footprint
rm -rf "${SDK_DIR}/build_dir/target-"* "${SDK_DIR}/tmp" "${SDK_DIR}/logs"
echo "==> Done: artifacts placed in ${OUT_DIR}"
