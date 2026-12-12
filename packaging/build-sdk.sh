#!/usr/bin/env bash
set -Eeuo pipefail

# Build wrtguard and luci-app-wrtguard using a stable OpenWrt release SDK (NO snapshot)
# Usage:
#   ./packaging/build-sdk.sh --openwrt 24.10.0 --sdk-url <url> --luci-branch openwrt-24.10
#   ./packaging/build-sdk.sh --openwrt 25.12.0 --sdk-url <url> --luci-branch openwrt-25.12

OPENWRT_VER=""
SDK_URL=""
LUCI_BRANCH=""
WORK_DIR="${WORK_DIR:-$(pwd)/build/sdk}"
OUT_DIR="${OUT_DIR:-$(pwd)/dist}"
REPO_ROOT="$(pwd)"

while [ $# -gt 0 ]; do
	case "$1" in
		--openwrt) OPENWRT_VER="$2"; shift 2 ;;
		--sdk-url) SDK_URL="$2"; shift 2 ;;
		--luci-branch) LUCI_BRANCH="$2"; shift 2 ;;
		--out) OUT_DIR="$2"; shift 2 ;;
		*) echo "Unknown arg: $1" >&2; exit 1 ;;
	esac
done

if [ -z "$OPENWRT_VER" ] || [ -z "$SDK_URL" ] || [ -z "$LUCI_BRANCH" ]; then
	echo "Missing required flags: --openwrt, --sdk-url, --luci-branch" >&2
	exit 1
fi

mkdir -p "$WORK_DIR" "$OUT_DIR"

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

# Register only our packages and luci feed (for luci.mk / po2lmo) without full packages feed
cat > feeds.conf <<EOF
src-link wrtguard ${REPO_ROOT}
src-link luci ${LUCI_DIR}
EOF

rm -rf feeds/luci feeds/wrtguard
./scripts/feeds update luci
./scripts/feeds update wrtguard
./scripts/feeds install -p luci luci-base
./scripts/feeds install -p wrtguard wrtguard luci-app-wrtguard

# Link packages cleanly into package/
rm -rf package/wrtguard package/luci-app-wrtguard
ln -s "${REPO_ROOT}/wrtguard" package/wrtguard
ln -s "${REPO_ROOT}/luci-app-wrtguard" package/luci-app-wrtguard

# Ensure .config enables only our packages as modules without building full SDK feeds
make defconfig >/dev/null 2>&1 || true
grep -q '^CONFIG_PACKAGE_wrtguard=' .config || echo 'CONFIG_PACKAGE_wrtguard=m' >> .config
grep -q '^CONFIG_PACKAGE_luci-app-wrtguard=' .config || echo 'CONFIG_PACKAGE_luci-app-wrtguard=m' >> .config

# Build host po2lmo tool from luci-base so .po -> .lmo compilation works cleanly
make package/luci-base/host/compile V=s || true

echo "==> Compiling wrtguard & luci-app-wrtguard for OpenWrt ${OPENWRT_VER}..."
make package/wrtguard/compile V=s
make package/luci-app-wrtguard/compile V=s

echo "==> Collecting built packages..."
find bin/packages -type f \( -name 'wrtguard*.ipk' -o -name 'luci-app-wrtguard*.ipk' -o -name 'luci-i18n-wrtguard*.ipk' -o -name 'wrtguard*.apk' -o -name 'luci-app-wrtguard*.apk' -o -name 'luci-i18n-wrtguard*.apk' \) -exec cp -v {} "$OUT_DIR/" \;

# Clean temporary build artifacts to minimize disk/cache footprint
rm -rf "${SDK_DIR}/build_dir/target-"* "${SDK_DIR}/tmp" "${SDK_DIR}/logs"
echo "==> Done: artifacts placed in ${OUT_DIR}"
