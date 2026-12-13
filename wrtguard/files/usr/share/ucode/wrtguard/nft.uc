'use strict';

import { lsdir, readfile, stat, unlink } from 'fs';
import * as uci from 'uci';
import {
	DNSMASQ_CONF, DNSMASQ_DIR, DNS_CACHE_FILE, NFT_FILE, RAM_DIR,
	ensure_dir, exec_capture, read_json, sanitize_id, split_list,
	to_bool, to_int, write_json_atomic, write_text_atomic
} from 'wrtguard.common';
import { DOH_DOMAINS, DOH_IPV4, DOH_IPV6, list_presets } from 'wrtguard.presets';
import { discover_devices, list_groups, resolve_rule_targets } from 'wrtguard.devices';
import { evaluate_rule_state, load_runtime } from 'wrtguard.stats';
import { validate_port_spec } from 'wrtguard.validate';
import { log_error, log_info, log_debug } from 'wrtguard.logger';

export function check_dnsmasq_nftset() {
	let res = exec_capture('dnsmasq -v');
	if (res.code != 0 || !res.output)
		return false;
	let tokens = split(res.output, /[ \t\r\n]+/);
	return ('nftset' in tokens) && !('no-nftset' in tokens);
};

export function get_lan_interfaces(cursor, settings) {
	let ifaces = [];
	if (settings && settings.lan_iface) {
		for (let i in split_list(settings.lan_iface)) {
			if (!(i in ifaces)) push(ifaces, i);
		}
	}
	let c = cursor || uci.cursor();
	c.load('network');
	let lan = c.get_all('network', 'lan');
	if (lan && lan.device) {
		if (!(lan.device in ifaces)) push(ifaces, lan.device);
	}
	if (length(ifaces) == 0)
		push(ifaces, 'br-lan');
	return ifaces;
};

export function load_rules(cursor) {
	let c = cursor || uci.cursor();
	c.load('wrtguard');
	let all = c.get_all('wrtguard') || {};
	let rules = [];

	for (let sec_name, sec in all) {
		if (sec['.type'] !== 'rule')
			continue;

		let scheds = [];
		for (let raw_s in split_list(sec.schedules)) {
			let m = match(raw_s, /^([1-7,]+)\|(\d{2}:\d{2})-(\d{2}:\d{2})$/);
			if (m) {
				let days = [];
				for (let d in split(m[1], ',')) push(days, int(d));
				push(scheds, { days: days, start: m[2], end: m[3] });
			}
		}

		push(rules, {
			id: sec_name,
			name: sec.name || sec_name,
			enabled: to_bool(sec.enabled, true),
			paused: to_bool(sec.paused, false),
			emergency_block: to_bool(sec.emergency_block, false),
			target_type: sec.target_type || 'hostname',
			targets: split_list(sec.targets),
			rule_type: sec.rule_type || 'preset',
			domains: split_list(sec.domains),
			regexes: (type(sec.regexes) === 'array') ? sec.regexes : split_list(sec.regexes),
			ips: split_list(sec.ips),
			ports: split_list(sec.ports),
			presets: split_list(sec.presets),
			schedules: scheds,
			daily_limit_min: to_int(sec.daily_limit_min, 0),
			doh_block: to_bool(sec.doh_block, true),
			dot_block: to_bool(sec.dot_block, true),
			quic_block: (sec.quic_block === 'all' || sec.quic_block === 'off') ? sec.quic_block : 'blocked'
		});
	}

	return rules;
};

// Expand rule domains/ips/ports including referenced presets
export function expand_rule_content(rule, presets_map) {
	let domains = [];
	let regexes = [];
	let ips_v4 = [];
	let ips_v6 = [];
	let ports = [];
	let seen_dom = {};
	let seen_re = {};
	let seen_v4 = {};
	let seen_v6 = {};
	let seen_port = {};

	let add_dom = function(d) {
		let ld = lc(trim(d));
		if (ld && !seen_dom[ld]) { seen_dom[ld] = true; push(domains, ld); }
	};
	let add_re = function(r) {
		if (r && !seen_re[r]) { seen_re[r] = true; push(regexes, r); }
	};
	let add_ip = function(ip) {
		let s = lc(trim(ip));
		if (!s) return;
		if (index(s, ':') >= 0) {
			if (!seen_v6[s]) { seen_v6[s] = true; push(ips_v6, s); }
		} else {
			if (!seen_v4[s]) { seen_v4[s] = true; push(ips_v4, s); }
		}
	};
	let add_port = function(p) {
		let parsed = validate_port_spec(p);
		if (parsed && !seen_port[parsed.raw]) {
			seen_port[parsed.raw] = true;
			push(ports, parsed);
		}
	};

	for (let pid in (rule.presets || [])) {
		let p = presets_map[pid];
		if (!p) continue;
		for (let d in (p.domains || [])) add_dom(d);
		for (let r in (p.regexes || [])) add_re(r);
		for (let ip in (p.ips || [])) add_ip(ip);
		for (let pt in (p.ports || [])) add_port(pt);
		// Scenarios may nest category presets
		for (let sub_pid in (p.presets || [])) {
			let sp = presets_map[sub_pid];
			if (!sp) continue;
			for (let d in (sp.domains || [])) add_dom(d);
			for (let r in (sp.regexes || [])) add_re(r);
			for (let ip in (sp.ips || [])) add_ip(ip);
			for (let pt in (sp.ports || [])) add_port(pt);
		}
	}

	for (let d in (rule.domains || [])) add_dom(d);
	for (let r in (rule.regexes || [])) add_re(r);
	for (let ip in (rule.ips || [])) add_ip(ip);
	for (let pt in (rule.ports || [])) add_port(pt);

	return {
		domains: domains,
		regexes: regexes,
		ips_v4: ips_v4,
		ips_v6: ips_v6,
		ports: ports
	};
};

