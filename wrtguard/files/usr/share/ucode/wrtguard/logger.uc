'use strict';

import { open, readfile, rename, stat, unlink } from 'fs';
import { RAM_DIR, ensure_dir, get_settings } from 'wrtguard.common';

export const LOG_FILE = RAM_DIR + '/wrtguard.log';

const LEVEL_RANK = {
	off: 0,
	error: 1,
	warn: 2,
	info: 3,
	debug: 4
};

const LEVEL_TAG = {
	error: 'ERROR',
	warn: 'WARN',
	info: 'INFO',
	debug: 'DEBUG'
};

export function normalize_log_level(lvl) {
	let s = lc(trim('' + (lvl || 'info')));
	return (LEVEL_RANK[s] != null) ? s : 'info';
};

export function rotate_logs(rotate_count) {
	let keep = (rotate_count != null && int(rotate_count) >= 0) ? int(rotate_count) : 3;
	if (keep > 10) keep = 10;

	if (keep == 0) {
		if (stat(LOG_FILE)) unlink(LOG_FILE);
		return true;
	}

	let oldest = LOG_FILE + '.' + keep;
	if (stat(oldest)) unlink(oldest);

	for (let i = keep - 1; i >= 1; i--) {
		let src = LOG_FILE + '.' + i;
		let dst = LOG_FILE + '.' + (i + 1);
		if (stat(src)) rename(src, dst);
	}

	if (stat(LOG_FILE)) rename(LOG_FILE, LOG_FILE + '.1');
	return true;
};

function format_timestamp(ts) {
	let tm = localtime(ts || time());
	return sprintf('%04d-%02d-%02d %02d:%02d:%02d',
		tm.year, tm.mon, tm.mday, tm.hour, tm.min, tm.sec);
};

export function log_msg(level, component, message, settings_override) {
	let lvl = lc(trim('' + (level || 'info')));
	let req_rank = LEVEL_RANK[lvl];
	if (!req_rank) return false;

	let s = settings_override || get_settings();
	let cfg_lvl = normalize_log_level(s.log_level);
	let cfg_rank = LEVEL_RANK[cfg_lvl];
	if (!cfg_rank || req_rank > cfg_rank)
		return false;

	let max_kb = (s.log_max_kb != null && int(s.log_max_kb) >= 16) ? int(s.log_max_kb) : 256;
	let rotate_count = (s.log_rotate_count != null && int(s.log_rotate_count) >= 0) ? int(s.log_rotate_count) : 3;

	ensure_dir(RAM_DIR);
	let st = stat(LOG_FILE);
	if (st && st.size != null && int(st.size) >= max_kb * 1024) {
		rotate_logs(rotate_count);
	}

	let comp = trim('' + (component || 'core'));
	let msg = replace('' + (message || ''), /[\r\n]+/g, ' ');
	let line = sprintf('%s [%s] [%s] %s\n',
		format_timestamp(time()),
		LEVEL_TAG[lvl] || 'INFO',
		comp,
		msg
	);

	let fd = open(LOG_FILE, 'a');
	if (!fd) return false;
	fd.write(line);
	fd.close();
	return true;
};

export function log_error(component, message, settings_override) {
	return log_msg('error', component, message, settings_override);
};

export function log_warn(component, message, settings_override) {
	return log_msg('warn', component, message, settings_override);
};

export function log_info(component, message, settings_override) {
	return log_msg('info', component, message, settings_override);
};

export function log_debug(component, message, settings_override) {
	return log_msg('debug', component, message, settings_override);
};

export function read_logs(limit_lines, level_filter, settings_override) {
	let s = settings_override || get_settings();
	let max_lines = (limit_lines != null && int(limit_lines) > 0) ? int(limit_lines) : 200;
	if (max_lines > 1000) max_lines = 1000;

	let filter_rank = 0;
	let f_lvl = level_filter ? lc(trim('' + level_filter)) : '';
	if (f_lvl && LEVEL_RANK[f_lvl] != null && f_lvl !== 'off')
		filter_rank = LEVEL_RANK[f_lvl];

	let raw = readfile(LOG_FILE) || '';
	let all_lines = split(raw, '\n');
	let filtered = [];

	for (let ln in all_lines) {
		let t = trim(ln);
		if (!t) continue;
		if (filter_rank > 0) {
			let m = match(t, /^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\s+\[(ERROR|WARN|INFO|DEBUG)\]/);
			if (m) {
				let r = LEVEL_RANK[lc(m[1])] || 3;
				if (r > filter_rank) continue;
			}
		}
		push(filtered, t);
	}

	let total = length(filtered);
	let start = (total > max_lines) ? (total - max_lines) : 0;
	let out = slice(filtered, start);

	let st = stat(LOG_FILE);
	let size_bytes = (st && st.size != null) ? int(st.size) : 0;
	let rotated = [];
	let rot_limit = (s.log_rotate_count != null && int(s.log_rotate_count) >= 0) ? int(s.log_rotate_count) : 3;
	for (let i = 1; i <= 10; i++) {
		let rp = LOG_FILE + '.' + i;
		let rst = stat(rp);
		if (rst) {
			push(rotated, {
				name: 'wrtguard.log.' + i,
				size_bytes: (rst.size != null) ? int(rst.size) : 0
			});
		} else if (i > rot_limit) {
			break;
		}
	}

	return {
		ok: true,
		log_file: LOG_FILE,
		log_level: normalize_log_level(s.log_level),
		log_max_kb: (s.log_max_kb != null) ? int(s.log_max_kb) : 256,
		log_rotate_count: rot_limit,
		size_bytes: size_bytes,
		total_lines: total,
		lines: out,
		rotated_files: rotated
	};
};

export function clear_logs() {
	if (stat(LOG_FILE)) unlink(LOG_FILE);
	for (let i = 1; i <= 10; i++) {
		let rp = LOG_FILE + '.' + i;
		if (stat(rp)) unlink(rp);
	}
	return true;
};
