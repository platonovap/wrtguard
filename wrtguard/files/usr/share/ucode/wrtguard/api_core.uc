'use strict';

import { readfile, stat, writefile } from 'fs';
import * as uci from 'uci';
import {
	VERSION, exec_capture, get_settings, sanitize_id, shell_quote,
	split_list, to_bool, to_int, tr
} from 'wrtguard.common';
import { discover_devices, list_groups, resolve_rule_targets } from 'wrtguard.devices';
import { apply_firewall, detect_environment, load_rules, stop_firewall } from 'wrtguard.nft';
import { get_preset_by_id, list_presets, localize_preset } from 'wrtguard.presets';
import {
	add_bonus_minutes, clear_stats, evaluate_rule_state,
	flush_to_flash, load_live_stats, load_runtime, query_stats
} from 'wrtguard.stats';
import { validate_rule } from 'wrtguard.validate';
import { clear_logs, log_info, read_logs } from 'wrtguard.logger';

function get_openwrt_release() {
	let raw = readfile('/etc/openwrt_release');
	let info = { distrib_release: 'unknown', distrib_target: 'unknown', distrib_arch: 'unknown', pkg_mgr: 'opkg' };
	if (raw) {
		for (let line in split(raw, '\n')) {
			let m = match(line, /^DISTRIB_(\w+)=['"]?([^'"]*)['"]?/);
			if (m) {
				if (m[1] === 'RELEASE') info.distrib_release = m[2];
				else if (m[1] === 'TARGET') info.distrib_target = m[2];
				else if (m[1] === 'ARCH') info.distrib_arch = m[2];
			}
		}
	}
	if (stat('/usr/bin/apk') || stat('/sbin/apk'))
		info.pkg_mgr = 'apk';
	return info;
};

function signal_reload() {
	// Run reload asynchronously so ubus/HTTP API calls never time out on DNS pre-resolution
	system('/usr/bin/wrtguardctl reload >/dev/null 2>&1 &');
};

function save_rule_to_uci(cursor, id, rule) {
	cursor.set('wrtguard', id, 'rule');
	cursor.set('wrtguard', id, 'name', rule.name);
	cursor.set('wrtguard', id, 'enabled', rule.enabled ? '1' : '0');
	cursor.set('wrtguard', id, 'paused', rule.paused ? '1' : '0');
	cursor.set('wrtguard', id, 'emergency_block', rule.emergency_block ? '1' : '0');
	cursor.set('wrtguard', id, 'target_type', rule.target_type);
	cursor.set('wrtguard', id, 'targets', rule.targets);
	cursor.set('wrtguard', id, 'rule_type', rule.rule_type);
	cursor.set('wrtguard', id, 'domains', rule.domains);
	cursor.set('wrtguard', id, 'regexes', rule.regexes);
	cursor.set('wrtguard', id, 'ips', rule.ips);
	cursor.set('wrtguard', id, 'ports', rule.ports);
	cursor.set('wrtguard', id, 'presets', rule.presets);

	let sch_strs = [];
	for (let s in (rule.schedules || [])) {
		push(sch_strs, join(',', s.days) + '|' + s.start + '-' + s.end);
	}
	cursor.set('wrtguard', id, 'schedules', sch_strs);
	cursor.set('wrtguard', id, 'daily_limit_min', '' + (rule.daily_limit_min || 0));
	cursor.set('wrtguard', id, 'doh_block', rule.doh_block ? '1' : '0');
	cursor.set('wrtguard', id, 'dot_block', rule.dot_block ? '1' : '0');
	cursor.set('wrtguard', id, 'quic_block', rule.quic_block || 'blocked');
};

export function api_ping() {
	return {
		ok: true,
		service: 'wrtguard',
		version: VERSION,
		timestamp: time()
	};
};

export function api_version() {
	return {
		ok: true,
		version: VERSION,
		openwrt: get_openwrt_release()
	};
};