// Preserve already-resolved nftset elements across atomic table rebuilds
function snapshot_existing_sets() {
	let snap = {};
	let res = exec_capture('nft -j list table inet wrtguard');
	if (res.code != 0 || !res.output)
		return snap;
	let doc;
	try {
		doc = json(res.output);
	} catch (e) {
		return snap;
	}
	if (!doc || type(doc.nftables) !== 'array')
		return snap;
	for (let item in doc.nftables) {
		if (item && item.set && item.set.name && type(item.set.elem) === 'array') {
			let vals = [];
			for (let el in item.set.elem) {
				if (type(el) === 'string') push(vals, el);
				else if (type(el) === 'object' && el.prefix)
					push(vals, el.prefix.addr + '/' + el.prefix.len);
			}
			snap[item.set.name] = vals;
		}
	}
	return snap;
};

// Lightweight domain pre-resolution (bounded count per cycle, accumulating in RAM)
export function resolve_domains_to_cache(domains_list, max_lookups, stale_sec) {
	let cache = read_json(DNS_CACHE_FILE, { domains: {} });
	if (!cache.domains) cache.domains = {};
	let now_ts = time();
	let limit = max_lookups || 80;
	let ttl_limit = (stale_sec != null && stale_sec > 0) ? stale_sec : 90;
	let count = 0;

	for (let dom in domains_list) {
		let entry = cache.domains[dom];
		if (entry && entry.ts && (now_ts - entry.ts) < ttl_limit)
			continue;
		if (count >= limit)
			break;
		count++;
		let res = exec_capture('nslookup ' + dom + ' 127.0.0.1');
		let v4 = (entry && type(entry.v4) === 'array') ? [...entry.v4] : [];
		let v6 = (entry && type(entry.v6) === 'array') ? [...entry.v6] : [];
		if (res.code == 0 && res.output) {
			let after_name = false;
			for (let line in split(res.output, '\n')) {
				if (index(line, 'Name:') >= 0) after_name = true;
				if (!after_name) continue;
				let m = match(line, /Address(\s+\d+)?:\s+([0-9a-fA-F.:]+)/);
				if (m) {
					let addr = m[2];
					if (index(addr, ':') >= 0) {
						if (!(addr in v6)) push(v6, addr);
					} else {
						if (!(addr in v4)) push(v4, addr);
					}
				}
			}
		}
		if (length(v4) > 24) v4 = slice(v4, length(v4) - 24);
		if (length(v6) > 24) v6 = slice(v6, length(v6) - 24);
		cache.domains[dom] = { v4: v4, v6: v6, ts: now_ts };
	}

	ensure_dir(RAM_DIR);
	write_json_atomic(DNS_CACHE_FILE, cache);
	return cache;
};

function fmt_set_elems(arr) {
	if (!arr || length(arr) == 0) return '';
	return 'elements = { ' + join(', ', arr) + ' }';
};

function merge_unique(a, b) {
	let seen = {};
	let out = [];
	for (let arr in [a, b]) {
		if (!arr) continue;
		for (let item in arr) {
			if (item && !seen[item]) {
				seen[item] = true;
				push(out, item);
			}
		}
	}
	return out;
};

// Match cached domains against regexes so regex rules populate nftsets immediately
function match_regex_domains(regexes, cache) {
	let matched_v4 = [];
	let matched_v6 = [];
	if (!regexes || length(regexes) == 0 || !cache || !cache.domains)
		return { v4: matched_v4, v6: matched_v6 };

	let compiled = [];
	for (let r in regexes) {
		try {
			push(compiled, regexp(r, 'i'));
		} catch (e) {}
	}
	for (let dom, info in cache.domains) {
		for (let re in compiled) {
			if (match(dom, re)) {
				for (let ip4 in (info.v4 || [])) push(matched_v4, ip4);
				for (let ip6 in (info.v6 || [])) push(matched_v6, ip6);
				break;
			}
		}
	}
	return { v4: matched_v4, v6: matched_v6 };
};

function get_dnsmasq_conf_dirs(cursor) {
	let dirs = [];
	let add_dir = function(d) {
		if (!d) return;
		let clean = replace(trim('' + d), /\/+$/, '');
		if (clean && !(clean in dirs)) push(dirs, clean);
	};

	// 1. Active generated dnsmasq configs in /var/etc (OpenWrt 24/25 uses /tmp/dnsmasq.<cfg>.d)
	let var_files = lsdir('/var/etc');
	if (var_files) {
		for (let fn in var_files) {
			if (!match(fn, /^dnsmasq\.conf\./)) continue;
			let raw = readfile('/var/etc/' + fn);
			if (!raw) continue;
			for (let line in split(raw, '\n')) {
				let t = trim(line);
				let m = match(t, /^conf-dir=([^,]+)/);
				if (m) add_dir(m[1]);
			}
		}
	}

	// 2. UCI dhcp.@dnsmasq[*].confdir
	let c = cursor || uci.cursor();
	c.load('dhcp');
	let all_dhcp = c.get_all('dhcp') || {};
	for (let k, sec in all_dhcp) {
		if (sec['.type'] === 'dnsmasq' && sec.confdir)
			add_dir(sec.confdir);
	}

	// 3. Existing /tmp/dnsmasq*.d directories
	let tmp_entries = lsdir('/tmp');
	if (tmp_entries) {
		for (let dn in tmp_entries) {
			if (!match(dn, /^dnsmasq(\.[^.]+)?\.d$/)) continue;
			let full = '/tmp/' + dn;
			if (lsdir(full) != null) add_dir(full);
		}
	}

	if (length(dirs) == 0)
		add_dir(DNSMASQ_DIR);
	return dirs;
};

function remove_dnsmasq_dropins(dirs) {
	let removed = false;
	let check_dirs = [...(dirs || [])];
	if (!(DNSMASQ_DIR in check_dirs)) push(check_dirs, DNSMASQ_DIR);
	for (let dir in check_dirs) {
		let p = dir + '/wrtguard.conf';
		if (stat(p)) {
			unlink(p);
			removed = true;
		}
	}
	return removed;
};

function validate_dnsmasq_config(dirs) {
	let tested = false;
	let var_files = lsdir('/var/etc');
	if (var_files) {
		for (let fn in var_files) {
			if (!match(fn, /^dnsmasq\.conf\./)) continue;
			tested = true;
			let tr = exec_capture('dnsmasq --test --conf-file=/var/etc/' + fn);
			if (tr.code != 0)
				return { ok: false, error: tr.output || 'dnsmasq --test failed' };
		}
	}
	if (!tested) {
		for (let dir in (dirs || [])) {
			let tr = exec_capture('dnsmasq --test --conf-dir=' + dir);
			if (tr.code != 0)
				return { ok: false, error: tr.output || 'dnsmasq --test failed' };
		}
	}
	return { ok: true };
};

