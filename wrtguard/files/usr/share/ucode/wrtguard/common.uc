'use strict';

import { mkdir, open, popen, readfile, rename, stat, unlink, writefile } from 'fs';
import * as uci from 'uci';

export const VERSION = '1.0.0';
export const RAM_DIR = '/tmp/wrtguard';
export const FLASH_DIR = '/etc/wrtguard';
export const STATS_DIR = '/etc/wrtguard/stats';
export const STATE_DIR = '/etc/wrtguard/state';
export const DNSMASQ_DIR = '/tmp/dnsmasq.d';
export const DNSMASQ_CONF = '/tmp/dnsmasq.d/wrtguard.conf';
export const NFT_FILE = '/tmp/wrtguard/ruleset.nft';
export const RUNTIME_FILE = '/tmp/wrtguard/runtime.json';
export const STATS_LIVE_FILE = '/tmp/wrtguard/stats_live.json';
export const DNS_CACHE_FILE = '/tmp/wrtguard/dns_cache.json';

export function ensure_dir(path) {
	if (!path || stat(path))
		return true;
	let parts = split(path, '/');
	let cur = '';
	for (let p in parts) {
		if (!p) continue;
		cur += '/' + p;
		if (!stat(cur))
			mkdir(cur, 0755);
	}
	return !!stat(path);
};

export function read_json(path, fallback) {
	let raw = readfile(path);
	if (raw == null || raw === '')
		return fallback;
	let parsed;
	try {
		parsed = json(raw);
	} catch (e) {
		return fallback;
	}
	return (parsed != null) ? parsed : fallback;
};

export function write_json_atomic(path, data) {
	let idx = rindex(path, '/');
	if (idx > 0)
		ensure_dir(substr(path, 0, idx));
	let tmp = path + '.tmp.' + sprintf('%d', time());
	let payload = sprintf('%J', data);
	if (writefile(tmp, payload) == null)
		return false;
	if (!rename(tmp, path)) {
		unlink(tmp);
		return false;
	}
	return true;
};

export function write_text_atomic(path, text) {
	let idx = rindex(path, '/');
	if (idx > 0)
		ensure_dir(substr(path, 0, idx));
	let tmp = path + '.tmp.' + sprintf('%d', time());
	if (writefile(tmp, text) == null)
		return false;
	if (!rename(tmp, path)) {
		unlink(tmp);
		return false;
	}
	return true;
};

export function today_str(ts) {
	let tm = localtime(ts || time());
	return sprintf('%04d-%02d-%02d', tm.year, tm.mon, tm.mday);
};

export function now_minutes(ts) {
	let tm = localtime(ts || time());
	return tm.hour * 60 + tm.min;
};

export function now_wday(ts) {
	let tm = localtime(ts || time());
	// ucode localtime wday: 1=Mon..7=Sun (handle 0 defensively as Sun=7)
	return (tm.wday == 0) ? 7 : tm.wday;
};

export function sanitize_id(s) {
	let out = replace(lc('' + (s || '')), /[^a-z0-9_]/g, '_');
	out = replace(out, /^_+/, '');
	if (out === '') out = 'item';
	return substr(out, 0, 48);
};

export function to_bool(val, def) {
	if (val == null || val === '')
		return !!def;
	if (type(val) === 'bool')
		return val;
	let s = lc(trim('' + val));
	return (s === '1' || s === 'true' || s === 'yes' || s === 'on');
};

export function to_int(val, def) {
	if (val == null || val === '')
		return def;
	let n = int(val);
	return (n == null) ? def : n;
};

export function split_list(val) {
	if (type(val) === 'array') {
		let res = [];
		for (let item in val) {
			let t = trim('' + (item || ''));
			if (t !== '') push(res, t);
		}
		return res;
	}
	if (val == null || val === '')
		return [];
	let parts = split('' + val, /[\s,;]+/);
	let res = [];
	for (let p in parts) {
		let t = trim(p);
		if (t !== '') push(res, t);
	}
	return res;
};

