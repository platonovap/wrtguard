'use strict';

import { tr, to_bool, to_int, split_list } from 'wrtguard.common';

export function validate_mac(mac) {
	if (type(mac) !== 'string')
		return null;
	let s = lc(trim(mac));
	s = replace(s, /-/g, ':');
	if (!match(s, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/))
		return null;
	return s;
};

export function is_ipv4(ip) {
	let m = match(ip, /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(\/(\d{1,2}))?$/);
	if (!m) return false;
	for (let i = 1; i <= 4; i++) {
		if (int(m[i]) > 255) return false;
	}
	if (m[6] != null && int(m[6]) > 32) return false;
	return true;
};

export function is_ipv6(ip) {
	let parts = split(ip, '/');
	if (length(parts) > 2) return false;
	let addr = parts[0];
	if (length(parts) == 2) {
		if (!match(parts[1], /^\d{1,3}$/) || int(parts[1]) > 128)
			return false;
	}
	if (index(addr, ':') < 0) return false;
	if (match(addr, /:::/)) return false;
	let halves = split(addr, '::');
	if (length(halves) > 2) return false;
	return !!match(addr, /^[0-9a-fA-F:]+$/);
};

export function validate_ip_cidr(raw) {
	if (type(raw) !== 'string')
		return null;
	let s = trim(raw);
	if (is_ipv4(s) || is_ipv6(lc(s)))
		return lc(s);
	return null;
};

export function validate_port_spec(raw) {
	if (type(raw) !== 'string' && type(raw) !== 'int')
		return null;
	let s = lc(trim('' + raw));
	let proto = 'any';
	let m = match(s, /^(tcp|udp|both)\/(.+)$/);
	if (m) {
		proto = m[1];
		s = m[2];
	}
	let r = match(s, /^(\d{1,5})(-(\d{1,5}))?$/);
	if (!r) return null;
	let p1 = int(r[1]);
	let p2 = (r[3] != null) ? int(r[3]) : p1;
	if (p1 < 1 || p1 > 65535 || p2 < 1 || p2 > 65535 || p1 > p2)
		return null;
	return {
		proto: proto,
		start: p1,
		end: p2,
		raw: (proto === 'any' ? '' : proto + '/') + (p1 == p2 ? '' + p1 : sprintf('%d-%d', p1, p2))
	};
};

export function normalize_domain_or_url(raw) {
	if (type(raw) !== 'string')
		return null;
	let s = lc(trim(raw));
	if (s === '') return null;
	// Strip scheme if URL was pasted
	s = replace(s, /^[a-z][a-z0-9+.-]*:\/\//, '');
	// Strip userinfo@
	s = replace(s, /^[^\/@]+@/, '');
	// Strip path/query/fragment
	s = replace(s, /[\/?#].*$/, '');
	// Strip :port
	s = replace(s, /:\d+$/, '');
	// Strip wildcard prefix *.
	s = replace(s, /^\*\./, '');
	// Strip trailing dot
	s = replace(s, /\.$/, '');

	if (length(s) < 1 || length(s) > 253)
		return null;
	if (index(s, '.') < 0)
		return null;
	let labels = split(s, '.');
	for (let lbl in labels) {
		if (length(lbl) < 1 || length(lbl) > 63)
			return null;
		if (!match(lbl, /^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/))
			return null;
	}
	return s;
};

export function check_regex_safe(pattern, lang) {
	if (type(pattern) !== 'string')
		return { ok: false, error: tr(lang, 'invalid_regex') };
	let p = trim(pattern);
	if (p === '' || length(p) > 200)
		return { ok: false, error: tr(lang, 'invalid_regex') };

	// ReDoS heuristics:
	// 1. Nested repeating quantifiers like (a+)+, (a*)*, ([a-z]+)*, (a+){2,}
	if (match(p, /\([^)]*([+*]|\{[0-9]+,[0-9]*\})[^)]*\)\s*([+*]|\{[0-9]+,[0-9]*\})/))
		return { ok: false, error: tr(lang, 'redos_regex') };
	// 2. Overlapping alternation with outer quantifier like (a|aa)+, (.*|.+)*
	if (match(p, /\([^)]*\|[^)]*\)\s*([+*]|\{[0-9]+,[0-9]*\})/) && match(p, /\([^)]*(\.\*|\.\+|\[[^\]]+\][+*])[^)]*\|/))
		return { ok: false, error: tr(lang, 'redos_regex') };
	// 3. Adjacent unbounded wildcards .*.*
	if (match(p, /(\.\*|\.\+)\s*(\.\*|\.\+)/))
		return { ok: false, error: tr(lang, 'redos_regex') };
	// 4. Backreferences
	if (match(p, /\\[1-9]/))
		return { ok: false, error: tr(lang, 'redos_regex') };

	try {
		regexp(p, 'i');
	} catch (e) {
		return { ok: false, error: tr(lang, 'invalid_regex') };
	}
	return { ok: true, pattern: p };
};

