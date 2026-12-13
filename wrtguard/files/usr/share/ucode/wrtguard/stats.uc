'use strict';

import { lsdir, readfile, stat, unlink } from 'fs';
import {
	RAM_DIR, STATS_DIR, STATE_DIR, RUNTIME_FILE, STATS_LIVE_FILE,
	ensure_dir, read_json, write_json_atomic, today_str, now_minutes, now_wday, get_settings
} from 'wrtguard.common';
import { parse_hhmm } from 'wrtguard.validate';

export function load_runtime() {
	let today = today_str();
	let rt = read_json(RUNTIME_FILE, null);
	if (!rt || rt.date !== today) {
		// Try restoring today's checkpoint from flash (e.g., after router reboot)
		let ckpt = read_json(STATE_DIR + '/daily_' + today + '.json', null);
		if (ckpt && ckpt.date === today) {
			rt = ckpt;
		} else {
			rt = { date: today, rules: {}, last_flush_ts: time() };
		}
		ensure_dir(RAM_DIR);
		write_json_atomic(RUNTIME_FILE, rt);
	}
	if (!rt.rules) rt.rules = {};
	return rt;
};

export function save_runtime(rt) {
	ensure_dir(RAM_DIR);
	return write_json_atomic(RUNTIME_FILE, rt);
};

export function load_live_stats() {
	let today = today_str();
	let st = read_json(STATS_LIVE_FILE, null);
	if (!st) {
		let saved_today = read_json(STATS_DIR + '/' + today + '.json', null);
		st = { date: today, entries: (saved_today && saved_today.entries) ? saved_today.entries : {} };
		ensure_dir(RAM_DIR);
		write_json_atomic(STATS_LIVE_FILE, st);
	}
	if (!st.entries) st.entries = {};
	return st;
};

export function trim_stats_to_limit(st, max_bytes) {
	if (!st || !st.entries || !max_bytes || max_bytes <= 0)
		return st;
	if (length(sprintf('%J', st)) <= max_bytes)
		return st;

	let flat = [];
	for (let dk in keys(st.entries)) {
		let dmap = st.entries[dk] || {};
		for (let sk in keys(dmap)) {
			push(flat, { d: dk, s: sk, sec: int(dmap[sk] || 0) });
		}
	}
	sort(flat, function(a, b) {
		return (a.sec < b.sec) ? -1 : ((a.sec > b.sec) ? 1 : 0);
	});

	for (let item in flat) {
		if (st.entries[item.d]) {
			delete st.entries[item.d][item.s];
			if (length(keys(st.entries[item.d])) == 0)
				delete st.entries[item.d];
		}
		if (length(sprintf('%J', st)) <= max_bytes)
			break;
	}
	return st;
};

export function rotate_stats_files(max_kb) {
	let limit_kb = (max_kb != null && int(max_kb) > 0) ? int(max_kb) : 1024;
	let max_bytes = limit_kb * 1024;
	let files = lsdir(STATS_DIR);
	if (!files) return;

	let dated = [];
	let total_size = 0;
	for (let f in files) {
		let m = match(f, /^(\d{4}-\d{2}-\d{2})\.json$/);
		if (!m) continue;
		let p = STATS_DIR + '/' + f;
		let st_info = stat(p);
		let sz = (st_info && st_info.size) ? int(st_info.size) : 0;
		total_size += sz;
		push(dated, { name: f, date: m[1], path: p, size: sz });
	}
	sort(dated, function(a, b) {
		return (a.date < b.date) ? -1 : ((a.date > b.date) ? 1 : 0);
	});

	while (total_size > max_bytes && length(dated) > 1) {
		let oldest = shift(dated);
		unlink(oldest.path);
		unlink(STATE_DIR + '/daily_' + oldest.date + '.json');
		total_size -= oldest.size;
	}

	if (length(dated) == 1 && dated[0].size > max_bytes) {
		let doc = read_json(dated[0].path, null);
		if (doc && doc.entries) {
			trim_stats_to_limit(doc, max_bytes);
			write_json_atomic(dated[0].path, doc);
		}
	}
};

