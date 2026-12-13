'use strict';

import * as api from 'wrtguard.api_core';

return {
	wrtguard: {
		ping: {
			call: function() { return api.api_ping(); }
		},
		version: {
			call: function() { return api.api_version(); }
		},
		devices_list: {
			call: function() { return api.api_devices_list(); }
		},
		group_save: {
			args: { id: 'string', name: 'string', members: [] },
			call: function(req) { return api.api_group_save(req.args); }
		},
		group_delete: {
			args: { id: 'string' },
			call: function(req) { return api.api_group_delete(req.args); }
		},
		rules_list: {
			call: function() { return api.api_rules_list(); }
		},
		rule_validate: {
			args: {
				id: 'string', name: 'string', enabled: true, paused: true, emergency_block: true,
				target_type: 'string', targets: [], rule_type: 'string',
				domains: [], regexes: [], ips: [], ports: [],
				presets: [], schedules: [], daily_limit_min: 0,
				doh_block: true, dot_block: true, quic_block: 'string'
			},
			call: function(req) { return api.api_rule_validate(req.args); }
		},
		rule_save: {
			args: {
				id: 'string', name: 'string', enabled: true, paused: true, emergency_block: true,
				target_type: 'string', targets: [], rule_type: 'string',
				domains: [], regexes: [], ips: [], ports: [],
				presets: [], schedules: [], daily_limit_min: 0,
				doh_block: true, dot_block: true, quic_block: 'string'
			},
			call: function(req) { return api.api_rule_save(req.args); }
		},
		rule_delete: {
			args: { id: 'string' },
			call: function(req) { return api.api_rule_delete(req.args); }
		},
		rule_toggle: {
			args: { id: 'string', mode: 'string', value: true },
			call: function(req) { return api.api_rule_toggle(req.args); }
		},
		presets_list: {
			call: function() { return api.api_presets_list(); }
		},
		preset_save: {
			args: {
				id: 'string', name_ru: 'string', name_en: 'string',
				desc_ru: 'string', desc_en: 'string',
				domains: [], regexes: [], ips: [], ports: []
			},
			call: function(req) { return api.api_preset_save(req.args); }
		},
		preset_apply: {
			args: { preset_id: 'string', target_type: 'string', targets: [], name: 'string' },
			call: function(req) { return api.api_preset_apply(req.args); }
		},
		quota_status: {
			args: { rule_id: 'string' },
			call: function(req) { return api.api_quota_status(req.args); }
		},
		quota_bonus: {
			args: { rule_id: 'string', minutes: 0 },
			call: function(req) { return api.api_quota_bonus(req.args); }
		},
		stats_get: {
			args: { date_from: 'string', date_to: 'string', device: 'string', service: 'string' },
			call: function(req) { return api.api_stats_get(req.args); }
		},
		stats_clear: {
			args: { mode: 'string', device: 'string', days: 0, reset_quotas: true },
			call: function(req) { return api.api_stats_clear(req.args); }
		},
		stats_flush: {
			call: function() { return api.api_stats_flush(); }
		},
		system_status: {
			call: function() { return api.api_system_status(); }
		},
		system_save_settings: {
			args: {
				enabled: true, lang: 'string', poll_interval: 0, flush_interval: 0,
				stats_retention_days: 0, stats_max_kb: 0, dns_intercept: true, block_doh: true, block_dot: true,
				block_quic: 'string', forkop_compat: true, api_enabled: true, api_auth_mode: 'string',
				api_token: 'string', update_mirror: 'string', update_proxy: 'string', lan_iface: 'string',
				log_level: 'string', log_max_kb: 0, log_rotate_count: 0
			},
			call: function(req) { return api.api_system_save_settings(req.args); }
		},
		logs_get: {
			args: { lines: 0, level: 'string' },
			call: function(req) { return api.api_logs_get(req.args); }
		},
		logs_clear: {
			call: function() { return api.api_logs_clear(); }
		},
		system_check_update: {
			args: { mirror: 'string', proxy: 'string' },
			call: function(req) { return api.api_system_check_update(req.args); }
		},
		system_do_update: {
			args: { mirror: 'string', proxy: 'string', version: 'string' },
			call: function(req) { return api.api_system_do_update(req.args); }
		}
	}
};