function write_dnsmasq_dropin(dns_lines, cursor) {
	let has_nftset = check_dnsmasq_nftset();
	let dirs = get_dnsmasq_conf_dirs(cursor);
	if (!has_nftset || length(dns_lines) == 0) {
		if (remove_dnsmasq_dropins(dirs))
			exec_capture('/etc/init.d/dnsmasq restart');
		return false;
	}

	let content = '# Managed by WrtGuard - do not edit manually\n' + join('\n', dns_lines) + '\n';
	let changed = false;
	for (let dir in dirs) {
		let path = dir + '/wrtguard.conf';
		let existing = readfile(path);
		if (existing !== content) {
			ensure_dir(dir);
			write_text_atomic(path, content);
			changed = true;
		}
	}
	if (!changed)
		return true;

	let chk = validate_dnsmasq_config(dirs);
	if (!chk.ok) {
		remove_dnsmasq_dropins(dirs);
		log_error('nft', 'dnsmasq config validation failed, removed drop-in: ' + chk.error);
		return false;
	}

	log_info('nft', 'Updated dnsmasq nftset drop-in in ' + join(', ', dirs));
	exec_capture('/etc/init.d/dnsmasq restart');
	return true;
};

export function stop_firewall() {
	exec_capture('nft delete table inet wrtguard');
	if (remove_dnsmasq_dropins(get_dnsmasq_conf_dirs()))
		exec_capture('/etc/init.d/dnsmasq restart');
	log_info('nft', 'Firewall rules stopped and table deleted');
	return true;
};