export function save_live_stats(st, max_kb) {
	ensure_dir(RAM_DIR);
	let limit_kb = (max_kb != null && int(max_kb) > 0) ? int(max_kb) : 1024;
	trim_stats_to_limit(st, limit_kb * 1024);
	return write_json_atomic(STATS_LIVE_FILE, st);
};

export function flush_to_flash(rt, st, max_kb) {
	let r = rt || load_runtime();
	let s = st || load_live_stats();
	let limit_kb = (max_kb != null && int(max_kb) > 0) ? int(max_kb) : get_settings().stats_max_kb;
	if (!limit_kb || limit_kb <= 0) limit_kb = 1024;
	ensure_dir(STATE_DIR);
	ensure_dir(STATS_DIR);

	write_json_atomic(STATE_DIR + '/daily_' + r.date + '.json', {
		date: r.date,
		rules: r.rules,
		last_flush_ts: time()
	});

	let flash_stats = {
		date: s.date,
		entries: s.entries,
		flushed_at: time()
	};
	trim_stats_to_limit(flash_stats, limit_kb * 1024);
	write_json_atomic(STATS_DIR + '/' + s.date + '.json', flash_stats);

	rotate_stats_files(limit_kb);

	r.last_flush_ts = time();
	save_runtime(r);
	return true;
};

export function prune_old_files(retention_days) {
	let keep = (retention_days > 0) ? retention_days : 30;
	let cutoff_ts = time() - keep * 86400;
	let cutoff_date = today_str(cutoff_ts);

	for (let dir in [STATS_DIR, STATE_DIR]) {
		let files = lsdir(dir);
		if (!files) continue;
		for (let f in files) {
			let m = match(f, /^(daily_)?(\d{4}-\d{2}-\d{2})\.json$/);
			if (m && m[2] < cutoff_date) {
				unlink(dir + '/' + f);
			}
		}
	}
};

export function handle_midnight_rollover(rt, st, retention_days, max_kb) {
	let today = today_str();
	if (st.date !== today) {
		// Flush yesterday's stats to flash
		ensure_dir(STATS_DIR);
		write_json_atomic(STATS_DIR + '/' + st.date + '.json', {
			date: st.date,
			entries: st.entries,
			flushed_at: time()
		});
		st.date = today;
		st.entries = {};
		save_live_stats(st, max_kb);
	}
	if (rt.date !== today) {
		ensure_dir(STATE_DIR);
		write_json_atomic(STATE_DIR + '/daily_' + rt.date + '.json', rt);
		rt.date = today;
		rt.rules = {};
		rt.last_flush_ts = time();
		save_runtime(rt);
		prune_old_files(retention_days);
		rotate_stats_files(max_kb);
	}
};

export function is_in_schedule(schedules, ts) {
	if (!schedules || length(schedules) == 0)
		return false;
	let wday = now_wday(ts);
	let prev_wday = (wday == 1) ? 7 : (wday - 1);
	let cur_min = now_minutes(ts);

	for (let sch in schedules) {
		let s = parse_hhmm(sch.start);
		let e = parse_hhmm(sch.end);
		if (s == null || e == null) continue;
		let days = sch.days || [];
		if (s < e) {
			if ((wday in days) && cur_min >= s && cur_min < e)
				return true;
		} else if (s > e) {
			// Overnight window: [start..24:00) on listed days, or [00:00..end) if previous day was listed
			if ((wday in days) && cur_min >= s)
				return true;
			if ((prev_wday in days) && cur_min < e)
				return true;
		}
	}
	return false;
};