export function api_devices_list() {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let devices = discover_devices(cursor);
	let groups = list_groups(cursor);
	let groups_map = {};
	for (let g in groups) groups_map[g.id] = g;
	let rules = load_rules(cursor);
	let rt = load_runtime();
	let now_ts = time();

	for (let d in devices) {
		d.rules = [];
		d.status = 'uncontrolled';
		for (let r in rules) {
			let t = resolve_rule_targets(r, [d], groups_map);
			let matched = (d.mac in t.macs);
			if (!matched) {
				for (let ip4 in d.ips) { if (ip4 in t.ips_v4) matched = true; }
				for (let ip6 in d.ipv6s) { if (ip6 in t.ips_v6) matched = true; }
			}
			if (matched) {
				let st = evaluate_rule_state(r, rt.rules[r.id], now_ts);
				push(d.rules, {
					id: r.id,
					name: r.name,
					enabled: r.enabled,
					paused: r.paused,
					status: st.status,
					blocking: st.blocking,
					used_sec: st.used_sec,
					limit_sec: st.limit_sec,
					remaining_sec: st.remaining_sec,
					bonus_remaining_sec: st.bonus_remaining_sec
				});
				if (st.blocking) d.status = st.status;
				else if (d.status === 'uncontrolled') d.status = st.status;
			}
		}
	}

	return {
		ok: true,
		lang: settings.lang,
		devices: devices,
		groups: groups
	};
};

export function api_group_save(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let name = trim('' + (p.name || ''));
	if (name === '')
		return { ok: false, error: tr(settings.lang, 'invalid_name'), code: 'INVALID_ARGUMENT' };
	let members = split_list(p.members);
	if (length(members) == 0)
		return { ok: false, error: tr(settings.lang, 'empty_targets'), code: 'INVALID_ARGUMENT' };

	let id = p.id ? sanitize_id(p.id) : ('grp_' + sanitize_id(name) + '_' + sprintf('%d', time() % 10000));
	cursor.load('wrtguard');
	cursor.set('wrtguard', id, 'group');
	cursor.set('wrtguard', id, 'name', name);
	cursor.set('wrtguard', id, 'members', members);
	cursor.commit('wrtguard');
	signal_reload();
	return { ok: true, id: id, group: { id: id, name: name, members: members } };
};

export function api_group_delete(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let id = params && params.id ? trim('' + params.id) : '';
	cursor.load('wrtguard');
	if (!id || !cursor.get('wrtguard', id))
		return { ok: false, error: tr(settings.lang, 'group_not_found'), code: 'NOT_FOUND' };
	cursor.delete('wrtguard', id);
	cursor.commit('wrtguard');
	log_info('api', 'Deleted rule ' + id, settings);
	signal_reload();
	return { ok: true, deleted: id };
};

export function api_rules_list() {
	let cursor = uci.cursor();
	let rules = load_rules(cursor);
	let rt = load_runtime();
	let now_ts = time();
	let out = [];
	for (let r in rules) {
		r.state = evaluate_rule_state(r, rt.rules[r.id], now_ts);
		push(out, r);
	}
	return { ok: true, rules: out };
};

export function api_rule_validate(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let res = validate_rule(params, settings.lang);
	if (!res.ok)
		return { ok: false, error: res.error, field: res.field, code: 'VALIDATION_ERROR' };
	return { ok: true, rule: res.rule };
};

export function api_rule_save(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let res = validate_rule(params, settings.lang);
	if (!res.ok)
		return { ok: false, error: res.error, field: res.field, code: 'VALIDATION_ERROR' };

	let rule = res.rule;
	cursor.load('wrtguard');
	let id = rule.id ? sanitize_id(rule.id) : ('rule_' + sanitize_id(rule.name) + '_' + sprintf('%d', time() % 100000));
	save_rule_to_uci(cursor, id, rule);
	cursor.commit('wrtguard');
	log_info('api', 'Saved rule ' + id + ' (' + rule.name + ')', settings);
	signal_reload();

	rule.id = id;
	let rt = load_runtime();
	rule.state = evaluate_rule_state(rule, rt.rules[id], time());
	return { ok: true, id: id, rule: rule };
};

export function api_rule_delete(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let id = params && params.id ? trim('' + params.id) : '';
	cursor.load('wrtguard');
	if (!id || !cursor.get('wrtguard', id))
		return { ok: false, error: tr(settings.lang, 'rule_not_found'), code: 'NOT_FOUND' };
	cursor.delete('wrtguard', id);
	cursor.commit('wrtguard');
	log_info('api', 'Deleted rule ' + id, settings);
	signal_reload();
	return { ok: true, deleted: id };
};

