'use strict';
'require view';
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
			wg.rpc.statsGet('', '', '', ''),
			wg.rpc.devicesList()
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
		if (sysRes.settings && sysRes.settings.lang)
			wg.setLang(sysRes.settings.lang);

		var fromIn = E('input', { 'type': 'date' });
		var toIn = E('input', { 'type': 'date' });
		var devIn = E('input', { 'type': 'text', 'placeholder': wg.t('device_filter') });
		var svcIn = E('input', { 'type': 'text', 'placeholder': wg.t('service_filter') });
		var daysIn = E('input', { 'type': 'number', 'min': '0', 'max': '365', 'value': '30', 'style': 'width:76px;' });
		var tableBox = E('div', {});
		var self = this;

		var loadFiltered = function() {
			wg.rpc.statsGet(fromIn.value || '', toIn.value || '', devIn.value.trim(), svcIn.value.trim())
				.then(function(res) { self.renderTable(tableBox, res); });
		};

		this.renderTable(tableBox, statsRes);

		return E('div', { 'class': 'wg-wrap' }, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('stats_title'))
			]),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('date_from')), fromIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('date_to')), toIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('device_filter')), devIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('service_filter')), svcIn])
			]),
			E('div', { 'class': 'wg-actions', 'style': 'margin-bottom:14px;' }, [
				E('button', { 'class': 'cbi-button cbi-button-action', 'click': loadFiltered }, wg.t('filter_btn')),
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