export function parse_hhmm(s) {
	if (type(s) !== 'string') return null;
	let m = match(trim(s), /^(\d{2}):(\d{2})$/);
	if (!m) return null;
	let hh = int(m[1]);
	let mm = int(m[2]);
	if (hh < 0 || hh > 23 || mm < 0 || mm > 59)
		return null;
	return hh * 60 + mm;
};

// Expand a schedule entry (days 1..7, start..end) into per-day [startMin, endMin) intervals
// so overnight spans (e.g. 22:00-07:00) can be checked accurately for overlaps.
function expand_schedule_segments(sched) {
	let s = parse_hhmm(sched.start);
	let e = parse_hhmm(sched.end);
	if (s == null || e == null || s == e)
		return null;
	let segs = [];
	for (let d in sched.days) {
		if (s < e) {
			push(segs, { day: d, start: s, end: e });
		} else {
			push(segs, { day: d, start: s, end: 1440 });
			let next_day = (d % 7) + 1;
			push(segs, { day: next_day, start: 0, end: e });
		}
	}
	return segs;
};

export function validate_schedules(raw_list, lang) {
	if (raw_list == null)
		return { ok: true, schedules: [] };
	if (type(raw_list) !== 'array')
		return { ok: false, error: tr(lang, 'invalid_schedule') };

	let normalized = [];
	let all_segs = [];

	for (let item in raw_list) {
		let entry = item;
		if (type(entry) === 'string') {
			// Support compact string: "1,2,3,4,5|22:00-07:00"
			let m = match(trim(entry), /^([1-7,]+)\|(\d{2}:\d{2})-(\d{2}:\d{2})$/);
			if (!m)
				return { ok: false, error: tr(lang, 'invalid_schedule') };
			let dlist = [];
			for (let ds in split(m[1], ',')) push(dlist, int(ds));
			entry = { days: dlist, start: m[2], end: m[3] };
		}
		if (type(entry) !== 'object' || type(entry.days) !== 'array' || length(entry.days) == 0)
			return { ok: false, error: tr(lang, 'invalid_schedule') };

		let seen_days = {};
		let days = [];
		for (let d in entry.days) {
			let di = int(d);
			if (di < 1 || di > 7)
				return { ok: false, error: tr(lang, 'invalid_schedule') };
			if (!seen_days[di]) {
				seen_days[di] = true;
				push(days, di);
			}
		}
		sort(days);

		let s_min = parse_hhmm(entry.start);
		let e_min = parse_hhmm(entry.end);
		if (s_min == null || e_min == null || s_min == e_min)
			return { ok: false, error: tr(lang, 'invalid_schedule') };

		let norm_item = {
			days: days,
			start: trim(entry.start),
			end: trim(entry.end)
		};
		let segs = expand_schedule_segments(norm_item);
		for (let sg in segs) {
			for (let ex in all_segs) {
				if (ex.day == sg.day && sg.start < ex.end && ex.start < sg.end)
					return { ok: false, error: tr(lang, 'overlap_schedule') };
			}
		}
		for (let sg in segs) push(all_segs, sg);
		push(normalized, norm_item);
	}

	return { ok: true, schedules: normalized };
};

