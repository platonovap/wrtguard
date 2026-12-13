#!/usr/bin/ucode
'use strict';

import * as uci from 'uci';
import {
	RAM_DIR, STATS_DIR, STATE_DIR,
	ensure_dir, get_settings, today_str
} from 'wrtguard.common';
import { apply_firewall, load_rules, read_acct_counters, stop_firewall } from 'wrtguard.nft';
import {
	evaluate_rule_state, flush_to_flash, handle_midnight_rollover,
	load_live_stats, load_runtime, record_activity, save_live_stats, save_runtime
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
let last_blocking = {};
let last_tick = time();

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
		}
		need_reload = false;
		last_tick = now_ts;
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
	let cur_counters = read_acct_counters();
	let state_changed = false;

	for (let r in rules) {
		if (!r.enabled) continue;

		let c_cur = cur_counters[r.id];
		let c_prev = prev_counters[r.id];
		let d_pkts = 0;
		let d_bytes = 0;

		if (c_cur) {
			if (c_prev && c_cur.packets >= c_prev.packets && c_cur.bytes >= c_prev.bytes) {
				d_pkts = c_cur.packets - c_prev.packets;
				d_bytes = c_cur.bytes - c_prev.bytes;
			} else {
				d_pkts = c_cur.packets;
				d_bytes = c_cur.bytes;
			}
			prev_counters[r.id] = { packets: c_cur.packets, bytes: c_cur.bytes };
		}

		if (d_pkts >= settings.activity_min_packets || d_bytes >= settings.activity_min_bytes) {
			let step_sec = (elapsed > 0 && elapsed <= poll_sec * 3) ? elapsed : poll_sec;
			record_activity(rt, st, r, pick_device_label(r), pick_service_label(r), step_sec);
		}

		let eval_st = evaluate_rule_state(r, rt.rules[r.id], now_ts);
		if (last_blocking[r.id] !== eval_st.blocking) {
			log_info('daemon', sprintf('Rule "%s" (%s) state changed: blocking=%s status=%s',
				r.name, r.id, eval_st.blocking ? 'true' : 'false', eval_st.status), settings);
			state_changed = true;
		}
		last_blocking[r.id] = eval_st.blocking;
	}

	save_runtime(rt);
	save_live_stats(st, settings.stats_max_kb);

	if (state_changed) {
		apply_firewall({ quick: true });
		prev_counters = {};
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