export function get_settings(cursor) {
	let c = cursor || uci.cursor();
	c.load('wrtguard');
	let s = c.get_all('wrtguard', 'settings') || {};
	return {
		enabled: to_bool(s.enabled, true),
		lang: (s.lang === 'en') ? 'en' : 'ru',
		poll_interval: to_int(s.poll_interval, 30),
		flush_interval: to_int(s.flush_interval, 15),
		stats_retention_days: to_int(s.stats_retention_days, 30),
		stats_max_kb: to_int(s.stats_max_kb, 1024),
		dns_intercept: to_bool(s.dns_intercept, true),
		block_doh: to_bool(s.block_doh, true),
		block_dot: to_bool(s.block_dot, true),
		block_quic: (s.block_quic === 'all' || s.block_quic === 'off') ? s.block_quic : 'blocked',
		forkop_compat: to_bool(s.forkop_compat, true),
		api_enabled: to_bool(s.api_enabled, true),
		api_auth_mode: (s.api_auth_mode === 'token' || s.api_auth_mode === 'ubus') ? s.api_auth_mode : 'both',
		api_token: '' + (s.api_token || ''),
		update_mirror: '' + (s.update_mirror || 'https://gh-proxy.com/https://github.com'),
		update_proxy: '' + (s.update_proxy || ''),
		lan_iface: '' + (s.lan_iface || 'br-lan'),
		activity_min_bytes: to_int(s.activity_min_bytes, 1024),
		activity_min_packets: to_int(s.activity_min_packets, 4),
		log_level: (s.log_level in ['off', 'error', 'warn', 'info', 'debug']) ? s.log_level : 'info',
		log_max_kb: to_int(s.log_max_kb, 256),
		log_rotate_count: to_int(s.log_rotate_count, 3)
	};
};

const MESSAGES = {
	ru: {
		invalid_name: 'Укажите корректное название правила',
		invalid_target_type: 'Некорректный тип цели устройства',
		empty_targets: 'Укажите хотя бы одно устройство или группу',
		invalid_mac: 'Некорректный MAC-адрес',
		invalid_ip: 'Некорректный IP-адрес или CIDR',
		invalid_domain: 'Некорректный домен или URL',
		invalid_regex: 'Некорректное регулярное выражение',
		redos_regex: 'Регулярное выражение небезопасно (риск ReDoS / вложенные квантификаторы)',
		invalid_port: 'Некорректный порт или диапазон портов',
		invalid_schedule: 'Некорректный формат расписания',
		overlap_schedule: 'Временные интервалы расписания пересекаются',
		invalid_quota: 'Лимит времени должен быть от 0 до 1440 минут',
		empty_rule_content: 'Укажите домены, regex, IP/порты или пресеты для правила',
		rule_not_found: 'Правило не найдено',
		group_not_found: 'Группа не найдена',
		preset_not_found: 'Пресет не найден',
		unauthorized: 'Требуется авторизация',
		bad_request: 'Некорректный запрос',
		invalid_mirror_proxy: 'Некорректный URL зеркала или прокси',
		update_check_failed: 'Не удалось проверить обновления',
		invalid_release_json: 'Некорректный ответ метаданных релиза',
		invalid_version_tag: 'Некорректный тег версии',
		installer_download_failed: 'Не удалось скачать скрипт установки'
	},
	en: {
		invalid_name: 'Please specify a valid rule name',
		invalid_target_type: 'Invalid device target type',
		empty_targets: 'Specify at least one device or group',
		invalid_mac: 'Invalid MAC address',
		invalid_ip: 'Invalid IP address or CIDR',
		invalid_domain: 'Invalid domain or URL',
		invalid_regex: 'Invalid regular expression',
		redos_regex: 'Unsafe regular expression (ReDoS risk / nested quantifiers)',
		invalid_port: 'Invalid port or port range',
		invalid_schedule: 'Invalid schedule format',
		overlap_schedule: 'Schedule time intervals overlap',
		invalid_quota: 'Daily limit must be between 0 and 1440 minutes',
		empty_rule_content: 'Specify domains, regexes, IPs/ports or presets for the rule',
		rule_not_found: 'Rule not found',
		group_not_found: 'Group not found',
		preset_not_found: 'Preset not found',
		unauthorized: 'Authentication required',
		bad_request: 'Invalid request',
		invalid_mirror_proxy: 'Invalid mirror or proxy URL',
		update_check_failed: 'Failed to check updates',
		invalid_release_json: 'Invalid release metadata JSON',
		invalid_version_tag: 'Invalid version tag',
		installer_download_failed: 'Failed to download installer script'
	}
};

export function tr(lang, key) {
	let l = (lang === 'en') ? 'en' : 'ru';
	return MESSAGES[l][key] || MESSAGES.en[key] || key;
};

export function exec_capture(cmd) {
	let fd = popen(cmd + ' 2>&1', 'r');
	if (!fd)
		return { code: -1, output: '' };
	let out = fd.read('all') || '';
	let rc = fd.close();
	return { code: (rc == null) ? 0 : rc, output: out };
};

export function shell_quote(arg) {
	return "'" + replace('' + (arg || ''), /'/g, "'\\''") + "'";
};
