'use strict';
'require view';
'require poll';
'require ui';
'require wrtguard.common as wg';

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	load: function() {
		wg.ensureCss();
		return Promise.all([
			wg.rpc.systemStatus(),
			wg.rpc.devicesList(),
			wg.rpc.rulesList()
		]);
	},

	renderDeviceCards: function(container, devRes, ruleRes) {
		var devices = (devRes && devRes.devices) || [];
		var rules = (ruleRes && ruleRes.rules) || [];
		var controlled = devices.filter(function(d) { return d.rules && d.rules.length > 0; });

		var wrap = E('div', {});

		// Controlled devices cards
		wrap.appendChild(E('h3', {}, wg.t('active_devices') + ' (' + controlled.length + ')'));

		if (controlled.length === 0 && rules.length === 0) {
			wrap.appendChild(E('div', { 'class': 'wg-banner' }, wg.t('no_controlled_devices')));
		} else {
			var grid = E('div', { 'class': 'wg-grid' });
			var self = this;

			// Render per-rule cards (covers both hostname/MAC/IP/group rules even if device is offline)
			rules.forEach(function(r) {
				var st = r.state || {};
				var used = st.used_sec || 0;
				var limit = st.limit_sec || 0;
				var rem = st.remaining_sec;
				var pct = (limit > 0) ? Math.min(100, Math.round((used / limit) * 100)) : 0;
				var barCls = 'wg-progress-bar' + (pct >= 100 ? ' is-full' : (pct >= 80 ? ' is-warn' : ''));

				var matchedDevs = devices.filter(function(d) {
					return (d.rules || []).some(function(dr) { return dr.id === r.id; });
				});
				var anyOnline = matchedDevs.some(function(d) { return d.online; });

				var customInput = E('input', {
					'type': 'number',
					'min': '1',
					'max': '1440',
					'placeholder': wg.t('custom_min'),
					'style': 'width: 72px; padding: 3px 6px;'
				});

				var card = E('div', { 'class': 'wg-card' }, [
					E('div', { 'class': 'wg-card-head' }, [
						E('div', { 'style': 'min-width: 0;' }, [
							E('div', { 'class': 'wg-card-title' }, r.name),
							E('div', { 'class': 'wg-card-sub' },
								(r.targets || []).join(', ') + ' • ' +
								(anyOnline ? wg.t('online') : wg.t('offline'))
							)
						]),
						E('span', { 'class': wg.statusBadgeClass(st.status) }, wg.statusLabel(st.status))
					]),

					(limit > 0 || st.bonus_remaining_sec > 0) ? E('div', {}, [
						E('div', { 'class': 'wg-meta-row' }, [
							E('span', {}, wg.t('spent') + ': ' + wg.formatDuration(used)),
							E('span', {}, wg.t('remaining') + ': ' +
								(st.bonus_remaining_sec > 0
									? '+' + wg.formatDuration(st.bonus_remaining_sec)
									: (rem != null ? wg.formatDuration(rem) : wg.t('unlimited')))
							)
						]),
						(limit > 0) ? E('div', { 'class': 'wg-progress-wrap', 'style': 'margin-top: 5px;' }, [
							E('div', { 'class': barCls, 'style': 'width:' + pct + '%;' })
						]) : E('span')
					]) : E('div', { 'class': 'wg-meta-row' }, [
						E('span', {}, wg.t('spent') + ': ' + wg.formatDuration(used)),
						E('span', {}, wg.t('unlimited'))
					]),

					E('div', { 'class': 'wg-btn-row' }, [
						E('button', {
							'class': 'cbi-button cbi-button-action',
							'click': function() { self.grantBonus(r.id, 15, container); }
						}, '+15m'),
						E('button', {
							'class': 'cbi-button cbi-button-action',
							'click': function() { self.grantBonus(r.id, 30, container); }
						}, '+30m'),
						E('button', {
							'class': 'cbi-button cbi-button-action',
							'click': function() { self.grantBonus(r.id, 60, container); }
						}, '+1h'),
						customInput,
						E('button', {
							'class': 'cbi-button',
							'click': function() {
								var mins = parseInt(customInput.value, 10);
								if (mins > 0 && mins <= 1440) self.grantBonus(r.id, mins, container);
							}
						}, wg.t('add_custom_bonus'))
					]),

					E('div', { 'class': 'wg-btn-row' }, [
						E('button', {
							'class': 'cbi-button',
							'click': function() { self.toggleRule(r.id, 'paused', !r.paused, container); }
						}, r.paused ? wg.t('resume') : wg.t('pause')),
						E('button', {
							'class': 'cbi-button',
							'click': function() { self.toggleRule(r.id, 'enabled', !r.enabled, container); }
						}, r.enabled ? wg.t('disable') : wg.t('enable')),
						E('button', {
							'class': r.emergency_block ? 'cbi-button cbi-button-positive' : 'cbi-button cbi-button-negative',
							'click': function() { self.toggleRule(r.id, 'emergency_block', !r.emergency_block, container); }
						}, r.emergency_block ? wg.t('unblock_now') : wg.t('block_now'))
					])
				]);
				grid.appendChild(card);
			});
			wrap.appendChild(grid);
		}

		// All discovered network devices summary table
		wrap.appendChild(E('h3', {}, wg.t('all_devices') + ' (' + devices.length + ')'));
		var tbody = E('tbody');
		devices.forEach(function(d) {
			tbody.appendChild(E('tr', {}, [
				E('td', {}, d.display_name || d.mac),
				E('td', {}, (d.ips && d.ips.length) ? d.ips.join(', ') : (d.ip || '-')),
				E('td', {}, d.mac),
				E('td', {}, E('span', {
					'class': d.online ? 'wg-badge wg-badge-ok' : 'wg-badge wg-badge-muted'
				}, d.online ? wg.t('online') : wg.t('offline'))),
				E('td', {}, E('span', {
					'class': wg.statusBadgeClass(d.status || 'uncontrolled')
				}, wg.statusLabel(d.status || 'uncontrolled')))
			]));
		});

		wrap.appendChild(E('div', { 'class': 'wg-table-scroll' }, [
			E('table', { 'class': 'wg-table' }, [
				E('thead', {}, [
					E('tr', {}, [
						E('th', {}, wg.t('col_device')),
						E('th', {}, 'IP'),
						E('th', {}, 'MAC'),
						E('th', {}, 'LAN'),
						E('th', {}, 'WrtGuard')
					])
				]),
				tbody
			])
		]));

		container.innerHTML = '';
		container.appendChild(wrap);
	},

	reloadData: function(container) {
		var self = this;
		return Promise.all([
			wg.rpc.devicesList(),
			wg.rpc.rulesList()
		]).then(function(res) {
			self.renderDeviceCards(container, res[0], res[1]);
		});
	},

	grantBonus: function(ruleId, minutes, container) {
		var self = this;
		wg.rpc.quotaBonus(ruleId, minutes).then(function(r) {
			if (r && r.ok) {
				ui.addNotification(null, E('p', wg.t('bonus_ok') + ' (+' + minutes + 'm)'));
				self.reloadData(container);
			}
		});
	},

	toggleRule: function(ruleId, mode, value, container) {
		var self = this;
		wg.rpc.ruleToggle(ruleId, mode, value).then(function(r) {
			if (r && r.ok) self.reloadData(container);
		});
	},

	render: function(data) {
		var sysRes = data[0] || {};
		var devRes = data[1] || {};
		var ruleRes = data[2] || {};
		if (sysRes.settings && sysRes.settings.lang)
			wg.setLang(sysRes.settings.lang);

		var content = E('div', {});
		var self = this;

		var root = E('div', { 'class': 'wg-wrap' }, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('dashboard_title')),
				E('div', { 'class': 'wg-actions' }, [
					E('button', {
						'class': 'cbi-button cbi-button-action',
						'click': function() { self.reloadData(content); }
					}, wg.t('refresh'))
				])
			]),
			content
		]);

		this.renderDeviceCards(content, devRes, ruleRes);

		poll.add(function() {
			return self.reloadData(content);
		}, 15);

		return root;
	}
});