export function apply_firewall(opts) {
	let o = opts || {};
	let cursor = uci.cursor();
	cursor.load('wrtguard');
	let cfg = cursor.get_all('wrtguard', 'settings') || {};
	let enabled = to_bool(cfg.enabled, true);

	if (!enabled) {
		stop_firewall();
		return { ok: true, active: false, rules_applied: 0 };
	}

	let settings = {
		dns_intercept: to_bool(cfg.dns_intercept, true),
		block_doh: to_bool(cfg.block_doh, true),
		block_dot: to_bool(cfg.block_dot, true),
		block_quic: (cfg.block_quic === 'all' || cfg.block_quic === 'off') ? cfg.block_quic : 'blocked',
		forkop_compat: to_bool(cfg.forkop_compat, true),
		lan_iface: cfg.lan_iface || 'br-lan'
	};

	let lan_ifaces = get_lan_interfaces(cursor, settings);
	let presets_data = list_presets(cursor);
	let devices = discover_devices(cursor);
	let groups = list_groups(cursor);
	let groups_map = {};
	for (let g in groups) groups_map[g.id] = g;

	let rules = load_rules(cursor);
	let rt = load_runtime();
	let now_ts = time();

	let existing_sets = snapshot_existing_sets();

function filter_host_ips(arr) {
	let out = [];
	for (let ip in (arr || [])) {
		if (ip && index(ip, '/') < 0) push(out, ip);
	}
	return out;
};

	// Collect all unique domains for dnsmasq nftset + cache pre-resolution (rule domains FIRST!)
	let all_domains = [];
	let expanded_rules = [];

	for (let rule in rules) {
		if (!rule.enabled) continue;
		let targets = resolve_rule_targets(rule, devices, groups_map);
		let content = expand_rule_content(rule, presets_data.map);
		let state = evaluate_rule_state(rule, rt.rules[rule.id], now_ts);
		for (let d in content.domains) {
			if (!(d in all_domains)) push(all_domains, d);
		}
		push(expanded_rules, {
			rule: rule,
			targets: targets,
			content: content,
			state: state,
			sid: sanitize_id(rule.id)
		});
	}
	for (let dd in DOH_DOMAINS) {
		if (!(dd in all_domains)) push(all_domains, dd);
	}

	let dns_cache = resolve_domains_to_cache(all_domains, o.quick ? 40 : 140, 90);

	// Build nftables script
	let lines = [];
	push(lines, '#!/usr/sbin/nft -f');
	push(lines, 'table inet wrtguard');
	push(lines, 'delete table inet wrtguard');
	push(lines, 'table inet wrtguard {');

	// LAN interface set & private local nets set (prevents breaking router admin/LAN)
	push(lines, '\tset lan_ifaces {');
	push(lines, '\t\ttype ifname');
	push(lines, '\t\telements = { ' + join(', ', map(lan_ifaces, function(x) { return '"' + x + '"'; })) + ' }');
	push(lines, '\t}');

	push(lines, '\tset local_nets_v4 {');
	push(lines, '\t\ttype ipv4_addr');
	push(lines, '\t\tflags interval');
	push(lines, '\t\telements = { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 127.0.0.0/8, 224.0.0.0/4, 255.255.255.255 }');
	push(lines, '\t}');

	push(lines, '\tset local_nets_v6 {');
	push(lines, '\t\ttype ipv6_addr');
	push(lines, '\t\tflags interval');
	push(lines, '\t\telements = { ::1, fe80::/10, fc00::/7, ff00::/8 }');
	push(lines, '\t}');

	// DoH resolver sets (keep plain host sets without flags interval for full dnsmasq nftset compatibility)
	let doh_v4_elems = filter_host_ips(DOH_IPV4);
	let doh_v6_elems = filter_host_ips(DOH_IPV6);
	for (let d in DOH_DOMAINS) {
		let ce = dns_cache.domains[d];
		if (ce) {
			doh_v4_elems = merge_unique(doh_v4_elems, filter_host_ips(ce.v4));
			doh_v6_elems = merge_unique(doh_v6_elems, filter_host_ips(ce.v6));
		}
	}
	doh_v4_elems = merge_unique(doh_v4_elems, filter_host_ips(existing_sets['doh_v4']));
	doh_v6_elems = merge_unique(doh_v6_elems, filter_host_ips(existing_sets['doh_v6']));

	push(lines, '\tset doh_v4 {');
	push(lines, '\t\ttype ipv4_addr');
	if (length(doh_v4_elems) > 0) push(lines, '\t\t' + fmt_set_elems(doh_v4_elems));
	push(lines, '\t}');

	push(lines, '\tset doh_v6 {');
	push(lines, '\t\ttype ipv6_addr');
	if (length(doh_v6_elems) > 0) push(lines, '\t\t' + fmt_set_elems(doh_v6_elems));
	push(lines, '\t}');

	let domain_targets = {};
	for (let dd in DOH_DOMAINS) {
		domain_targets[dd] = ['4#inet#wrtguard#doh_v4', '6#inet#wrtguard#doh_v6'];
	}

	let dns_macs = [];
	let dns_v4s = [];
	let dns_v6s = [];
	let doh_macs = [];
	let doh_v4s = [];
	let doh_v6s = [];
	let dot_macs = [];
	let dot_v4s = [];
	let dot_v6s = [];
	let quic_all_macs = [];
	let quic_all_v4s = [];
	let quic_all_v6s = [];

	let prerouting_rules = [];
	let forward_rules = [];
	let acct_rules = [];
	let controlled_macs = [];

	for (let er in expanded_rules) {
		let r = er.rule;
		let sid = er.sid;
		let t = er.targets;
		let c = er.content;
		let st = er.state;

		let has_targets = (length(t.macs) > 0 || length(t.ips_v4) > 0 || length(t.ips_v6) > 0);
		if (!has_targets) continue;
		controlled_macs = merge_unique(controlled_macs, t.macs);

		// Source sets per rule
		let src_mac_set = 'src_' + sid + '_mac';
		let src_v4_set = 'src_' + sid + '_v4';
		let src_v6_set = 'src_' + sid + '_v6';

		if (length(t.macs) > 0) {
			push(lines, '\tset ' + src_mac_set + ' {');
			push(lines, '\t\ttype ether_addr');
			push(lines, '\t\t' + fmt_set_elems(t.macs));
			push(lines, '\t}');
		}
		if (length(t.ips_v4) > 0) {
			push(lines, '\tset ' + src_v4_set + ' {');
			push(lines, '\t\ttype ipv4_addr');
			push(lines, '\t\tflags interval');
			push(lines, '\t\t' + fmt_set_elems(t.ips_v4));
			push(lines, '\t}');
		}
		if (length(t.ips_v6) > 0) {
			push(lines, '\tset ' + src_v6_set + ' {');
			push(lines, '\t\ttype ipv6_addr');
			push(lines, '\t\tflags interval');
			push(lines, '\t\t' + fmt_set_elems(t.ips_v6));
			push(lines, '\t}');
		}

		// Register anti-bypass targets whenever rule uses domain/regex/preset or is actively blocking
		let needs_dns_guard = (r.rule_type !== 'ip_port' || length(c.domains) > 0 || length(c.regexes) > 0);
		if (needs_dns_guard && settings.dns_intercept) {
			dns_macs = merge_unique(dns_macs, t.macs);
			dns_v4s = merge_unique(dns_v4s, t.ips_v4);
			dns_v6s = merge_unique(dns_v6s, t.ips_v6);
		}
		if (needs_dns_guard && settings.block_doh && r.doh_block) {
			doh_macs = merge_unique(doh_macs, t.macs);
			doh_v4s = merge_unique(doh_v4s, t.ips_v4);
			doh_v6s = merge_unique(doh_v6s, t.ips_v6);
		}
		if (needs_dns_guard && settings.block_dot && r.dot_block) {
			dot_macs = merge_unique(dot_macs, t.macs);
			dot_v4s = merge_unique(dot_v4s, t.ips_v4);
			dot_v6s = merge_unique(dot_v6s, t.ips_v6);
		}
		let eff_quic = (r.quic_block !== 'blocked') ? r.quic_block : settings.block_quic;
		if (needs_dns_guard && eff_quic === 'all' && st.blocking) {
			quic_all_macs = merge_unique(quic_all_macs, t.macs);
			quic_all_v4s = merge_unique(quic_all_v4s, t.ips_v4);
			quic_all_v6s = merge_unique(quic_all_v6s, t.ips_v6);
		}

		let is_full = (r.rule_type === 'full_block' || st.status === 'emergency');
		let has_dyn_dst = (length(c.domains) > 0 || length(c.regexes) > 0);
		let has_cidr_v4 = (length(c.ips_v4) > 0);
		let has_cidr_v6 = (length(c.ips_v6) > 0);

		let dst_v4_set = 'dst_' + sid + '_v4';
		let dst_v6_set = 'dst_' + sid + '_v6';
		let dst_cidr_v4_set = 'dst_cidr_' + sid + '_v4';
		let dst_cidr_v6_set = 'dst_cidr_' + sid + '_v6';

		let resolved_v4 = [];
		let resolved_v6 = [];
		for (let dom in c.domains) {
			let ce = dns_cache.domains[dom];
			if (ce) {
				resolved_v4 = merge_unique(resolved_v4, filter_host_ips(ce.v4));
				resolved_v6 = merge_unique(resolved_v6, filter_host_ips(ce.v6));
			}
			if (!is_full) {
				if (!domain_targets[dom]) domain_targets[dom] = [];
				push(domain_targets[dom], '4#inet#wrtguard#' + dst_v4_set);
				push(domain_targets[dom], '6#inet#wrtguard#' + dst_v6_set);
			}
		}
		if (length(c.regexes) > 0) {
			let rxm = match_regex_domains(c.regexes, dns_cache);
			resolved_v4 = merge_unique(resolved_v4, filter_host_ips(rxm.v4));
			resolved_v6 = merge_unique(resolved_v6, filter_host_ips(rxm.v6));
		}
		resolved_v4 = merge_unique(resolved_v4, filter_host_ips(existing_sets[dst_v4_set]));
		resolved_v6 = merge_unique(resolved_v6, filter_host_ips(existing_sets[dst_v6_set]));

		if (!is_full && has_dyn_dst) {
			// Dynamic host sets (no flags interval so dnsmasq nftset works reliably)
			push(lines, '\tset ' + dst_v4_set + ' {');
			push(lines, '\t\ttype ipv4_addr');
			if (length(resolved_v4) > 0) push(lines, '\t\t' + fmt_set_elems(resolved_v4));
			push(lines, '\t}');

			push(lines, '\tset ' + dst_v6_set + ' {');
			push(lines, '\t\ttype ipv6_addr');
			if (length(resolved_v6) > 0) push(lines, '\t\t' + fmt_set_elems(resolved_v6));
			push(lines, '\t}');
		}
		if (!is_full && has_cidr_v4) {
			push(lines, '\tset ' + dst_cidr_v4_set + ' {');
			push(lines, '\t\ttype ipv4_addr');
			push(lines, '\t\tflags interval');
			push(lines, '\t\tauto-merge');
			push(lines, '\t\t' + fmt_set_elems(c.ips_v4));
			push(lines, '\t}');
		}
		if (!is_full && has_cidr_v6) {
			push(lines, '\tset ' + dst_cidr_v6_set + ' {');
			push(lines, '\t\ttype ipv6_addr');
			push(lines, '\t\tflags interval');
			push(lines, '\t\tauto-merge');
			push(lines, '\t\t' + fmt_set_elems(c.ips_v6));
			push(lines, '\t}');
		}

		// Build source predicates with address-family tag so IPv4 and IPv6 predicates never mix
		let src_preds = [];
		if (length(t.macs) > 0) push(src_preds, { expr: 'ether saddr @' + src_mac_set, family: 'any' });
		if (length(t.ips_v4) > 0) push(src_preds, { expr: 'ip saddr @' + src_v4_set, family: 'v4' });
		if (length(t.ips_v6) > 0) push(src_preds, { expr: 'ip6 saddr @' + src_v6_set, family: 'v6' });

		let fwd_preds = [];
		if (length(t.ips_v4) > 0) push(fwd_preds, { expr: 'ip saddr @' + src_v4_set, family: 'v4' });
		if (length(t.ips_v6) > 0) push(fwd_preds, { expr: 'ip6 saddr @' + src_v6_set, family: 'v6' });

		if (st.blocking) {
			for (let sp in src_preds) {
				if (is_full) {
					if (sp.family === 'any' || sp.family === 'v4')
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' meta nfproto ipv4 jump full_block_v4 comment "wg_blk:' + r.id + '"');
					if (sp.family === 'any' || sp.family === 'v6')
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' meta nfproto ipv6 jump full_block_v6 comment "wg_blk:' + r.id + '"');
				} else {
					if ((sp.family === 'any' || sp.family === 'v4') && has_dyn_dst)
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip daddr @' + dst_v4_set + ' counter drop comment "wg_blk:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v4') && has_cidr_v4)
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip daddr @' + dst_cidr_v4_set + ' counter drop comment "wg_blk:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v6') && has_dyn_dst)
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip6 daddr @' + dst_v6_set + ' counter drop comment "wg_blk:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v6') && has_cidr_v6)
						push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip6 daddr @' + dst_cidr_v6_set + ' counter drop comment "wg_blk:' + r.id + '"');
					for (let pt in c.ports) {
						let pexpr = (pt.start == pt.end) ? ('' + pt.start) : sprintf('%d-%d', pt.start, pt.end);
						if (pt.proto === 'tcp' || pt.proto === 'both' || pt.proto === 'any')
							push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' tcp dport ' + pexpr + ' counter drop comment "wg_blk:' + r.id + '"');
						if (pt.proto === 'udp' || pt.proto === 'both' || pt.proto === 'any')
							push(prerouting_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' udp dport ' + pexpr + ' counter drop comment "wg_blk:' + r.id + '"');
					}
				}
			}
			for (let fp in fwd_preds) {
				if (is_full) {
					push(forward_rules, '\t\tiifname @lan_ifaces oifname != @lan_ifaces ' + fp.expr + ' counter drop comment "wg_fwd:' + r.id + '"');
				} else {
					if ((fp.family === 'any' || fp.family === 'v4') && has_dyn_dst)
						push(forward_rules, '\t\tiifname @lan_ifaces oifname != @lan_ifaces ' + fp.expr + ' ip daddr @' + dst_v4_set + ' counter drop comment "wg_fwd:' + r.id + '"');
					if ((fp.family === 'any' || fp.family === 'v4') && has_cidr_v4)
						push(forward_rules, '\t\tiifname @lan_ifaces oifname != @lan_ifaces ' + fp.expr + ' ip daddr @' + dst_cidr_v4_set + ' counter drop comment "wg_fwd:' + r.id + '"');
					if ((fp.family === 'any' || fp.family === 'v6') && has_dyn_dst)
						push(forward_rules, '\t\tiifname @lan_ifaces oifname != @lan_ifaces ' + fp.expr + ' ip6 daddr @' + dst_v6_set + ' counter drop comment "wg_fwd:' + r.id + '"');
					if ((fp.family === 'any' || fp.family === 'v6') && has_cidr_v6)
						push(forward_rules, '\t\tiifname @lan_ifaces oifname != @lan_ifaces ' + fp.expr + ' ip6 daddr @' + dst_cidr_v6_set + ' counter drop comment "wg_fwd:' + r.id + '"');
				}
			}
		} else {
			// Rule is currently allowed: attach accounting counters in acct_guard (prerouting -175, before forkop TPROXY)
			for (let sp in src_preds) {
				if (is_full) {
					if (sp.family === 'any' || sp.family === 'v4')
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip daddr != @local_nets_v4 counter comment "wg_acct:' + r.id + '"');
					if (sp.family === 'any' || sp.family === 'v6')
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip6 daddr != @local_nets_v6 counter comment "wg_acct:' + r.id + '"');
				} else {
					if ((sp.family === 'any' || sp.family === 'v4') && has_dyn_dst)
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip daddr @' + dst_v4_set + ' counter comment "wg_acct:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v4') && has_cidr_v4)
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip daddr @' + dst_cidr_v4_set + ' counter comment "wg_acct:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v6') && has_dyn_dst)
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip6 daddr @' + dst_v6_set + ' counter comment "wg_acct:' + r.id + '"');
					if ((sp.family === 'any' || sp.family === 'v6') && has_cidr_v6)
						push(acct_rules, '\t\tiifname @lan_ifaces ' + sp.expr + ' ip6 daddr @' + dst_cidr_v6_set + ' counter comment "wg_acct:' + r.id + '"');
				}
			}
		}
	}

	// General internet accounting counters ONLY for controlled devices that have active rules
	for (let mac in controlled_macs) {
		push(acct_rules, '\t\tiifname @lan_ifaces ether saddr ' + mac + ' ip daddr != @local_nets_v4 counter comment "wg_dev:' + mac + '"');
		push(acct_rules, '\t\tiifname @lan_ifaces ether saddr ' + mac + ' ip6 daddr != @local_nets_v6 counter comment "wg_dev:' + mac + '"');
	}

	// Emit helper sets for DNS / DoH / DoT / QUIC anti-bypass
	let emit_set = function(name, type_decl, elems, has_flags) {
		push(lines, '\tset ' + name + ' {');
		push(lines, '\t\ttype ' + type_decl);
		if (has_flags) push(lines, '\t\tflags interval');
		push(lines, '\t\t' + fmt_set_elems(elems));
		push(lines, '\t}');
	};

	if (length(dns_macs) > 0) emit_set('dns_mac', 'ether_addr', dns_macs, false);
	if (length(dns_v4s) > 0) emit_set('dns_v4', 'ipv4_addr', dns_v4s, true);
	if (length(dns_v6s) > 0) emit_set('dns_v6', 'ipv6_addr', dns_v6s, true);

	if (length(doh_macs) > 0) emit_set('doh_mac', 'ether_addr', doh_macs, false);
	if (length(doh_v4s) > 0) emit_set('doh_src_v4', 'ipv4_addr', doh_v4s, true);
	if (length(doh_v6s) > 0) emit_set('doh_src_v6', 'ipv6_addr', doh_v6s, true);

	if (length(dot_macs) > 0) emit_set('dot_mac', 'ether_addr', dot_macs, false);
	if (length(dot_v4s) > 0) emit_set('dot_src_v4', 'ipv4_addr', dot_v4s, true);
	if (length(dot_v6s) > 0) emit_set('dot_src_v6', 'ipv6_addr', dot_v6s, true);

	if (length(quic_all_macs) > 0) emit_set('quic_mac', 'ether_addr', quic_all_macs, false);
	if (length(quic_all_v4s) > 0) emit_set('quic_v4', 'ipv4_addr', quic_all_v4s, true);
	if (length(quic_all_v6s) > 0) emit_set('quic_v6', 'ipv6_addr', quic_all_v6s, true);

	// Helper chains for full internet block (preserving LAN, DHCP, DNS, IPv6 ND)
	push(lines, '\tchain full_block_v4 {');
	push(lines, '\t\tip daddr @local_nets_v4 return');
	push(lines, '\t\tudp dport { 53, 67, 68 } return');
	push(lines, '\t\ttcp dport 53 return');
	push(lines, '\t\tcounter drop');
	push(lines, '\t}');

	push(lines, '\tchain full_block_v6 {');
	push(lines, '\t\tip6 daddr @local_nets_v6 return');
	push(lines, '\t\tudp dport { 53, 546, 547 } return');
	push(lines, '\t\ttcp dport 53 return');
	push(lines, '\t\ticmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-solicit, nd-router-advert } return');
	push(lines, '\t\tcounter drop');
	push(lines, '\t}');

	// Chain 1: prerouting_guard (priority -180: after conntrack -200, BEFORE forkop mangle -150 and dstnat -100)
	push(lines, '\tchain prerouting_guard {');
	push(lines, '\t\ttype filter hook prerouting priority -180; policy accept;');
	if (length(doh_macs) > 0) {
		push(lines, '\t\tiifname @lan_ifaces ether saddr @doh_mac ip daddr @doh_v4 tcp dport 443 counter drop comment "wg_doh"');
		push(lines, '\t\tiifname @lan_ifaces ether saddr @doh_mac ip daddr @doh_v4 udp dport 443 counter drop comment "wg_doh"');
		push(lines, '\t\tiifname @lan_ifaces ether saddr @doh_mac ip6 daddr @doh_v6 tcp dport 443 counter drop comment "wg_doh"');
		push(lines, '\t\tiifname @lan_ifaces ether saddr @doh_mac ip6 daddr @doh_v6 udp dport 443 counter drop comment "wg_doh"');
	}
	if (length(doh_v4s) > 0) {
		push(lines, '\t\tiifname @lan_ifaces ip saddr @doh_src_v4 ip daddr @doh_v4 tcp dport 443 counter drop comment "wg_doh"');
		push(lines, '\t\tiifname @lan_ifaces ip saddr @doh_src_v4 ip daddr @doh_v4 udp dport 443 counter drop comment "wg_doh"');
	}
	if (length(doh_v6s) > 0) {
		push(lines, '\t\tiifname @lan_ifaces ip6 saddr @doh_src_v6 ip6 daddr @doh_v6 tcp dport 443 counter drop comment "wg_doh"');
		push(lines, '\t\tiifname @lan_ifaces ip6 saddr @doh_src_v6 ip6 daddr @doh_v6 udp dport 443 counter drop comment "wg_doh"');
	}
	if (length(dot_macs) > 0)
		push(lines, '\t\tiifname @lan_ifaces ether saddr @dot_mac tcp dport 853 counter drop comment "wg_dot"');
	if (length(dot_v4s) > 0)
		push(lines, '\t\tiifname @lan_ifaces ip saddr @dot_src_v4 tcp dport 853 counter drop comment "wg_dot"');
	if (length(dot_v6s) > 0)
		push(lines, '\t\tiifname @lan_ifaces ip6 saddr @dot_src_v6 tcp dport 853 counter drop comment "wg_dot"');
	if (length(quic_all_macs) > 0)
		push(lines, '\t\tiifname @lan_ifaces ether saddr @quic_mac udp dport 443 counter drop comment "wg_quic"');
	if (length(quic_all_v4s) > 0)
		push(lines, '\t\tiifname @lan_ifaces ip saddr @quic_v4 udp dport 443 counter drop comment "wg_quic"');
	if (length(quic_all_v6s) > 0)
		push(lines, '\t\tiifname @lan_ifaces ip6 saddr @quic_v6 udp dport 443 counter drop comment "wg_quic"');
	for (let pr in prerouting_rules) push(lines, pr);
	push(lines, '\t}');

	let tables_chk = exec_capture('nft list tables').output || '';
	let has_forkop = !!(
		stat('/etc/init.d/forkop') || stat('/usr/bin/forkop') || stat('/usr/lib/forkop') ||
		index(tables_chk, 'forkop') >= 0 || index(tables_chk, 'Forkop') >= 0 || index(tables_chk, 'podkop') >= 0
	);
	let dns_nat_prio_line = (settings.forkop_compat && has_forkop)
		? '\t\ttype nat hook prerouting priority -90; policy accept;'
		: '\t\ttype nat hook prerouting priority -120; policy accept;';

	// Chain 2: dns_nat (runs after forkop dstnat when forkop is active to avoid DNS conflicts; intercepts external port 53 ONLY for controlled devices)
	if (length(dns_macs) > 0 || length(dns_v4s) > 0 || length(dns_v6s) > 0) {
		push(lines, '\tchain dns_nat {');
		push(lines, dns_nat_prio_line);
		if (length(dns_macs) > 0) {
			push(lines, '\t\tiifname @lan_ifaces ether saddr @dns_mac ip daddr != @local_nets_v4 udp dport 53 counter redirect to :53 comment "wg_dns"');
			push(lines, '\t\tiifname @lan_ifaces ether saddr @dns_mac ip daddr != @local_nets_v4 tcp dport 53 counter redirect to :53 comment "wg_dns"');
			push(lines, '\t\tiifname @lan_ifaces ether saddr @dns_mac ip6 daddr != @local_nets_v6 udp dport 53 counter redirect to :53 comment "wg_dns"');
			push(lines, '\t\tiifname @lan_ifaces ether saddr @dns_mac ip6 daddr != @local_nets_v6 tcp dport 53 counter redirect to :53 comment "wg_dns"');
		}
		if (length(dns_v4s) > 0) {
			push(lines, '\t\tiifname @lan_ifaces ip saddr @dns_v4 ip daddr != @local_nets_v4 udp dport 53 counter redirect to :53 comment "wg_dns"');
			push(lines, '\t\tiifname @lan_ifaces ip saddr @dns_v4 ip daddr != @local_nets_v4 tcp dport 53 counter redirect to :53 comment "wg_dns"');
		}
		if (length(dns_v6s) > 0) {
			push(lines, '\t\tiifname @lan_ifaces ip6 saddr @dns_v6 ip6 daddr != @local_nets_v6 udp dport 53 counter redirect to :53 comment "wg_dns"');
			push(lines, '\t\tiifname @lan_ifaces ip6 saddr @dns_v6 ip6 daddr != @local_nets_v6 tcp dport 53 counter redirect to :53 comment "wg_dns"');
		}
		push(lines, '\t}');
	}

	// Chain 3: acct_guard (priority -175: counts active traffic before forkop TPROXY/mangle -150)
	push(lines, '\tchain acct_guard {');
	push(lines, '\t\ttype filter hook prerouting priority -175; policy accept;');
	for (let ar in acct_rules) push(lines, ar);
	push(lines, '\t}');

	// Chain 4: forward_guard (priority -10: defense-in-depth before fw4 forward 0)
	push(lines, '\tchain forward_guard {');
	push(lines, '\t\ttype filter hook forward priority -10; policy accept;');
	for (let fr in forward_rules) push(lines, fr);
	push(lines, '\t}');

	push(lines, '}');

	// Write dnsmasq nftset drop-in first so sets exist when dnsmasq resolves
	ensure_dir(RAM_DIR);
	write_text_atomic(NFT_FILE, join('\n', lines) + '\n');

	// Atomic syntax validation BEFORE touching kernel table
	let chk = exec_capture('nft -c -f ' + NFT_FILE);
	if (chk.code != 0) {
		log_error('nft', 'nft validation failed: ' + chk.output);
		return {
			ok: false,
			error: 'nft validation failed: ' + chk.output
		};
	}

	let app = exec_capture('nft -f ' + NFT_FILE);
	if (app.code != 0) {
		log_error('nft', 'nft apply failed: ' + app.output);
		return {
			ok: false,
			error: 'nft apply failed: ' + app.output
		};
	}

	let dns_lines = [];
	let dom_keys = keys(domain_targets);
	sort(dom_keys);
	for (let dk in dom_keys) {
		let unique_sets = merge_unique(domain_targets[dk], []);
		push(dns_lines, 'nftset=/' + dk + '/' + join(',', unique_sets));
	}

	write_dnsmasq_dropin(dns_lines, cursor);
	log_info('nft', sprintf('Applied firewall ruleset (%d active rules, quick=%s)', length(expanded_rules), o.quick ? 'true' : 'false'));

	return {
		ok: true,
		active: true,
		rules_applied: length(expanded_rules),
		dnsmasq_nftset: check_dnsmasq_nftset()
	};
};

