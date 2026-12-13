include $(TOPDIR)/rules.mk

PKG_NAME:=wrtguard
WRTGUARD_PKG_VERSION?=1.0.0
PKG_VERSION:=$(WRTGUARD_PKG_VERSION)
PKG_RELEASE:=1

PKG_MAINTAINER:=platonovap <https://github.com/platonovap/wrtguard>
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE

PKG_ARCH:=all

include $(INCLUDE_DIR)/package.mk

ifeq ($(CONFIG_USE_APK),)
WRTGUARD_EXTRA_DEPENDS:=ucode (>= 2023-02-25), ucode-mod-fs (>= 2023-02-25), ucode-mod-uci (>= 2023-02-25), ucode-mod-ubus (>= 2023-02-25), ucode-mod-math (>= 2023-02-25), nftables (>= 1.0.2), kmod-nft-core (>= 0)
else
WRTGUARD_EXTRA_DEPENDS:=ucode (>=2023.02.25), ucode-mod-fs (>=2023.02.25), ucode-mod-uci (>=2023.02.25), ucode-mod-ubus (>=2023.02.25), ucode-mod-math (>=2023.02.25), nftables (>=1.0.2), kmod-nft-core (>=0)
endif

define Package/wrtguard
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=Firewall
  TITLE:=WrtGuard Parental Control Core
  URL:=https://github.com/platonovap/wrtguard
  PKGARCH:=all
  DEPENDS:=
  EXTRA_DEPENDS:=$(WRTGUARD_EXTRA_DEPENDS)
endef

define Package/wrtguard/description
  Lightweight parental control for OpenWrt 24/25 with nftables isolation,
  forkop/DPI-bypass resilience, schedules, daily time quotas, bonus time,
  per-device statistics, and HTTP/ubus API.
endef

define Package/wrtguard/conffiles
/etc/config/wrtguard
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/wrtguard/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/wrtguard $(1)/etc/config/wrtguard

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/wrtguard $(1)/etc/init.d/wrtguard

	$(INSTALL_DIR) $(1)/etc/hotplug.d/firewall
	$(INSTALL_BIN) ./files/etc/hotplug.d/firewall/99-wrtguard $(1)/etc/hotplug.d/firewall/99-wrtguard

	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/99-wrtguard $(1)/etc/hotplug.d/iface/99-wrtguard

	$(INSTALL_DIR) $(1)/usr/share/ucode/wrtguard
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/common.uc $(1)/usr/share/ucode/wrtguard/common.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/logger.uc $(1)/usr/share/ucode/wrtguard/logger.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/validate.uc $(1)/usr/share/ucode/wrtguard/validate.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/presets.uc $(1)/usr/share/ucode/wrtguard/presets.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/devices.uc $(1)/usr/share/ucode/wrtguard/devices.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/nft.uc $(1)/usr/share/ucode/wrtguard/nft.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/stats.uc $(1)/usr/share/ucode/wrtguard/stats.uc
	$(INSTALL_DATA) ./files/usr/share/ucode/wrtguard/api_core.uc $(1)/usr/share/ucode/wrtguard/api_core.uc

	$(INSTALL_DIR) $(1)/usr/lib/wrtguard
	$(INSTALL_BIN) ./files/usr/lib/wrtguard/daemon.uc $(1)/usr/lib/wrtguard/daemon.uc

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/wrtguardctl $(1)/usr/bin/wrtguardctl

	$(INSTALL_DIR) $(1)/usr/share/rpcd/ucode
	$(INSTALL_DATA) ./files/usr/share/rpcd/ucode/wrtguard.uc $(1)/usr/share/rpcd/ucode/wrtguard.uc

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/wrtguard.json $(1)/usr/share/rpcd/acl.d/wrtguard.json

	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_BIN) ./files/www/cgi-bin/wrtguard-api $(1)/www/cgi-bin/wrtguard-api

	$(SED) "s/^export const VERSION = '.*';/export const VERSION = '$(PKG_VERSION)';/" $(1)/usr/share/ucode/wrtguard/common.uc
endef

define Package/wrtguard/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
mkdir -p /etc/wrtguard/stats /etc/wrtguard/state /tmp/wrtguard
if [ -x /etc/init.d/rpcd ]; then
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/wrtguard ]; then
	/etc/init.d/wrtguard enable >/dev/null 2>&1 || true
	/etc/init.d/wrtguard start >/dev/null 2>&1 || true
fi
exit 0
endef

define Package/wrtguard/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
if [ -x /etc/init.d/wrtguard ]; then
	/etc/init.d/wrtguard stop >/dev/null 2>&1 || true
	/etc/init.d/wrtguard disable >/dev/null 2>&1 || true
fi
nft delete table inet wrtguard >/dev/null 2>&1 || true
if [ -f /tmp/dnsmasq.d/wrtguard.conf ]; then
	rm -f /tmp/dnsmasq.d/wrtguard.conf
	if [ -x /etc/init.d/dnsmasq ]; then
		/etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	fi
fi
rm -rf /tmp/wrtguard
exit 0
endef

$(eval $(call BuildPackage,wrtguard))
