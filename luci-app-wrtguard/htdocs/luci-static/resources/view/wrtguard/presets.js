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
			wg.rpc.presetsList(),
			wg.rpc.devicesList()
		]);
	},

	openPresetEdit: function(preset, onSaved) {
		var domIn = E('textarea', { 'rows': '5' }, (preset.domains || []).join('\n'));
		var rxIn = E('textarea', { 'rows': '3' }, (preset.regexes || []).join('\n'));
		var errBox = E('div', { 'class': 'wg-banner is-error', 'style': 'display:none;' });

		ui.showModal(wg.t('edit_preset') + ': ' + preset.name, [
			E('div', { 'class': 'wg-wrap' }, [
				errBox,
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('domains_label')), domIn]),
				E('div', { 'class': 'wg-field', 'style': 'margin-top:8px;' }, [E('label', {}, wg.t('regexes_label')), rxIn]),
				E('div', { 'class': 'wg-actions', 'style': 'justify-content:flex-end; margin-top:12px;' }, [
					E('button', { 'class': 'cbi-button', 'click': function() { ui.hideModal(); } }, wg.t('cancel')),
					E('button', {
						'class': 'cbi-button cbi-button-save',
						'click': function() {
							var doms = wg.splitList(domIn.value);
							for (var i = 0; i < doms.length; i++) {
								if (!wg.validateDomainOrUrl(doms[i])) {
									errBox.textContent = wg.t('err_domain') + ': ' + doms[i];
									errBox.style.display = 'block';
									return;
								}
							}
							var rxs = String(rxIn.value || '').split('\n').map(function(x) { return x.trim(); }).filter(Boolean);
							for (var j = 0; j < rxs.length; j++) {
								var chk = wg.validateRegexSafe(rxs[j]);
								if (!chk.ok) {
									errBox.textContent = chk.error + ': ' + rxs[j];
									errBox.style.display = 'block';
									return;
								}
							}
							wg.rpc.presetSave(
								preset.id,
								preset.name_ru,
								preset.name_en,
								preset.desc_ru,
								preset.desc_en,
								doms,
								rxs,
								preset.ips || [],
								preset.ports || []
							).then(function(res) {
								if (res && res.ok) {
									ui.hideModal();
									ui.addNotification(null, E('p', wg.t('saved_ok')));
									onSaved();
								}
							});
						}
					}, wg.t('save'))
				])
			])
		]);
	},

	render: function(data) {
		var sysRes = data[0] || {};
		var presetRes = data[1] || {};
		var devRes = data[2] || {};
		if (sysRes.settings && sysRes.settings.lang)
			wg.setLang(sysRes.settings.lang);

		var presets = presetRes.presets || [];
		var devices = devRes.devices || [];
		var groups = devRes.groups || [];
		var self = this;

		var targetSel = E('select', {});
		groups.forEach(function(g) {
			targetSel.appendChild(E('option', { 'value': 'group:' + g.id }, '[' + wg.t('target_group') + '] ' + g.name));
		});
		devices.forEach(function(d) {
			var hostOrMac = d.hostname || d.mac;
			var ttype = d.hostname ? 'hostname' : 'mac';
			targetSel.appendChild(E('option', { 'value': ttype + ':' + hostOrMac }, (d.display_name || d.mac) + ' (' + (d.ip || d.mac) + ')'));
		});

		var applyPreset = function(p) {
			var v = targetSel.value;
			if (!v) {
				ui.addNotification(null, E('p', wg.t('err_targets')), 'warning');
				return;
			}
			var sep = v.indexOf(':');
			var ttype = v.slice(0, sep);
			var tval = v.slice(sep + 1);
			wg.rpc.presetApply(p.id, ttype, [tval], '').then(function(res) {
				if (res && res.ok)
					ui.addNotification(null, E('p', wg.t('applied_ok') + ': ' + p.name));
				else
					ui.addNotification(null, E('p', (res && res.error) || wg.t('err_generic')), 'error');
			}, function(err) {
				ui.addNotification(null, E('p', (err && err.message) || wg.t('err_generic')), 'error');
			});
		};

		var makeCards = function(items) {
			var grid = E('div', { 'class': 'wg-grid' });
			items.forEach(function(p) {
				var actions = [
					E('button', {
						'class': 'cbi-button cbi-button-action',
						'click': function() { applyPreset(p); }
					}, wg.t('apply'))
				];
				if (p.kind === 'category') {
					actions.push(E('button', {
						'class': 'cbi-button',
						'click': function() {
							self.openPresetEdit(p, function() { window.location.reload(); });
						}
					}, wg.t('edit')));
				}
				grid.appendChild(E('div', { 'class': 'wg-card' }, [
					E('div', { 'class': 'wg-card-title' }, p.name),
					E('div', { 'class': 'wg-card-sub' }, p.description || ''),
					(p.domains && p.domains.length) ? E('div', { 'class': 'wg-card-sub' },
						p.domains.slice(0, 6).join(', ') + (p.domains.length > 6 ? ' (+' + (p.domains.length - 6) + ')' : '')
					) : E('span'),
					E('div', { 'class': 'wg-btn-row' }, actions)
				]));
			});
			return grid;
		};

		var scenarios = presets.filter(function(p) { return p.kind === 'scenario'; });
		var categories = presets.filter(function(p) { return p.kind === 'category'; });

		return E('div', { 'class': 'wg-wrap' }, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('presets_title'))
			]),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [
					E('label', {}, wg.t('apply_to_device')),
					targetSel
				])
			]),
			E('h3', {}, wg.t('presets_scenarios')),
			makeCards(scenarios),
			E('h3', {}, wg.t('presets_categories')),
			makeCards(categories)
		]);
	}
});