// Incrementally refresh dynamic DNS nftsets without tearing down table or restarting dnsmasq
export function refresh_dns_elements(cursor, max_lookups) {
	let c = cursor || uci.cursor();
	c.load('wrtguard');
	let cfg = c.get_all('wrtguard', 'settings') || {};
	if (!to_bool(cfg.enabled, true))
		return 0;

	let presets_data = list_presets(c);
	let rules = load_rules(c);
	let rt = load_runtime();
	let now_ts = time();

	let all_domains = [];
	let active_rules = [];
	for (let rule in rules) {
		if (!rule.enabled) continue;
		let content = expand_rule_content(rule, presets_data.map);
		let st = evaluate_rule_state(rule, rt.rules[rule.id], now_ts);
		let is_full = (rule.rule_type === 'full_block' || st.status === 'emergency');
		if (!is_full && (length(content.domains) > 0 || length(content.regexes) > 0)) {
			push(active_rules, {
				sid: sanitize_id(rule.id),
				content: content
			});
			for (let d in content.domains) {
				if (!(d in all_domains)) push(all_domains, d);
			}
		}
	}
	if (length(active_rules) == 0)
		return 0;
	for (let dd in DOH_DOMAINS) {
		if (!(dd in all_domains)) push(all_domains, dd);
	}

	let dns_cache = resolve_domains_to_cache(all_domains, max_lookups || 20, 60);
	let existing_sets = snapshot_existing_sets();
	let batch = [];

	let queue_diff = function(set_name, candidate_ips) {
		if (!existing_sets[set_name] && !(set_name in ['doh_v4', 'doh_v6'])) {
			// Still attempt add if set exists with 0 elements (nft -j omits elem key when empty)
		}
		let cur = {};
		for (let ip in (existing_sets[set_name] || [])) cur[ip] = true;
		let add = [];
		for (let ip in filter_host_ips(candidate_ips)) {
			if (!cur[ip]) {
				cur[ip] = true;
				push(add, ip);
			}
		}
		if (length(add) > 0)
			push(batch, 'add element inet wrtguard ' + set_name + ' { ' + join(', ', add) + ' }');
		return length(add);
	};

	let added_total = 0;
	let doh_c4 = [];
	let doh_c6 = [];
	for (let dd in DOH_DOMAINS) {
		let ce = dns_cache.domains[dd];
		if (ce) {
			doh_c4 = merge_unique(doh_c4, ce.v4);
			doh_c6 = merge_unique(doh_c6, ce.v6);
		}
	}
	added_total += queue_diff('doh_v4', doh_c4);
	added_total += queue_diff('doh_v6', doh_c6);

	for (let ar in active_rules) {
		let v4 = [];
		let v6 = [];
		for (let dom in ar.content.domains) {
			let ce = dns_cache.domains[dom];
			if (ce) {
				v4 = merge_unique(v4, ce.v4);
				v6 = merge_unique(v6, ce.v6);
			}
		}
		if (length(ar.content.regexes) > 0) {
			let rxm = match_regex_domains(ar.content.regexes, dns_cache);
			v4 = merge_unique(v4, rxm.v4);
			v6 = merge_unique(v6, rxm.v6);
		}
		added_total += queue_diff('dst_' + ar.sid + '_v4', v4);
		added_total += queue_diff('dst_' + ar.sid + '_v6', v6);
	}

	if (length(batch) > 0) {
		let dyn_file = RAM_DIR + '/dyn_elems.nft';
		ensure_dir(RAM_DIR);
		write_text_atomic(dyn_file, join('\n', batch) + '\n');
		let res = exec_capture('nft -f ' + dyn_file);
		if (res.code == 0)
			log_debug('nft', sprintf('Refreshed %d dynamic DNS IP elements', added_total));
	}
	return added_total;
};

