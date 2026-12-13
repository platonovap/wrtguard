'use strict';

import { readfile } from 'fs';
import * as uci from 'uci';
import { exec_capture, get_settings, split_list } from 'wrtguard.common';
import { validate_mac } from 'wrtguard.validate';

function parse_dhcp_leases() {
	let raw = readfile('/tmp/dhcp.leases');
	if (!raw) return [];
	let list = [];
	for (let line in split(raw, '\n')) {
		let t = trim(line);
		if (!t) continue;
		// Format: <expiry> <mac> <ip> <hostname> <client-id>
		let parts = split(t, /\s+/);
		if (length(parts) >= 4) {
			let mac = validate_mac(parts[1]);
			let ip = parts[2];
			let hostname = (parts[3] && parts[3] !== '*') ? parts[3] : '';
			if (mac) {
				push(list, {
					mac: mac,
					ip: ip,
					hostname: hostname,
					source: 'dhcp'
				});
			}
		}
	}
	return list;
};

function parse_ip_neigh() {
	let res = exec_capture('ip neigh show');
	if (res.code != 0 || !res.output)
		return [];
	let list = [];
	for (let line in split(res.output, '\n')) {
		let t = trim(line);
		if (!t) continue;
		// Example: 192.168.1.50 dev br-lan lladdr aa:bb:cc:dd:ee:ff REACHABLE
		let m = match(t, /^(\S+)\s+dev\s+(\S+)\s+.*lladdr\s+([0-9a-fA-F:]{17})\s+(\S+)/);
		if (m) {
			let mac = validate_mac(m[3]);
			let ip = m[1];
			let dev = m[2];
			let state = uc(m[4]);
			// Ignore link-local fe80:: unless needed; store v4 and global v6
			if (mac && !match(ip, /^fe80:/i)) {
				push(list, {
					ip: ip,
					dev: dev,
					mac: mac,
					online: (state === 'REACHABLE' || state === 'DELAY' || state === 'PROBE' || state === 'STALE'),
					state: state
				});
			}
		}
	}
	return list;
};

function parse_uci_static_hosts(cursor) {
	let c = cursor || uci.cursor();
	c.load('dhcp');
	let all = c.get_all('dhcp') || {};
	let list = [];
	for (let k, sec in all) {
		if (sec['.type'] === 'host') {
			let macs = split_list(sec.mac);
			let name = sec.name || '';
			let ip = sec.ip || '';
			for (let m_raw in macs) {
				let mac = validate_mac(m_raw);
				if (mac) {
					push(list, {
						mac: mac,
						ip: ip,
						hostname: name,
						source: 'uci'
					});
				}
			}
		}
	}
	return list;
};

function get_allowed_lan_devs(cursor) {
	let s = get_settings(cursor);
	let ifaces = [];
	for (let i in split_list(s.lan_iface)) {
		if (!(i in ifaces)) push(ifaces, i);
	}
	let c = cursor || uci.cursor();
	c.load('network');
	let lan = c.get_all('network', 'lan');
	if (lan && lan.device && !(lan.device in ifaces))
		push(ifaces, lan.device);
	if (length(ifaces) == 0)
		push(ifaces, 'br-lan');
	return ifaces;
};

function is_lan_or_wifi_dev(dev, lan_ifaces) {
	if (!dev) return false;
	if (dev in lan_ifaces) return true;
	return !!(match(dev, /^(br-lan|wlan|phy|ath|ra|ap)/));
};

