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
			wg.rpc.devicesList(),
			wg.rpc.rulesList(),
			wg.rpc.presetsList()
		]);
	},

	openRuleEditor: function(existingRule, devices, groups, presets, onSaved) {
		var r = existingRule ? Object.assign({}, existingRule) : {
			id: '',
			name: '',
			enabled: true,
			paused: false,
			emergency_block: false,
			target_type: 'hostname',
			targets: [],
			rule_type: 'preset',
			domains: [],
			regexes: [],
			ips: [],
			ports: [],
			presets: [],
			schedules: [],
			daily_limit_min: 0,
			doh_block: true,
			dot_block: true,
			quic_block: 'blocked'
		};

		var errBox = E('div', { 'class': 'wg-banner is-error', 'style': 'display:none;' });

		var nameIn = E('input', { 'type': 'text', 'value': r.name || '' });
		var nameErr = E('div', { 'class': 'wg-field-error' });

		var ttypeSel = E('select', {}, [
			E('option', { 'value': 'hostname', 'selected': r.target_type === 'hostname' ? '' : null }, wg.t('target_hostname')),
			E('option', { 'value': 'mac', 'selected': r.target_type === 'mac' ? '' : null }, wg.t('target_mac')),
			E('option', { 'value': 'ip', 'selected': r.target_type === 'ip' ? '' : null }, wg.t('target_ip')),
			E('option', { 'value': 'group', 'selected': r.target_type === 'group' ? '' : null }, wg.t('target_group'))
		]);

		var devPicker = E('select', {}, [E('option', { 'value': '' }, wg.t('pick_device'))]);
		var targetsIn = E('textarea', { 'rows': '2' }, (r.targets || []).join(', '));
		var targetsErr = E('div', { 'class': 'wg-field-error' });

		var populatePicker = function() {
			devPicker.innerHTML = '';
			devPicker.appendChild(E('option', { 'value': '' }, wg.t('pick_device')));
			if (ttypeSel.value === 'group') {
				(groups || []).forEach(function(g) {
					devPicker.appendChild(E('option', { 'value': g.id }, g.name + ' (' + (g.members || []).join(', ') + ')'));
				});
			} else {
				(devices || []).forEach(function(d) {
					var val = (ttypeSel.value === 'mac') ? d.mac : (ttypeSel.value === 'ip' ? (d.ip || d.mac) : (d.hostname || d.mac));
					devPicker.appendChild(E('option', { 'value': val }, (d.display_name || d.mac) + ' [' + (d.ip || '-') + ' / ' + d.mac + ']'));
				});
			}
		};
		populatePicker();
		ttypeSel.addEventListener('change', populatePicker);
		devPicker.addEventListener('change', function() {
			if (!devPicker.value) return;
			var cur = wg.splitList(targetsIn.value);
			if (cur.indexOf(devPicker.value) < 0) cur.push(devPicker.value);
			targetsIn.value = cur.join(', ');
			devPicker.value = '';
			validateInline();
		});

		var rtypeSel = E('select', {}, [
			E('option', { 'value': 'preset', 'selected': r.rule_type === 'preset' ? '' : null }, wg.t('type_preset')),
			E('option', { 'value': 'domain', 'selected': r.rule_type === 'domain' ? '' : null }, wg.t('type_domain')),
			E('option', { 'value': 'regex', 'selected': r.rule_type === 'regex' ? '' : null }, wg.t('type_regex')),
			E('option', { 'value': 'ip_port', 'selected': r.rule_type === 'ip_port' ? '' : null }, wg.t('type_ip_port')),
			E('option', { 'value': 'full_block', 'selected': r.rule_type === 'full_block' ? '' : null }, wg.t('type_full_block'))
		]);

		var domainsIn = E('textarea', { 'rows': '3', 'placeholder': 'youtube.com\nhttps://tiktok.com' }, (r.domains || []).join('\n'));
		var domainsErr = E('div', { 'class': 'wg-field-error' });

		var regexIn = E('textarea', { 'rows': '2', 'placeholder': '^(.*\\.)?youtube\\.com$' }, (r.regexes || []).join('\n'));
		var regexErr = E('div', { 'class': 'wg-field-error' });

		var ipsIn = E('textarea', { 'rows': '2', 'placeholder': '1.2.3.4/32' }, (r.ips || []).join('\n'));
		var ipsErr = E('div', { 'class': 'wg-field-error' });

		var portsIn = E('input', { 'type': 'text', 'value': (r.ports || []).join(', '), 'placeholder': '443, udp/50000-50100' });
		var portsErr = E('div', { 'class': 'wg-field-error' });

		var limitIn = E('input', { 'type': 'number', 'min': '0', 'max': '1440', 'value': String(r.daily_limit_min || 0) });
		var limitErr = E('div', { 'class': 'wg-field-error' });

		var dohCb = E('input', { 'type': 'checkbox', 'checked': r.doh_block !== false ? '' : null });
		var dotCb = E('input', { 'type': 'checkbox', 'checked': r.dot_block !== false ? '' : null });
		var quicSel = E('select', {}, [
			E('option', { 'value': 'blocked', 'selected': r.quic_block === 'blocked' ? '' : null }, wg.t('quic_blocked')),
			E('option', { 'value': 'all', 'selected': r.quic_block === 'all' ? '' : null }, wg.t('quic_all')),
			E('option', { 'value': 'off', 'selected': r.quic_block === 'off' ? '' : null }, wg.t('quic_off'))
		]);

		var presetCbs = {};
		var presetBox = E('div', { 'class': 'wg-days-row' });
		(presets || []).filter(function(p) { return p.kind === 'category'; }).forEach(function(p) {
			var cb = E('input', { 'type': 'checkbox', 'checked': (r.presets || []).indexOf(p.id) >= 0 ? '' : null });
			presetCbs[p.id] = cb;
			presetBox.appendChild(E('label', { 'class': 'wg-day-pill' }, [cb, E('span', {}, p.name)]));
		});

		var schedules = (r.schedules || []).map(function(s) {
			return { days: (s.days || []).slice(), start: s.start || '22:00', end: s.end || '07:00' };
		});
		var schedBox = E('div', {});
		var schedErr = E('div', { 'class': 'wg-field-error' });

		var renderScheds = function() {
			schedBox.innerHTML = '';
			schedules.forEach(function(sc, idx) {
				var dayLabels = wg.t('days');
				var dayPills = E('div', { 'class': 'wg-days-row' });
				for (var d = 1; d <= 7; d++) {
					(function(dayNum) {
						var cb = E('input', { 'type': 'checkbox', 'checked': sc.days.indexOf(dayNum) >= 0 ? '' : null });
						cb.addEventListener('change', function() {
							if (cb.checked && sc.days.indexOf(dayNum) < 0) sc.days.push(dayNum);
							if (!cb.checked) sc.days = sc.days.filter(function(x) { return x !== dayNum; });
							validateInline();
						});
						dayPills.appendChild(E('label', { 'class': 'wg-day-pill' }, [cb, E('span', {}, dayLabels[dayNum - 1])]));
					})(d);
				}
				var stIn = E('input', { 'type': 'time', 'value': sc.start });
				var enIn = E('input', { 'type': 'time', 'value': sc.end });
				stIn.addEventListener('change', function() { sc.start = stIn.value; validateInline(); });
				enIn.addEventListener('change', function() { sc.end = enIn.value; validateInline(); });
				var delBtn = E('button', {
					'type': 'button',
					'class': 'cbi-button cbi-button-negative',
					'click': function() { schedules.splice(idx, 1); renderScheds(); validateInline(); }
				}, '×');
				schedBox.appendChild(E('div', { 'class': 'wg-sched-row' }, [
					dayPills, stIn, E('span', {}, '—'), enIn, delBtn
				]));
			});
		};
		renderScheds();

		var validateInline = function() {
			var ok = true;
			nameErr.textContent = nameIn.value.trim() ? '' : wg.t('err_name');
			if (!nameIn.value.trim()) ok = false;

			var tgts = wg.splitList(targetsIn.value);
			targetsErr.textContent = '';
			if (!tgts.length) {
				targetsErr.textContent = wg.t('err_targets');
				ok = false;
			} else if (ttypeSel.value === 'mac') {
				for (var i = 0; i < tgts.length; i++) if (!wg.validateMac(tgts[i])) { targetsErr.textContent = wg.t('err_mac') + ': ' + tgts[i]; ok = false; break; }
			} else if (ttypeSel.value === 'ip') {
				for (var j = 0; j < tgts.length; j++) if (!wg.validateIpCidr(tgts[j])) { targetsErr.textContent = wg.t('err_ip') + ': ' + tgts[j]; ok = false; break; }
			}

			domainsErr.textContent = '';
			wg.splitList(domainsIn.value).forEach(function(d) {
				if (!wg.validateDomainOrUrl(d)) { domainsErr.textContent = wg.t('err_domain') + ': ' + d; ok = false; }
			});

			regexErr.textContent = '';
			String(regexIn.value || '').split('\n').map(function(x) { return x.trim(); }).filter(Boolean).forEach(function(rx) {
				var chk = wg.validateRegexSafe(rx);
				if (!chk.ok) { regexErr.textContent = chk.error + ': ' + rx; ok = false; }
			});

			ipsErr.textContent = '';
			wg.splitList(ipsIn.value).forEach(function(ip) {
				if (!wg.validateIpCidr(ip)) { ipsErr.textContent = wg.t('err_ip') + ': ' + ip; ok = false; }
			});

			portsErr.textContent = '';
			wg.splitList(portsIn.value).forEach(function(pt) {
				if (!wg.validatePortSpec(pt)) { portsErr.textContent = wg.t('err_port') + ': ' + pt; ok = false; }
			});

			var lim = parseInt(limitIn.value || '0', 10);
			limitErr.textContent = (lim >= 0 && lim <= 1440) ? '' : wg.t('err_quota');
			if (lim < 0 || lim > 1440) ok = false;

			var scRes = wg.validateSchedules(schedules);
			schedErr.textContent = scRes.ok ? '' : scRes.error;
			if (!scRes.ok) ok = false;

			return ok;
		};

		[nameIn, targetsIn, domainsIn, regexIn, ipsIn, portsIn, limitIn].forEach(function(el) {
			el.addEventListener('input', validateInline);
		});

		var modalContent = E('div', { 'class': 'wg-wrap' }, [
			errBox,
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('rule_name')), nameIn, nameErr]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('rule_type')), rtypeSel]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('target_type')), ttypeSel]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('pick_device')), devPicker])
			]),
			E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('targets')), targetsIn, targetsErr]),
			E('div', { 'class': 'wg-field', 'style': 'margin-top:8px;' }, [E('label', {}, wg.t('presets_select')), presetBox]),
			E('div', { 'class': 'wg-form-grid', 'style': 'margin-top:8px;' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('domains_label')), domainsIn, domainsErr]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('regexes_label')), regexIn, regexErr]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('ips_label')), ipsIn, ipsErr]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('ports_label')), portsIn, portsErr])
			]),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('daily_limit_min')), limitIn, limitErr]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('quic_mode')), quicSel])
			]),
			E('div', { 'class': 'wg-days-row', 'style': 'margin-bottom:10px;' }, [
				E('label', { 'class': 'wg-day-pill' }, [dohCb, E('span', {}, wg.t('block_doh'))]),
				E('label', { 'class': 'wg-day-pill' }, [dotCb, E('span', {}, wg.t('block_dot'))])
			]),
			E('div', { 'class': 'wg-field' }, [
				E('label', {}, wg.t('schedules')),
				schedBox,
				schedErr,
				E('div', {}, [
					E('button', {
						'type': 'button',
						'class': 'cbi-button',
						'click': function() {
							schedules.push({ days: [1, 2, 3, 4, 5], start: '22:00', end: '07:00' });
							renderScheds();
							validateInline();
						}
					}, '+ ' + wg.t('add_schedule'))
				])
			]),
			E('div', { 'class': 'wg-actions', 'style': 'justify-content:flex-end; margin-top:14px;' }, [
				E('button', {
					'type': 'button',
					'class': 'cbi-button',
					'click': function() { ui.hideModal(); }
				}, wg.t('cancel')),
				E('button', {
					'type': 'button',
					'class': 'cbi-button cbi-button-save',
					'click': function() {
						if (!validateInline()) return;
						var selPresets = Object.keys(presetCbs).filter(function(pid) { return presetCbs[pid].checked; });
						var rxList = String(regexIn.value || '').split('\n').map(function(x) { return x.trim(); }).filter(Boolean);
						var schedStrings = schedules.map(function(s) {
							return s.days.join(',') + '|' + s.start + '-' + s.end;
						});
						wg.rpc.ruleSave(
							r.id || '',
							nameIn.value.trim(),
							r.enabled !== false,
							!!r.paused,
							!!r.emergency_block,
							ttypeSel.value,
							wg.splitList(targetsIn.value),
							rtypeSel.value,
							wg.splitList(domainsIn.value),
							rxList,
							wg.splitList(ipsIn.value),
							wg.splitList(portsIn.value),
							selPresets,
							schedStrings,
							parseInt(limitIn.value || '0', 10),
							dohCb.checked,
							dotCb.checked,
							quicSel.value
						).then(function(res) {
							if (res && res.ok) {
								ui.hideModal();
								ui.addNotification(null, E('p', wg.t('saved_ok')));
								onSaved();
							} else {
								errBox.textContent = (res && res.error) ? res.error : 'Error';
								errBox.style.display = 'block';
							}
						});
					}
				}, wg.t('save'))
			])
		]);

		ui.showModal(r.id ? wg.t('edit') : wg.t('add_rule'), [modalContent]);
	},

	renderBody: function(container, devRes, ruleRes, presetRes) {
		var devices = (devRes && devRes.devices) || [];
		var groups = (devRes && devRes.groups) || [];
		var rules = (ruleRes && ruleRes.rules) || [];
		var presets = (presetRes && presetRes.presets) || [];
		var self = this;

		var refresh = function() {
			return Promise.all([
				wg.rpc.devicesList(),
				wg.rpc.rulesList(),
				wg.rpc.presetsList()
			]).then(function(r) {
				self.renderBody(container, r[0], r[1], r[2]);
			});
		};

		var ruleRows = E('tbody');
		rules.forEach(function(r) {
			var st = r.state || {};
			var details = [];
			if (r.presets && r.presets.length) details.push(r.presets.join(', '));
			if (r.domains && r.domains.length) details.push(r.domains.slice(0, 3).join(', ') + (r.domains.length > 3 ? '...' : ''));
			if (r.regexes && r.regexes.length) details.push('regex(' + r.regexes.length + ')');
			if (r.daily_limit_min > 0) details.push(r.daily_limit_min + 'm/d');

			ruleRows.appendChild(E('tr', {}, [
				E('td', {}, E('strong', {}, r.name)),
				E('td', {}, r.target_type + ': ' + (r.targets || []).join(', ')),
				E('td', {}, details.join(' • ') || r.rule_type),
				E('td', {}, E('span', { 'class': wg.statusBadgeClass(st.status) }, wg.statusLabel(st.status))),
				E('td', {}, E('div', { 'class': 'wg-btn-row' }, [
					E('button', {
						'class': 'cbi-button',
						'click': function() { self.openRuleEditor(r, devices, groups, presets, refresh); }
					}, wg.t('edit')),
					E('button', {
						'class': 'cbi-button',
						'click': function() {
							wg.rpc.ruleToggle(r.id, 'enabled', !r.enabled).then(refresh);
						}
					}, r.enabled ? wg.t('disable') : wg.t('enable')),
					E('button', {
						'class': 'cbi-button cbi-button-negative',
						'click': function() {
							if (confirm(wg.t('confirm_delete')))
								wg.rpc.ruleDelete(r.id).then(refresh);
						}
					}, wg.t('delete'))
				]))
			]));
		});

		// Groups section
		var grpNameIn = E('input', { 'type': 'text', 'placeholder': wg.t('group_name') });
		var grpMemIn = E('input', { 'type': 'text', 'placeholder': wg.t('group_members') });
		var grpRows = E('tbody');
		groups.forEach(function(g) {
			grpRows.appendChild(E('tr', {}, [
				E('td', {}, g.name),
				E('td', {}, (g.members || []).join(', ')),
				E('td', {}, E('button', {
					'class': 'cbi-button cbi-button-negative',
					'click': function() {
						if (confirm(wg.t('confirm_delete')))
							wg.rpc.groupDelete(g.id).then(refresh);
					}
				}, wg.t('delete')))
			]));
		});

		container.innerHTML = '';
		container.appendChild(E('div', {}, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('rules_title')),
				E('div', { 'class': 'wg-actions' }, [
					E('button', {
						'class': 'cbi-button cbi-button-add',
						'click': function() { self.openRuleEditor(null, devices, groups, presets, refresh); }
					}, '+ ' + wg.t('add_rule')),
					E('button', { 'class': 'cbi-button', 'click': refresh }, wg.t('refresh'))
				])
			]),
			E('div', { 'class': 'wg-table-scroll' }, [
				E('table', { 'class': 'wg-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, wg.t('rule_name')),
							E('th', {}, wg.t('col_device')),
							E('th', {}, wg.t('rule_type')),
							E('th', {}, wg.t('col_status')),
							E('th', {}, '')
						])
					]),
					ruleRows
				])
			]),
			E('h3', { 'style': 'margin-top:20px;' }, wg.t('groups_title')),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('group_name')), grpNameIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('group_members')), grpMemIn])
			]),
			E('div', { 'style': 'margin-bottom:14px;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-add',
					'click': function() {
						if (!grpNameIn.value.trim() || !wg.splitList(grpMemIn.value).length) return;
						wg.rpc.groupSave('', grpNameIn.value.trim(), wg.splitList(grpMemIn.value)).then(refresh);
					}
				}, '+ ' + wg.t('add_group'))
			]),
			E('div', { 'class': 'wg-table-scroll' }, [
				E('table', { 'class': 'wg-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, wg.t('group_name')),
							E('th', {}, wg.t('group_members')),
							E('th', {}, '')
						])
					]),
					grpRows
				])
			])
		]));
	},

	render: function(data) {
		var sysRes = data[0] || {};
		if (sysRes.settings && sysRes.settings.lang)
			wg.setLang(sysRes.settings.lang);
		var container = E('div', { 'class': 'wg-wrap' });
		this.renderBody(container, data[1], data[2], data[3]);
		return container;
	}
});