function read_chain_counters(chain_name, prefixes) {
	let out = {};
	for (let p in prefixes) out[p] = {};
	let res = exec_capture('nft -j list chain inet wrtguard ' + chain_name);
	if (res.code != 0 || !res.output)
		return out;
	let doc;
	try {
		doc = json(res.output);
	} catch (e) {
		return out;
	}
	if (!doc || type(doc.nftables) !== 'array')
		return out;

	for (let item in doc.nftables) {
		if (!item || !item.rule) continue;
		let r = item.rule;
		let cmt = r.comment || '';
		let matched_prefix = null;
		for (let p in prefixes) {
			if (substr(cmt, 0, length(p)) === p) {
				matched_prefix = p;
				break;
			}
		}
		if (!matched_prefix) continue;
		let key = substr(cmt, length(matched_prefix));
		if (!key) continue;
		let pkts = 0;
		let bytes = 0;
		for (let ex in (r.expr || [])) {
			if (ex && ex.counter) {
				pkts += int(ex.counter.packets || 0);
				bytes += int(ex.counter.bytes || 0);
			}
		}
		let bucket = out[matched_prefix];
		if (!bucket[key])
			bucket[key] = { packets: 0, bytes: 0 };
		bucket[key].packets += pkts;
		bucket[key].bytes += bytes;
	}
	return out;
};