export function discover_devices(cursor) {
	let c = cursor || uci.cursor();
	let lan_ifaces = get_allowed_lan_devs(c);
	let by_mac = {};
	let ensure = function(mac) {
		if (!by_mac[mac]) {
			by_mac[mac] = {
				mac: mac,
				hostname: '',
				ips: [],
				ipv6s: [],
				online: false,
				iface: '',
				sources: []
			};
		}
		return by_mac[mac];
	};
	let add_ip = function(dev, ip) {
		if (!ip || ip === '*') return;
		if (index(ip, ':') >= 0) {
			if (!(ip in dev.ipv6s)) push(dev.ipv6s, ip);
		} else {
			if (!(ip in dev.ips)) push(dev.ips, ip);
		}
	};

	// Only include devices to which this router assigned an IP (static DHCP or active DHCP lease).
	// Pass-through / switch-only devices seen only in ARP/neighbor tables are intentionally ignored.
	for (let h in parse_uci_static_hosts(c)) {
		let d = ensure(h.mac);
		if (h.hostname && !d.hostname) d.hostname = h.hostname;
		add_ip(d, h.ip);
		if (!('uci' in d.sources)) push(d.sources, 'uci');
	}

	for (let l in parse_dhcp_leases()) {
		let d = ensure(l.mac);
		if (l.hostname) d.hostname = l.hostname;
		add_ip(d, l.ip);
		d.online = true;
		if (!('dhcp' in d.sources)) push(d.sources, 'dhcp');
	}

	// Enrich online/interface/IPv6 state from ip neigh ONLY for already-assigned LAN/Wi-Fi devices
	for (let n in parse_ip_neigh()) {
		if (!is_lan_or_wifi_dev(n.dev, lan_ifaces))
			continue;
		let d = by_mac[n.mac];
		if (!d) continue;
		add_ip(d, n.ip);
		if (n.online) d.online = true;
		if (n.dev) d.iface = n.dev;
		if (!('neigh' in d.sources)) push(d.sources, 'neigh');
	}

	let out = [];
	for (let mac, dev in by_mac) {
		dev.ip = (length(dev.ips) > 0) ? dev.ips[0] : ((length(dev.ipv6s) > 0) ? dev.ipv6s[0] : '');
		dev.display_name = dev.hostname || dev.ip || dev.mac;
		push(out, dev);
	}
	sort(out, function(a, b) {
		if (a.online != b.online) return a.online ? -1 : 1;
		return (a.display_name < b.display_name) ? -1 : ((a.display_name > b.display_name) ? 1 : 0);
	});
	return out;
};

export function list_groups(cursor) {
	let c = cursor || uci.cursor();
	c.load('wrtguard');
	let all = c.get_all('wrtguard') || {};
	let groups = [];
	for (let id, sec in all) {
		if (sec['.type'] === 'group') {
			push(groups, {
				id: id,
				name: sec.name || id,
				members: split_list(sec.members)
			});
		}
	}
	return groups;
};

// Resolve a rule's target_type + targets into concrete MACs and IPs
export function resolve_rule_targets(rule, devices, groups_map) {
	let macs = [];
	let ips_v4 = [];
	let ips_v6 = [];
	let seen_mac = {};
	let seen_v4 = {};
	let seen_v6 = {};

	let add_mac = function(m) {
		if (m && !seen_mac[m]) {
			seen_mac[m] = true;
			push(macs, m);
		}
	};
	let add_ip = function(ip) {
		if (!ip) return;
		if (index(ip, ':') >= 0) {
			if (!seen_v6[ip]) { seen_v6[ip] = true; push(ips_v6, ip); }
		} else {
			if (!seen_v4[ip]) { seen_v4[ip] = true; push(ips_v4, ip); }
		}
	};

	let known_macs = {};
	let known_ips = {};
	for (let d in (devices || [])) {
		if (d.mac) known_macs[lc(d.mac)] = d;
		for (let ip4 in (d.ips || [])) known_ips[lc(ip4)] = d;
		for (let ip6 in (d.ipv6s || [])) known_ips[lc(ip6)] = d;
	}

	let match_token = function(tok) {
		let lt = lc(trim(tok));
		let mac_direct = validate_mac(lt);
		if (mac_direct) {
			let d = known_macs[mac_direct];
			if (d) {
				add_mac(mac_direct);
				for (let ip4 in (d.ips || [])) add_ip(ip4);
				for (let ip6 in (d.ipv6s || [])) add_ip(ip6);
			}
			return;
		}
		if (match(lt, /^\d+\.\d+\.\d+\.\d+(\/\d+)?$/) || index(lt, ':') >= 0) {
			if (index(lt, '/') >= 0) {
				add_ip(lt);
			} else if (known_ips[lt]) {
				add_ip(lt);
				add_mac(known_ips[lt].mac);
			}
			return;
		}
		// Match by hostname (case-insensitive)
		for (let d in devices) {
			if (d.hostname && lc(d.hostname) === lt) {
				add_mac(d.mac);
				for (let ip4 in d.ips) add_ip(ip4);
				for (let ip6 in d.ipv6s) add_ip(ip6);
			}
		}
	};

	for (let t in (rule.targets || [])) {
		if (rule.target_type === 'group') {
			let grp = groups_map[t];
			if (grp) {
				for (let m in grp.members) match_token(m);
			}
		} else {
			match_token(t);
		}
	}

	return {
		macs: macs,
		ips_v4: ips_v4,
		ips_v6: ips_v6
	};
};