export function api_rule_toggle(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let id = p.id ? trim('' + p.id) : '';
	cursor.load('wrtguard');
	let sec = id ? cursor.get_all('wrtguard', id) : null;
	if (!sec || sec['.type'] !== 'rule')
		return { ok: false, error: tr(settings.lang, 'rule_not_found'), code: 'NOT_FOUND' };

	let field = p.mode || 'enabled'; // 'enabled' | 'paused' | 'emergency_block'
	if (!(field in ['enabled', 'paused', 'emergency_block']))
		field = 'enabled';

	let cur = to_bool(sec[field], field === 'enabled');
	let next_val = (p.value != null) ? to_bool(p.value, !cur) : !cur;
	cursor.set('wrtguard', id, field, next_val ? '1' : '0');
	cursor.commit('wrtguard');
	log_info('api', 'Toggled rule ' + id + ' ' + field + '=' + (next_val ? '1' : '0'), settings);
	signal_reload();

	return { ok: true, id: id, field: field, value: next_val };
};

export function api_presets_list() {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let data = list_presets(cursor);
	let items = [];
	for (let p in data.list)
		push(items, localize_preset(p, settings.lang));
	return { ok: true, lang: settings.lang, presets: items };
};

export function api_preset_save(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let id = p.id ? sanitize_id(p.id) : ('custom_' + sprintf('%d', time()));
	let existing = get_preset_by_id(id, cursor);
	let stype = (existing && existing.builtin) ? 'preset_override' : 'custom_preset';

	cursor.load('wrtguard');
	cursor.set('wrtguard', id, stype);
	if (p.name_ru) cursor.set('wrtguard', id, 'name_ru', '' + p.name_ru);
	if (p.name_en) cursor.set('wrtguard', id, 'name_en', '' + p.name_en);
	if (p.desc_ru) cursor.set('wrtguard', id, 'desc_ru', '' + p.desc_ru);
	if (p.desc_en) cursor.set('wrtguard', id, 'desc_en', '' + p.desc_en);
	if (p.domains != null) cursor.set('wrtguard', id, 'domains', split_list(p.domains));
	if (p.regexes != null) cursor.set('wrtguard', id, 'regexes', (type(p.regexes) === 'array') ? p.regexes : split_list(p.regexes));
	if (p.ips != null) cursor.set('wrtguard', id, 'ips', split_list(p.ips));
	if (p.ports != null) cursor.set('wrtguard', id, 'ports', split_list(p.ports));
	cursor.commit('wrtguard');
	signal_reload();
	return { ok: true, id: id };
};

export function api_preset_apply(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let pid = p.preset_id ? trim('' + p.preset_id) : '';
	let preset = get_preset_by_id(pid, cursor);
	if (!preset)
		return { ok: false, error: tr(settings.lang, 'preset_not_found'), code: 'NOT_FOUND' };

	let target_type = p.target_type || 'hostname';
	let targets = split_list(p.targets);
	if (length(targets) == 0)
		return { ok: false, error: tr(settings.lang, 'empty_targets'), code: 'INVALID_ARGUMENT' };

	let loc = localize_preset(preset, settings.lang);
	let rule_name = p.name ? trim('' + p.name) : (loc.name + ' (' + join(', ', targets) + ')');
	if (length(rule_name) > 80)
		rule_name = substr(rule_name, 0, 77) + '...';
	let rule_input = {
		name: rule_name,
		enabled: true,
		paused: false,
		emergency_block: false,
		target_type: target_type,
		targets: targets,
		rule_type: (preset.kind === 'scenario') ? preset.rule_type : 'preset',
		presets: (preset.kind === 'scenario') ? (preset.presets || []) : [preset.id],
		domains: (preset.kind === 'scenario') ? [] : (preset.domains || []),
		regexes: (preset.kind === 'scenario') ? [] : (preset.regexes || []),
		ips: preset.ips || [],
		ports: preset.ports || [],
		schedules: preset.schedules || [],
		daily_limit_min: preset.daily_limit_min || 0,
		doh_block: true,
		dot_block: true,
		quic_block: (settings.block_quic === 'all' || settings.block_quic === 'off') ? settings.block_quic : 'blocked'
	};

	return api_rule_save(rule_input);
};

