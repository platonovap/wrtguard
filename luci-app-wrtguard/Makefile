include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-wrtguard
WRTGUARD_PKG_VERSION?=1.0.0
PKG_VERSION:=$(WRTGUARD_PKG_VERSION)
PKG_RELEASE:=1

LUCI_TITLE:=LuCI support for WrtGuard Parental Control
LUCI_DEPENDS:=+wrtguard
LUCI_PKGARCH:=all

ifeq ($(CONFIG_USE_APK),)
LUCI_EXTRA_DEPENDS:=luci-base (>= 0)
else
LUCI_EXTRA_DEPENDS:=luci-base (>=0)
endif

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
