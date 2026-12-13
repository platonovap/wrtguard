'use strict';
'require view';
'require ui';
'require wrtguard.common as wg';

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	todayIso: function() {
		var d = new Date();
		var y = d.getFullYear();
		var m = String(d.getMonth() + 1).padStart(2, '0');
		var day = String(d.getDate()).padStart(2, '0');
		return y + '-' + m + '-' + day;
	},

	load: function() {
		wg.ensureCss();
		var today = this.todayIso();
		return Promise.all([
			wg.rpc.systemStatus(),
			wg.rpc.statsGet(today, today, '', ''),
			wg.rpc.devicesList(),
			wg.rpc.rulesList(),
			wg.rpc.presetsList()
		]);
	},

	renderTable: function(target, res) {
		var rows = (res && res.rows) || [];
		var total = (res && res.total_seconds) || 0;

		target.innerHTML = '';
		target.appendChild(E('div', { 'class': 'wg-banner' }, wg.t('total_time') + ': ' + wg.formatDuration(total)));

		if (!rows.length) {
			target.appendChild(E('p', {}, wg.t('no_stats')));
			return;
		}

		var tbody = E('tbody');
		rows.forEach(function(r) {
			tbody.appendChild(E('tr', {}, [
				E('td', {}, wg.formatDateDisplay(r.date)),
				E('td', {}, r.device),
				E('td', {}, r.service),
				E('td', {}, E('strong', {}, wg.formatDuration(r.seconds)))
			]));
		});

		target.appendChild(E('div', { 'class': 'wg-table-scroll' }, [
			E('table', { 'class': 'wg-table' }, [
				E('thead', {}, [
					E('tr', {}, [
						E('th', {}, wg.t('col_date')),
						E('th', {}, wg.t('col_device')),
						E('th', {}, wg.t('col_service')),
						E('th', {}, wg.t('col_time'))
					])
				]),
				tbody
			])
		]));
	},

	render: function(data) {
		var sysRes = data[0] || {};
		var statsRes = data[1] || {};
		var devRes = data[2] || {};
		var ruleRes = data[3] || {};
		var presetRes = data[4] || {};
		if (sysRes.settings && sysRes.settings.lang)
			wg.setLang(sysRes.settings.lang);

		var today = this.todayIso();
		var fromIn = E('input', { 'type': 'date', 'value': today });
		var toIn = E('input', { 'type': 'date', 'value': today });

		var devSel = E('select', {}, [E('option', { 'value': '' }, wg.t('all_items'))]);
		var seenDevs = {};
		var addDevOpt = function(val, label) {
			if (!val || seenDevs[val]) return;
			seenDevs[val] = true;
			devSel.appendChild(E('option', { 'value': val }, label || val));
		};
		((devRes && devRes.devices) || []).forEach(function(d) {
			var v = d.hostname || d.ip || d.mac;
			addDevOpt(v, (d.display_name || v) + (d.ip ? ' (' + d.ip + ')' : ''));
		});
		Object.keys((statsRes && statsRes.by_device) || {}).forEach(function(dk) {
			addDevOpt(dk, dk);
		});

		var svcSel = E('select', {}, [E('option', { 'value': '' }, wg.t('all_items'))]);
		var seenSvcs = {};
		var addSvcOpt = function(val, label) {
			if (!val || seenSvcs[val]) return;
			seenSvcs[val] = true;
			svcSel.appendChild(E('option', { 'value': val }, label || val));
		};
		((ruleRes && ruleRes.rules) || []).forEach(function(r) {
			addSvcOpt(r.name, r.name);
		});
		((presetRes && presetRes.presets) || []).forEach(function(p) {
			addSvcOpt(p.id, p.name ? (p.name + ' (' + p.id + ')') : p.id);
		});
		Object.keys((statsRes && statsRes.by_service) || {}).forEach(function(sk) {
			addSvcOpt(sk, sk);
		});

		var devIn = E('input', { 'type': 'text', 'placeholder': wg.t('device_filter') });
		var svcIn = E('input', { 'type': 'text', 'placeholder': wg.t('service_filter') });
		var daysIn = E('input', { 'type': 'number', 'min': '0', 'max': '365', 'value': '30', 'style': 'width:76px;' });
		var tableBox = E('div', {});
		var self = this;

		var loadFiltered = function() {
			wg.rpc.statsGet(fromIn.value || '', toIn.value || '', devIn.value.trim(), svcIn.value.trim())
				.then(function(res) { self.renderTable(tableBox, res); });
		};

		devSel.addEventListener('change', function() {
			devIn.value = devSel.value;
			loadFiltered();
		});
		svcSel.addEventListener('change', function() {
			svcIn.value = svcSel.value;
			loadFiltered();
		});

		this.renderTable(tableBox, statsRes);

		return E('div', { 'class': 'wg-wrap' }, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('stats_title'))
			]),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('date_from')), fromIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('date_to')), toIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('device_filter')), devSel, devIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('service_filter')), svcSel, svcIn])
			]),
			E('div', { 'class': 'wg-actions', 'style': 'margin-bottom:14px;' }, [
				E('button', { 'class': 'cbi-button cbi-button-action', 'click': loadFiltered }, wg.t('filter_btn')),
				E('button', {
					'class': 'cbi-button',
					'click': function() {
						wg.rpc.statsFlush().then(function() {
							ui.addNotification(null, E('p', wg.t('flushed_ok')));
							loadFiltered();
						});
					}
				}, wg.t('flush_now')),
				E('button', {
					'class': 'cbi-button cbi-button-negative',
					'click': function() {
						if (!devIn.value.trim()) return;
						if (confirm(wg.t('confirm_clear'))) {
							wg.rpc.statsClear('device', devIn.value.trim(), 0, false).then(function() {
								ui.addNotification(null, E('p', wg.t('cleared_ok')));
								loadFiltered();
							});
						}
					}
				}, wg.t('clear_device')),
				daysIn,
				E('button', {
					'class': 'cbi-button',
					'click': function() {
						if (confirm(wg.t('confirm_clear'))) {
							wg.rpc.statsClear('older_than', '', parseInt(daysIn.value || '30', 10), false).then(function() {
								ui.addNotification(null, E('p', wg.t('cleared_ok')));
								loadFiltered();
							});
						}
					}
				}, wg.t('clear_older')),
				E('button', {
					'class': 'cbi-button cbi-button-negative',
					'click': function() {
						if (confirm(wg.t('confirm_clear'))) {
							wg.rpc.statsClear('all', '', 0, false).then(function() {
								ui.addNotification(null, E('p', wg.t('cleared_ok')));
								loadFiltered();
							});
						}
					}
				}, wg.t('clear_all'))
			]),
			tableBox
		]);
	}
});