export function api_quota_status(params) {
	let cursor = uci.cursor();
	let rules = load_rules(cursor);
	let rt = load_runtime();
	let now_ts = time();
	let filter_id = params && params.rule_id ? trim('' + params.rule_id) : '';

	let quotas = [];
	for (let r in rules) {
		if (filter_id && r.id !== filter_id) continue;
		let st = evaluate_rule_state(r, rt.rules[r.id], now_ts);
		push(quotas, {
			rule_id: r.id,
			rule_name: r.name,
			targets: r.targets,
			target_type: r.target_type,
			status: st.status,
			blocking: st.blocking,
			used_sec: st.used_sec,
			limit_sec: st.limit_sec,
			remaining_sec: st.remaining_sec,
			bonus_remaining_sec: st.bonus_remaining_sec
		});
	}
	return { ok: true, date: rt.date, quotas: quotas };
};

export function api_quota_bonus(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let rule_id = p.rule_id ? trim('' + p.rule_id) : '';
	let minutes = to_int(p.minutes, 30);

	cursor.load('wrtguard');
	if (!rule_id || !cursor.get('wrtguard', rule_id))
		return { ok: false, error: tr(settings.lang, 'rule_not_found'), code: 'NOT_FOUND' };
	if (minutes <= 0 || minutes > 1440)
		return { ok: false, error: tr(settings.lang, 'invalid_quota'), code: 'INVALID_ARGUMENT' };

	let bonus_until = add_bonus_minutes(rule_id, minutes);
	signal_reload();
	return {
		ok: true,
		rule_id: rule_id,
		added_minutes: minutes,
		bonus_until: bonus_until
	};
};

export function api_stats_get(params) {
	let res = query_stats(params || {});
	return {
		ok: true,
		total_seconds: res.total_seconds,
		rows: res.rows,
		by_device: res.by_device,
		by_service: res.by_service,
		by_day: res.by_day
	};
};

export function api_stats_clear(params) {
	let ok = clear_stats(params || {});
	return { ok: ok };
};

export function api_stats_flush() {
	let ok = flush_to_flash(load_runtime(), load_live_stats());
	log_info('api', 'Flushed live statistics from RAM to flash');
	return { ok: ok, flushed: true };
};

export function api_system_status() {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let env = detect_environment();
	let rel = get_openwrt_release();
	return {
		ok: true,
		version: VERSION,
		enabled: settings.enabled,
		settings: {
			enabled: settings.enabled,
			lang: settings.lang,
			poll_interval: settings.poll_interval,
			flush_interval: settings.flush_interval,
			stats_retention_days: settings.stats_retention_days,
			stats_max_kb: settings.stats_max_kb,
			dns_intercept: settings.dns_intercept,
			block_doh: settings.block_doh,
			block_dot: settings.block_dot,
			block_quic: settings.block_quic,
			forkop_compat: settings.forkop_compat,
			api_enabled: settings.api_enabled,
			api_auth_mode: settings.api_auth_mode,
			api_token_set: (settings.api_token !== ''),
			update_mirror: settings.update_mirror,
			update_proxy: settings.update_proxy,
			lan_iface: settings.lan_iface,
			log_level: settings.log_level,
			log_max_kb: settings.log_max_kb,
			log_rotate_count: settings.log_rotate_count
		},
		openwrt: rel,
		environment: env
	};
};

