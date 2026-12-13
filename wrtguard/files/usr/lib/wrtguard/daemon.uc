#!/usr/bin/ucode
'use strict';

import * as uci from 'uci';
import {
	RAM_DIR, STATS_DIR, STATE_DIR,
	ensure_dir, get_settings, today_str
} from 'wrtguard.common';
import { apply_firewall, load_rules, read_acct_snapshot, read_blk_counters, refresh_dns_elements, stop_firewall } from 'wrtguard.nft';
import { discover_devices } from 'wrtguard.devices';
import {
	evaluate_rule_state, flush_to_flash, handle_midnight_rollover,
	load_live_stats, load_runtime, record_activity, record_device_activity, save_live_stats, save_runtime
} from 'wrtguard.stats';
import { log_debug, log_error, log_info, log_warn } from 'wrtguard.logger';

let running = true;
let need_reload = true;

signal('SIGTERM', function() { running = false; });
signal('SIGINT', function() { running = false; });
signal('SIGHUP', function() { need_reload = true; });

ensure_dir(RAM_DIR);
ensure_dir(STATS_DIR);
ensure_dir(STATE_DIR);

let prev_counters = {};
let prev_blk_counters = {};
let prev_dev_counters = {};
let last_blocking = {};
let last_tick = time();
let last_dns_refresh = 0;

function calc_delta(cur, prev) {
	if (!cur) return { packets: 0, bytes: 0 };
	if (prev && cur.packets >= prev.packets && cur.bytes >= prev.bytes) {
		return {
			packets: cur.packets - prev.packets,
			bytes: cur.bytes - prev.bytes
		};
	}
	return { packets: cur.packets, bytes: cur.bytes };
};

function pick_service_label(rule) {
	if (rule.presets && length(rule.presets) > 0)
		return join(', ', rule.presets);
	return rule.name || rule.id;
};

function pick_device_label(rule) {
	if (rule.targets && length(rule.targets) > 0)
		return join(', ', rule.targets);
	return 'device';
};

function sync_blocking_map(rules, rt, now_ts) {
	let m = {};
	for (let r in rules) {
		let st = evaluate_rule_state(r, rt.rules[r.id], now_ts);
		m[r.id] = st.blocking;
	}
	return m;
};

// Initial apply
let cursor = uci.cursor();
let settings = get_settings(cursor);
let rt = load_runtime();
let st = load_live_stats();

log_info('daemon', 'Starting wrtguard daemon (log_level=' + settings.log_level + ')', settings);

if (settings.enabled) {
	let res = apply_firewall({ quick: false });
	if (!res || !res.ok)
		log_error('daemon', 'Initial apply_firewall failed: ' + ((res && res.error) || 'unknown'), settings);
	let init_rules = load_rules(cursor);
	last_blocking = sync_blocking_map(init_rules, rt, time());
	need_reload = false;
}