// Returns { status, blocking, reason, used_sec, limit_sec, remaining_sec, bonus_remaining_sec }
export function evaluate_rule_state(rule, rt_entry, now_ts) {
	let ts = now_ts || time();
	let used_sec = (rt_entry && rt_entry.used_sec) ? int(rt_entry.used_sec) : 0;
	let limit_sec = (rule.daily_limit_min && rule.daily_limit_min > 0) ? (int(rule.daily_limit_min) * 60) : 0;
	let bonus_until = (rt_entry && rt_entry.bonus_until) ? int(rt_entry.bonus_until) : 0;
	let bonus_rem = (bonus_until > ts) ? (bonus_until - ts) : 0;

	if (!rule.enabled) {
		return {
			status: 'disabled',
			blocking: false,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: (limit_sec > 0) ? ((limit_sec > used_sec) ? (limit_sec - used_sec) : 0) : null,
			bonus_remaining_sec: bonus_rem
		};
	}

	if (rule.emergency_block) {
		return {
			status: 'emergency',
			blocking: true,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: 0,
			bonus_remaining_sec: 0
		};
	}

	if (rule.paused) {
		return {
			status: 'paused',
			blocking: false,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: (limit_sec > 0) ? ((limit_sec > used_sec) ? (limit_sec - used_sec) : 0) : null,
			bonus_remaining_sec: bonus_rem
		};
	}

	if (bonus_rem > 0) {
		return {
			status: 'bonus',
			blocking: false,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: bonus_rem,
			bonus_remaining_sec: bonus_rem
		};
	}

	let has_sched = (rule.schedules && length(rule.schedules) > 0);
	let has_limit = (limit_sec > 0);

	if (has_sched && is_in_schedule(rule.schedules, ts)) {
		return {
			status: 'schedule_blocked',
			blocking: true,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: has_limit ? ((limit_sec > used_sec) ? (limit_sec - used_sec) : 0) : null,
			bonus_remaining_sec: 0
		};
	}

	if (has_limit && used_sec >= limit_sec) {
		return {
			status: 'quota_exceeded',
			blocking: true,
			used_sec: used_sec,
			limit_sec: limit_sec,
			remaining_sec: 0,
			bonus_remaining_sec: 0
		};
	}

	if (!has_sched && !has_limit) {
		return {
			status: 'active_blocked',
			blocking: true,
			used_sec: used_sec,
			limit_sec: 0,
			remaining_sec: 0,
			bonus_remaining_sec: 0
		};
	}

	return {
		status: 'allowed',
		blocking: false,
		used_sec: used_sec,
		limit_sec: limit_sec,
		remaining_sec: has_limit ? (limit_sec - used_sec) : null,
		bonus_remaining_sec: 0
	};
};

export function add_bonus_minutes(rule_id, minutes) {
	let mins = int(minutes);
	if (mins <= 0 || mins > 1440)
		return null;
	let rt = load_runtime();
	if (!rt.rules[rule_id])
		rt.rules[rule_id] = { used_sec: 0, bonus_until: 0 };
	let now_ts = time();
	let base = (rt.rules[rule_id].bonus_until && rt.rules[rule_id].bonus_until > now_ts)
		? rt.rules[rule_id].bonus_until : now_ts;
	rt.rules[rule_id].bonus_until = base + mins * 60;
	save_runtime(rt);
	flush_to_flash(rt, load_live_stats());
	return rt.rules[rule_id].bonus_until;
};

export function record_device_activity(st, device_label, service_label, delta_sec) {
	if (!st) return;
	if (!st.entries) st.entries = {};
	let dev_key = device_label || 'unknown';
	let svc_key = service_label || 'Internet';
	if (!st.entries[dev_key])
		st.entries[dev_key] = {};
	if (!st.entries[dev_key][svc_key])
		st.entries[dev_key][svc_key] = 0;
	st.entries[dev_key][svc_key] += delta_sec;
};

export function record_activity(rt, st, rule, device_label, service_label, delta_sec) {
	let id = rule.id;
	if (!rt.rules[id])
		rt.rules[id] = { used_sec: 0, bonus_until: 0 };
	rt.rules[id].used_sec = (rt.rules[id].used_sec || 0) + delta_sec;
	rt.rules[id].last_active_ts = time();

	record_device_activity(st, device_label, service_label || rule.name || id, delta_sec);
};

function parse_week_key(date_str) {
	// Return ISO-like YYYY-Www bucket based on localtime
	let m = match(date_str, /^(\d{4})-(\d{2})-(\d{2})$/);
	if (!m) return date_str;
	// Simple week grouping by 7-day day-of-year index or YYYY-MM
	return sprintf('%s-%s', m[1], m[2]);
};