export function api_system_save_settings(params) {
	let cursor = uci.cursor();
	let p = params || {};
	cursor.load('wrtguard');
	cursor.set('wrtguard', 'settings', 'global');
	if (p.enabled != null) cursor.set('wrtguard', 'settings', 'enabled', to_bool(p.enabled, true) ? '1' : '0');
	if (p.lang === 'ru' || p.lang === 'en') cursor.set('wrtguard', 'settings', 'lang', p.lang);
	if (p.poll_interval != null) cursor.set('wrtguard', 'settings', 'poll_interval', '' + to_int(p.poll_interval, 30));
	if (p.flush_interval != null) cursor.set('wrtguard', 'settings', 'flush_interval', '' + to_int(p.flush_interval, 15));
	if (p.stats_retention_days != null) cursor.set('wrtguard', 'settings', 'stats_retention_days', '' + to_int(p.stats_retention_days, 30));
	if (p.stats_max_kb != null) {
		let mkb = to_int(p.stats_max_kb, 1024);
		if (mkb < 64) mkb = 64;
		if (mkb > 102400) mkb = 102400;
		cursor.set('wrtguard', 'settings', 'stats_max_kb', '' + mkb);
	}
	if (p.dns_intercept != null) cursor.set('wrtguard', 'settings', 'dns_intercept', to_bool(p.dns_intercept, true) ? '1' : '0');
	if (p.block_doh != null) cursor.set('wrtguard', 'settings', 'block_doh', to_bool(p.block_doh, true) ? '1' : '0');
	if (p.block_dot != null) cursor.set('wrtguard', 'settings', 'block_dot', to_bool(p.block_dot, true) ? '1' : '0');
	if (p.block_quic === 'all' || p.block_quic === 'blocked' || p.block_quic === 'off')
		cursor.set('wrtguard', 'settings', 'block_quic', p.block_quic);
	if (p.forkop_compat != null) cursor.set('wrtguard', 'settings', 'forkop_compat', to_bool(p.forkop_compat, true) ? '1' : '0');
	if (p.api_enabled != null) cursor.set('wrtguard', 'settings', 'api_enabled', to_bool(p.api_enabled, true) ? '1' : '0');
	if (p.api_auth_mode === 'token' || p.api_auth_mode === 'ubus' || p.api_auth_mode === 'both')
		cursor.set('wrtguard', 'settings', 'api_auth_mode', p.api_auth_mode);
	if (p.api_token != null && p.api_token !== '__KEEP__')
		cursor.set('wrtguard', 'settings', 'api_token', '' + p.api_token);
	if (p.update_mirror != null) cursor.set('wrtguard', 'settings', 'update_mirror', trim('' + p.update_mirror));
	if (p.update_proxy != null) cursor.set('wrtguard', 'settings', 'update_proxy', trim('' + p.update_proxy));
	if (p.lan_iface != null) cursor.set('wrtguard', 'settings', 'lan_iface', trim('' + p.lan_iface));
	if (p.log_level in ['off', 'error', 'warn', 'info', 'debug'])
		cursor.set('wrtguard', 'settings', 'log_level', p.log_level);
	if (p.log_max_kb != null) {
		let lkb = to_int(p.log_max_kb, 256);
		if (lkb < 16) lkb = 16;
		if (lkb > 4096) lkb = 4096;
		cursor.set('wrtguard', 'settings', 'log_max_kb', '' + lkb);
	}
	if (p.log_rotate_count != null) {
		let lrc = to_int(p.log_rotate_count, 3);
		if (lrc < 0) lrc = 0;
		if (lrc > 10) lrc = 10;
		cursor.set('wrtguard', 'settings', 'log_rotate_count', '' + lrc);
	}

	cursor.commit('wrtguard');
	log_info('api', 'System settings updated');
	signal_reload();
	return api_system_status();
};

export function api_logs_get(params) {
	let p = params || {};
	return read_logs(p.lines, p.level);
};

export function api_logs_clear() {
	clear_logs();
	return { ok: true };
};

function sanitize_url(raw) {
	if (type(raw) !== 'string') return '';
	let s = trim(raw);
	if (s === '') return '';
	if (!match(s, /^(https?|socks5h?):\/\/(\[[0-9A-Fa-f:]+\]|[A-Za-z0-9._~:@!$&'()*+,;=%-]+)(:[0-9]+)?(\/[A-Za-z0-9._~:\/?#@!$&'()*+,;=%-]*)?$/))
		return null;
	return s;
};

function build_github_url(mirror, path) {
	let m = trim(mirror || '');
	if (m === '')
		return 'https://github.com/' + path;
	m = replace(m, /\/+$/, '');
	if (index(m, 'github.com') >= 0)
		return m + '/' + path;
	return m + '/https://github.com/' + path;
};