export function validate_rule(input, lang) {
	if (type(input) !== 'object')
		return { ok: false, error: tr(lang, 'bad_request'), field: 'rule' };

	let name = trim('' + (input.name || ''));
	if (name === '' || length(name) > 80)
		return { ok: false, error: tr(lang, 'invalid_name'), field: 'name' };

	let target_type = trim('' + (input.target_type || 'hostname'));
	if (!(target_type in ['hostname', 'mac', 'ip', 'group']))
		return { ok: false, error: tr(lang, 'invalid_target_type'), field: 'target_type' };

	let raw_targets = split_list(input.targets);
	if (length(raw_targets) == 0)
		return { ok: false, error: tr(lang, 'empty_targets'), field: 'targets' };

	let targets = [];
	for (let t in raw_targets) {
		if (target_type === 'mac') {
			let m = validate_mac(t);
			if (!m) return { ok: false, error: tr(lang, 'invalid_mac') + ': ' + t, field: 'targets' };
			push(targets, m);
		} else if (target_type === 'ip') {
			let ip = validate_ip_cidr(t);
			if (!ip) return { ok: false, error: tr(lang, 'invalid_ip') + ': ' + t, field: 'targets' };
			push(targets, ip);
		} else {
			push(targets, trim(t));
		}
	}

	let rule_type = trim('' + (input.rule_type || 'preset'));
	if (!(rule_type in ['full_block', 'domain', 'regex', 'ip_port', 'preset']))
		return { ok: false, error: tr(lang, 'bad_request'), field: 'rule_type' };

	let domains = [];
	for (let d in split_list(input.domains)) {
		let nd = normalize_domain_or_url(d);
		if (!nd) return { ok: false, error: tr(lang, 'invalid_domain') + ': ' + d, field: 'domains' };
		push(domains, nd);
	}

	let regexes = [];
	for (let r in (type(input.regexes) === 'array' ? input.regexes : split_list(input.regexes))) {
		let chk = check_regex_safe(r, lang);
		if (!chk.ok) return { ok: false, error: chk.error + ': ' + r, field: 'regexes' };
		push(regexes, chk.pattern);
	}

	let ips = [];
	for (let ip in split_list(input.ips)) {
		let nip = validate_ip_cidr(ip);
		if (!nip) return { ok: false, error: tr(lang, 'invalid_ip') + ': ' + ip, field: 'ips' };
		push(ips, nip);
	}

	let ports = [];
	for (let p in split_list(input.ports)) {
		let np = validate_port_spec(p);
		if (!np) return { ok: false, error: tr(lang, 'invalid_port') + ': ' + p, field: 'ports' };
		push(ports, np.raw);
	}

	let presets = split_list(input.presets);

	if (rule_type !== 'full_block' &&
	    length(domains) == 0 && length(regexes) == 0 &&
	    length(ips) == 0 && length(ports) == 0 && length(presets) == 0) {
		return { ok: false, error: tr(lang, 'empty_rule_content'), field: 'rule_type' };
	}

	let sch_chk = validate_schedules(input.schedules, lang);
	if (!sch_chk.ok)
		return { ok: false, error: sch_chk.error, field: 'schedules' };

	let daily_limit = to_int(input.daily_limit_min, 0);
	if (daily_limit < 0 || daily_limit > 1440)
		return { ok: false, error: tr(lang, 'invalid_quota'), field: 'daily_limit_min' };

	return {
		ok: true,
		rule: {
			id: input.id ? trim('' + input.id) : null,
			name: name,
			enabled: to_bool(input.enabled, true),
			paused: to_bool(input.paused, false),
			emergency_block: to_bool(input.emergency_block, false),
			target_type: target_type,
			targets: targets,
			rule_type: rule_type,
			domains: domains,
			regexes: regexes,
			ips: ips,
			ports: ports,
			presets: presets,
			schedules: sch_chk.schedules,
			daily_limit_min: daily_limit,
			doh_block: to_bool(input.doh_block, true),
			dot_block: to_bool(input.dot_block, true),
			quic_block: (input.quic_block === 'all' || input.quic_block === 'off') ? input.quic_block : 'blocked'
		}
	};
};