export function query_stats(filter) {
	let f = filter || {};
	let date_from = f.date_from || '';
	let date_to = f.date_to || '';
	let dev_filter = f.device ? lc(trim(f.device)) : '';
	let svc_filter = f.service ? lc(trim(f.service)) : '';

	let live = load_live_stats();
	let by_date = {};

	let files = lsdir(STATS_DIR);
	if (files) {
		for (let fn in files) {
			let m = match(fn, /^(\d{4}-\d{2}-\d{2})\.json$/);
			if (!m) continue;
			let d = m[1];
			let doc = read_json(STATS_DIR + '/' + fn, null);
			if (doc && doc.entries)
				by_date[d] = doc.entries;
		}
	}
	// Overlay live RAM data for today (newer than last flash flush)
	by_date[live.date] = live.entries || {};

	let rows = [];
	let dates = keys(by_date);
	sort(dates);
	// Most recent first
	for (let i = length(dates) - 1; i >= 0; i--) {
		let d = dates[i];
		if (date_from && d < date_from) continue;
		if (date_to && d > date_to) continue;
		let devs = by_date[d];
		for (let dev, svcs in devs) {
			if (dev_filter && index(lc(dev), dev_filter) < 0) continue;
			for (let svc, secs in svcs) {
				if (svc_filter && index(lc(svc), svc_filter) < 0) continue;
				if (int(secs) <= 0) continue;
				push(rows, {
					date: d,
					device: dev,
					service: svc,
					seconds: int(secs)
				});
			}
		}
	}

	let summary_device = {};
	let summary_service = {};
	let summary_day = {};
	let total_seconds = 0;

	for (let r in rows) {
		total_seconds += r.seconds;
		summary_device[r.device] = (summary_device[r.device] || 0) + r.seconds;
		summary_service[r.service] = (summary_service[r.service] || 0) + r.seconds;
		summary_day[r.date] = (summary_day[r.date] || 0) + r.seconds;
	}

	return {
		rows: rows,
		total_seconds: total_seconds,
		by_device: summary_device,
		by_service: summary_service,
		by_day: summary_day
	};
};

export function clear_stats(opts) {
	let o = opts || {};
	let mode = o.mode || 'all';
	let live = load_live_stats();
	let rt = load_runtime();

	if (mode === 'all') {
		live.entries = {};
		save_live_stats(live);
		let files = lsdir(STATS_DIR);
		if (files) {
			for (let fn in files) {
				if (match(fn, /\.json$/)) unlink(STATS_DIR + '/' + fn);
			}
		}
		if (o.reset_quotas) {
			rt.rules = {};
			save_runtime(rt);
			flush_to_flash(rt, live);
		}
		return true;
	}

	if (mode === 'device' && o.device) {
		let target = lc(trim(o.device));
		for (let dk in keys(live.entries)) {
			if (lc(dk) === target) delete live.entries[dk];
		}
		save_live_stats(live);
		let files = lsdir(STATS_DIR);
		if (files) {
			for (let fn in files) {
				if (!match(fn, /\.json$/)) continue;
				let p = STATS_DIR + '/' + fn;
				let doc = read_json(p, null);
				if (doc && doc.entries) {
					for (let dk in keys(doc.entries)) {
						if (lc(dk) === target) delete doc.entries[dk];
					}
					write_json_atomic(p, doc);
				}
			}
		}
		return true;
	}

	if (mode === 'older_than' && o.days != null) {
		let days = int(o.days);
		if (days < 0) days = 0;
		let cutoff = today_str(time() - days * 86400);
		let files = lsdir(STATS_DIR);
		if (files) {
			for (let fn in files) {
				let m = match(fn, /^(\d{4}-\d{2}-\d{2})\.json$/);
				if (m && m[1] < cutoff) unlink(STATS_DIR + '/' + fn);
			}
		}
		if (days == 0) {
			live.entries = {};
			save_live_stats(live);
		}
		return true;
	}

	return false;
};