function fetch_url(url, proxy) {
	let curl_bin = stat('/usr/bin/curl') ? 'curl' : null;
	let cmd;
	if (curl_bin) {
		cmd = 'curl -fsSL --connect-timeout 10 --max-time 25';
		if (proxy) cmd += ' -x ' + shell_quote(proxy);
		cmd += ' ' + shell_quote(url);
	} else {
		cmd = 'uclient-fetch -q -O -';
		if (proxy) cmd = 'ALL_PROXY=' + shell_quote(proxy) + ' https_proxy=' + shell_quote(proxy) + ' ' + cmd;
		cmd += ' ' + shell_quote(url);
	}
	return exec_capture(cmd);
};

export function api_system_check_update(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let mirror = (p.mirror != null) ? sanitize_url(p.mirror) : sanitize_url(settings.update_mirror);
	let proxy = (p.proxy != null) ? sanitize_url(p.proxy) : sanitize_url(settings.update_proxy);
	if (mirror == null || proxy == null)
		return { ok: false, error: tr(settings.lang, 'invalid_mirror_proxy'), code: 'INVALID_ARGUMENT' };

	let api_url = 'https://api.github.com/repos/platonovap/wrtguard/releases/latest';
	if (mirror && index(mirror, 'gh-proxy') >= 0) {
		let m_base = replace(mirror, /\/https:\/\/github\.com.*$/, '');
		api_url = m_base + '/https://api.github.com/repos/platonovap/wrtguard/releases/latest';
	}

	let res = fetch_url(api_url, proxy);
	if (res.code != 0 || !res.output) {
		return {
			ok: false,
			current_version: VERSION,
			error: tr(settings.lang, 'update_check_failed') + ': ' + (res.output || 'network error')
		};
	}

	let rel;
	try {
		rel = json(res.output);
	} catch (e) {
		return { ok: false, current_version: VERSION, error: tr(settings.lang, 'invalid_release_json') };
	}

	let tag = replace('' + (rel.tag_name || ''), /^v/, '');
	return {
		ok: true,
		current_version: VERSION,
		latest_version: tag || VERSION,
		update_available: (tag !== '' && tag !== VERSION),
		release_url: rel.html_url || '',
		published_at: rel.published_at || ''
	};
};

export function api_system_do_update(params) {
	let cursor = uci.cursor();
	let settings = get_settings(cursor);
	let p = params || {};
	let mirror = (p.mirror != null) ? sanitize_url(p.mirror) : sanitize_url(settings.update_mirror);
	let proxy = (p.proxy != null) ? sanitize_url(p.proxy) : sanitize_url(settings.update_proxy);
	let ver = p.version ? trim('' + p.version) : '';

	if (mirror == null || proxy == null)
		return { ok: false, error: tr(settings.lang, 'invalid_mirror_proxy'), code: 'INVALID_ARGUMENT' };
	if (ver !== '' && !match(ver, /^v?\d+\.\d+\.\d+([-.][A-Za-z0-9]+)?$/))
		return { ok: false, error: tr(settings.lang, 'invalid_version_tag'), code: 'INVALID_ARGUMENT' };

	let installer_url = build_github_url(mirror, 'platonovap/wrtguard/releases/latest/download/install.sh');
	let dl = fetch_url(installer_url, proxy);
	if (dl.code != 0 || !dl.output || index(dl.output, 'wrtguard') < 0)
		return { ok: false, error: tr(settings.lang, 'installer_download_failed') };

	let tmp_inst = '/tmp/wrtguard/update_install.sh';
	writefile(tmp_inst, dl.output);

	let args = ['--lang', settings.lang];
	if (mirror) { push(args, '--mirror'); push(args, mirror); }
	if (proxy) { push(args, '--proxy'); push(args, proxy); }
	if (ver) { push(args, '--version'); push(args, ver); }

	let quoted_args = [];
	for (let a in args) push(quoted_args, shell_quote(a));
	let cmd = '(sleep 1; sh ' + shell_quote(tmp_inst) + ' ' + join(' ', quoted_args) + ' >/tmp/wrtguard/update.log 2>&1) >/dev/null 2>&1 &';
	system(cmd);

	return {
		ok: true,
		started: true,
		log_path: '/tmp/wrtguard/update.log'
	};
};