while (running) {
	sleep(1000);
	if (!running) break;

	let now_ts = time();
	let poll_sec = (settings.poll_interval >= 10) ? settings.poll_interval : 30;

	if (need_reload) {
		cursor = uci.cursor();
		settings = get_settings(cursor);
		log_info('daemon', 'Reloading configuration and firewall rules', settings);
		if (!settings.enabled) {
			stop_firewall();
			last_blocking = {};
		} else {
			let rres = apply_firewall({ quick: false });
			if (!rres || !rres.ok)
				log_error('daemon', 'Reload apply_firewall failed: ' + ((rres && rres.error) || 'unknown'), settings);
			let rules = load_rules(cursor);
			rt = load_runtime();
			last_blocking = sync_blocking_map(rules, rt, now_ts);
			prev_counters = {};
			prev_blk_counters = {};
			prev_dev_counters = {};
		}
		need_reload = false;
		last_tick = now_ts;
		last_dns_refresh = now_ts;
		continue;
	}

	if ((now_ts - last_tick) < poll_sec)
		continue;

	let elapsed = now_ts - last_tick;
	last_tick = now_ts;

	cursor = uci.cursor();
	settings = get_settings(cursor);
	if (!settings.enabled)
		continue;

	rt = load_runtime();
	st = load_live_stats();
	handle_midnight_rollover(rt, st, settings.stats_retention_days, settings.stats_max_kb);

	let rules = load_rules(cursor);
	let acct_snap = read_acct_snapshot();
	let cur_counters = acct_snap.rules || {};
	let cur_dev_counters = acct_snap.devices || {};
	let cur_blk_counters = read_blk_counters();
	let state_changed = false;
	let step_sec = (elapsed > 0 && elapsed <= poll_sec * 3) ? elapsed : poll_sec;

	for (let r in rules) {
		if (!r.enabled) continue;

		let c_cur = cur_counters[r.id];
		if (c_cur) {
			let d = calc_delta(c_cur, prev_counters[r.id]);
			prev_counters[r.id] = { packets: c_cur.packets, bytes: c_cur.bytes };
			if (d.packets >= settings.activity_min_packets || d.bytes >= settings.activity_min_bytes)
				record_activity(rt, st, r, pick_device_label(r), pick_service_label(r), step_sec);
		}

		let b_cur = cur_blk_counters[r.id];
		if (b_cur) {
			let bd = calc_delta(b_cur, prev_blk_counters[r.id]);
			prev_blk_counters[r.id] = { packets: b_cur.packets, bytes: b_cur.bytes };
			if (bd.packets >= 2) {
				let blk_tag = (settings.lang === 'en') ? ' [blocked]' : ' [блок]';
				record_device_activity(st, pick_device_label(r), pick_service_label(r) + blk_tag, step_sec);
			}
		}

		let eval_st = evaluate_rule_state(r, rt.rules[r.id], now_ts);
		if (last_blocking[r.id] !== eval_st.blocking) {
			log_info('daemon', sprintf('Rule "%s" (%s) state changed: blocking=%s status=%s',
				r.name, r.id, eval_st.blocking ? 'true' : 'false', eval_st.status), settings);
			state_changed = true;
		}
		last_blocking[r.id] = eval_st.blocking;
	}

	// Track general internet activity per discovered LAN/Wi-Fi device
	if (length(keys(cur_dev_counters)) > 0) {
		let devs = discover_devices(cursor);
		let dev_names = {};
		for (let dv in devs) {
			if (dv && dv.mac) dev_names[lc(dv.mac)] = dv.display_name || dv.hostname || dv.mac;
		}
		let gen_svc = (settings.lang === 'en') ? 'Internet (total)' : 'Интернет (всего)';
		for (let mac, d_cur in cur_dev_counters) {
			let dd = calc_delta(d_cur, prev_dev_counters[mac]);
			prev_dev_counters[mac] = { packets: d_cur.packets, bytes: d_cur.bytes };
			if (dd.packets >= settings.activity_min_packets || dd.bytes >= settings.activity_min_bytes) {
				let d_label = dev_names[lc(mac)] || mac;
				record_device_activity(st, d_label, gen_svc, step_sec);
			}
		}
	}

	save_runtime(rt);
	save_live_stats(st, settings.stats_max_kb);

	if (state_changed) {
		apply_firewall({ quick: true });
		prev_counters = {};
		prev_blk_counters = {};
		prev_dev_counters = {};
	} else if ((now_ts - last_dns_refresh) >= 60) {
		refresh_dns_elements(cursor, 20);
		last_dns_refresh = now_ts;
	}

	let flush_sec = ((settings.flush_interval > 0) ? settings.flush_interval : 15) * 60;
	if ((now_ts - (rt.last_flush_ts || 0)) >= flush_sec) {
		log_debug('daemon', 'Periodic flush of stats and runtime state to flash', settings);
		flush_to_flash(rt, st, settings.stats_max_kb);
	}
}

// Graceful shutdown: flush live RAM counters to flash
log_info('daemon', 'Shutting down wrtguard daemon, flushing stats to flash', settings);
flush_to_flash(load_runtime(), load_live_stats());