// Read per-rule allowed counters and per-device general counters from chain acct_guard
export function read_acct_snapshot() {
	let res = read_chain_counters('acct_guard', ['wg_acct:', 'wg_dev:']);
	return {
		rules: res['wg_acct:'] || {},
		devices: res['wg_dev:'] || {}
	};
};

export function read_acct_counters() {
	return read_acct_snapshot().rules;
};

// Read per-rule blocked counters from chain prerouting_guard
export function read_blk_counters() {
	let res = read_chain_counters('prerouting_guard', ['wg_blk:']);
	return res['wg_blk:'] || {};
};

export function detect_environment() {
	let tables_res = exec_capture('nft list tables');
	let tables = tables_res.output || '';
	let has_fw4 = (index(tables, 'fw4') >= 0);
	let has_wrtguard = (index(tables, 'wrtguard') >= 0);
	let has_forkop_tbl = (index(tables, 'forkop') >= 0 || index(tables, 'Forkop') >= 0 || index(tables, 'podkop') >= 0 || index(tables, 'zapret') >= 0);

	let ps_res = exec_capture('ps w');
	let ps_out = ps_res.output || '';
	let forkop_running = (index(ps_out, 'forkop') >= 0 || index(ps_out, 'sing-box') >= 0 || has_forkop_tbl);
	let forkop_installed = !!(stat('/etc/init.d/forkop') || stat('/usr/bin/forkop') || stat('/usr/lib/forkop') || stat('/etc/init.d/podkop'));
	let forkop_any = forkop_installed || forkop_running;
	let c = uci.cursor();
	c.load('wrtguard');
	let compat_on = to_bool(c.get('wrtguard', 'settings', 'forkop_compat'), true);

	return {
		fw4_active: has_fw4,
		wrtguard_table_active: has_wrtguard,
		dnsmasq_nftset: check_dnsmasq_nftset(),
		forkop_detected: forkop_any,
		forkop_running: forkop_running,
		priority_prerouting: -180,
		priority_dns_nat: (forkop_any && compat_on) ? -90 : -120,
		priority_forward: -10,
		compatible: true
	};
};
