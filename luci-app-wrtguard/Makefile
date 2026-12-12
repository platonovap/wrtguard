include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-wrtguard
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

LUCI_TITLE:=LuCI support for WrtGuard Parental Control
LUCI_DEPENDS:=+wrtguard
LUCI_EXTRA_DEPENDS:=luci-base (>= 0)
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
