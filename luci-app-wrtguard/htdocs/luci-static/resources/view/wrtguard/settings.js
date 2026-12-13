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
			wg.rpc.logsGet(200, '')
		]);
	},

	render: function(data) {
		var sysRes = Array.isArray(data) ? (data[0] || {}) : (data || {});
		var logsRes = Array.isArray(data) ? (data[1] || {}) : {};
		var s = (sysRes && sysRes.settings) || {};
		var env = (sysRes && sysRes.environment) || {};
		var ow = (sysRes && sysRes.openwrt) || {};
		if (s.lang) wg.setLang(s.lang);

		var enabledCb = E('input', { 'type': 'checkbox', 'checked': s.enabled !== false ? '' : null });
		var langSel = E('select', {}, [
			E('option', { 'value': 'ru', 'selected': s.lang !== 'en' ? '' : null }, 'Русский (ru)'),
			E('option', { 'value': 'en', 'selected': s.lang === 'en' ? '' : null }, 'English (en)')
		]);
		var pollIn = E('input', { 'type': 'number', 'min': '10', 'max': '300', 'value': String(s.poll_interval || 30) });
		var flushIn = E('input', { 'type': 'number', 'min': '5', 'max': '120', 'value': String(s.flush_interval || 15) });
		var retIn = E('input', { 'type': 'number', 'min': '1', 'max': '365', 'value': String(s.stats_retention_days || 30) });
		var maxKbIn = E('input', { 'type': 'number', 'min': '64', 'max': '102400', 'value': String(s.stats_max_kb || 1024) });
		var lanIn = E('input', { 'type': 'text', 'value': s.lan_iface || 'br-lan' });

		var dnsCb = E('input', { 'type': 'checkbox', 'checked': s.dns_intercept !== false ? '' : null });
		var dohCb = E('input', { 'type': 'checkbox', 'checked': s.block_doh !== false ? '' : null });
		var dotCb = E('input', { 'type': 'checkbox', 'checked': s.block_dot !== false ? '' : null });
		var quicSel = E('select', {}, [
			E('option', { 'value': 'blocked', 'selected': s.block_quic === 'blocked' ? '' : null }, wg.t('quic_blocked')),
			E('option', { 'value': 'all', 'selected': s.block_quic === 'all' ? '' : null }, wg.t('quic_all')),
			E('option', { 'value': 'off', 'selected': s.block_quic === 'off' ? '' : null }, wg.t('quic_off'))
		]);
		var forkopCb = E('input', { 'type': 'checkbox', 'checked': s.forkop_compat !== false ? '' : null });

		var apiCb = E('input', { 'type': 'checkbox', 'checked': s.api_enabled !== false ? '' : null });
		var authSel = E('select', {}, [
			E('option', { 'value': 'both', 'selected': s.api_auth_mode === 'both' ? '' : null }, wg.t('auth_both')),
			E('option', { 'value': 'token', 'selected': s.api_auth_mode === 'token' ? '' : null }, wg.t('auth_token')),
			E('option', { 'value': 'ubus', 'selected': s.api_auth_mode === 'ubus' ? '' : null }, wg.t('auth_ubus'))
		]);
		var tokIn = E('input', { 'type': 'password', 'value': s.api_token_set ? '__KEEP__' : '', 'placeholder': 'secret-token' });

		var mirrorIn = E('input', { 'type': 'text', 'value': s.update_mirror || 'https://gh-proxy.com/https://github.com' });
		var proxyIn = E('input', { 'type': 'text', 'value': s.update_proxy || '', 'placeholder': 'http://127.0.0.1:8080' });
		var updOut = E('div', { 'class': 'wg-banner', 'style': 'display:none;' });

		var logLevelSel = E('select', {}, [
			E('option', { 'value': 'off', 'selected': s.log_level === 'off' ? '' : null }, wg.t('log_level_off')),
			E('option', { 'value': 'error', 'selected': s.log_level === 'error' ? '' : null }, wg.t('log_level_error')),
			E('option', { 'value': 'warn', 'selected': s.log_level === 'warn' ? '' : null }, wg.t('log_level_warn')),
			E('option', { 'value': 'info', 'selected': (!s.log_level || s.log_level === 'info') ? '' : null }, wg.t('log_level_info')),
			E('option', { 'value': 'debug', 'selected': s.log_level === 'debug' ? '' : null }, wg.t('log_level_debug'))
		]);
		var logMaxKbIn = E('input', { 'type': 'number', 'min': '16', 'max': '4096', 'value': String(s.log_max_kb || 256) });
		var logRotateIn = E('input', { 'type': 'number', 'min': '0', 'max': '10', 'value': String((s.log_rotate_count != null) ? s.log_rotate_count : 3) });

		var logFilterSel = E('select', {}, [
			E('option', { 'value': '' }, wg.t('log_all')),
			E('option', { 'value': 'error' }, 'ERROR'),
			E('option', { 'value': 'warn' }, 'WARN'),
			E('option', { 'value': 'info' }, 'INFO'),
			E('option', { 'value': 'debug' }, 'DEBUG')
		]);
		var logLinesIn = E('input', { 'type': 'number', 'min': '20', 'max': '1000', 'value': '200', 'style': 'width:84px;' });
		var logMeta = E('div', { 'class': 'wg-card-sub' }, '');
		var logPre = E('pre', {
			'style': 'max-height:300px; overflow:auto; margin:0; padding:10px; border-radius:6px; background:rgba(0,0,0,0.06); font-size:0.8rem; line-height:1.4; white-space:pre-wrap; word-break:break-word;'
		}, '');

		var renderLogs = function(lr) {
			var lines = (lr && lr.lines) || [];
			var szKb = ((lr && lr.size_bytes) ? (lr.size_bytes / 1024).toFixed(1) : '0.0');
			var rotCount = (lr && lr.rotated_files) ? lr.rotated_files.length : 0;
			logMeta.textContent = wg.t('log_size') + ': ' + szKb + ' KB / ' + ((lr && lr.log_max_kb) || 256) + ' KB' +
				(rotCount > 0 ? (' (+' + rotCount + ' rot)') : '');
			logPre.textContent = lines.length ? lines.join('\n') : wg.t('log_empty');
		};
		renderLogs(logsRes);

		var reloadLogs = function() {
			wg.rpc.logsGet(parseInt(logLinesIn.value || '200', 10), logFilterSel.value).then(renderLogs);
		};
		logFilterSel.addEventListener('change', reloadLogs);

		var saveSettings = function() {
			wg.rpc.systemSaveSettings(
				enabledCb.checked,
				langSel.value,
				parseInt(pollIn.value || '30', 10),
				parseInt(flushIn.value || '15', 10),
				parseInt(retIn.value || '30', 10),
				parseInt(maxKbIn.value || '1024', 10),
				dnsCb.checked,
				dohCb.checked,
				dotCb.checked,
				quicSel.value,
				forkopCb.checked,
				apiCb.checked,
				authSel.value,
				tokIn.value,
				mirrorIn.value.trim(),
				proxyIn.value.trim(),
				lanIn.value.trim() || 'br-lan',
				logLevelSel.value,
				parseInt(logMaxKbIn.value || '256', 10),
				parseInt(logRotateIn.value || '3', 10)
			).then(function(res) {
				if (res && res.ok) {
					ui.addNotification(null, E('p', wg.t('saved_ok')));
					if (res.settings && res.settings.lang !== wg.lang)
						window.location.reload();
				}
			});
		};

		return E('div', { 'class': 'wg-wrap' }, [
			E('div', { 'class': 'wg-header' }, [
				E('h2', {}, wg.t('settings_title')),
				E('button', { 'class': 'cbi-button cbi-button-save', 'click': saveSettings }, wg.t('save'))
			]),

			E('div', { 'class': 'wg-card', 'style': 'margin-bottom:14px;' }, [
				E('div', { 'class': 'wg-card-title' }, wg.t('compat_status')),
				E('div', { 'class': 'wg-meta-row' }, [
					E('span', {}, 'WrtGuard: v' + (sysRes.version || '1.0.0') + ' | OpenWrt: ' + (ow.distrib_release || '-') + ' (' + (ow.pkg_mgr || 'opkg') + ')'),
					E('span', {}, wg.t('nft_table') + ': ' + (env.wrtguard_table_active ? wg.t('yes') : wg.t('no'))),
					E('span', {}, wg.t('dnsmasq_nftset') + ': ' + (env.dnsmasq_nftset ? wg.t('yes') : wg.t('no'))),
					E('span', {}, wg.t('forkop_detected') + ': ' + (env.forkop_detected ? wg.t('yes') : wg.t('no')))
				]),
				(!env.dnsmasq_nftset) ? E('div', { 'class': 'wg-card-sub', 'style': 'margin-top:6px;' }, wg.t('dnsmasq_nftset_hint')) : E('span')
			]),

			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('ui_lang')), langSel]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('lan_iface')), lanIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('poll_interval')), pollIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('flush_interval')), flushIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('retention_days')), retIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('stats_max_kb')), maxKbIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('quic_mode')), quicSel])
			]),

			E('div', { 'class': 'wg-days-row', 'style': 'margin-bottom:14px;' }, [
				E('label', { 'class': 'wg-day-pill' }, [enabledCb, E('span', {}, wg.t('srv_enabled'))]),
				E('label', { 'class': 'wg-day-pill' }, [dnsCb, E('span', {}, wg.t('dns_intercept'))]),
				E('label', { 'class': 'wg-day-pill' }, [dohCb, E('span', {}, wg.t('block_doh'))]),
				E('label', { 'class': 'wg-day-pill' }, [dotCb, E('span', {}, wg.t('block_dot'))]),
				E('label', { 'class': 'wg-day-pill' }, [forkopCb, E('span', {}, wg.t('forkop_compat'))])
			]),

			E('h3', {}, wg.t('api_settings')),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('api_auth_mode')), authSel]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('api_token')), tokIn])
			]),
			E('div', { 'class': 'wg-days-row', 'style': 'margin-bottom:14px;' }, [
				E('label', { 'class': 'wg-day-pill' }, [apiCb, E('span', {}, wg.t('api_enabled'))])
			]),

			E('h3', {}, wg.t('update_section')),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('update_mirror')), mirrorIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('update_proxy')), proxyIn])
			]),
			E('div', { 'class': 'wg-actions', 'style': 'margin-bottom:12px;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() {
						updOut.style.display = 'block';
						updOut.className = 'wg-banner';
						updOut.textContent = '...';
						wg.rpc.systemCheckUpdate(mirrorIn.value.trim(), proxyIn.value.trim()).then(function(r) {
							if (!r || !r.ok) {
								updOut.className = 'wg-banner is-error';
								updOut.textContent = (r && r.error) || wg.t('err_generic');
							} else if (r.update_available) {
								updOut.className = 'wg-banner is-ok';
								updOut.textContent = wg.t('update_available') + 'v' + r.latest_version;
							} else {
								updOut.className = 'wg-banner is-ok';
								updOut.textContent = wg.t('up_to_date') + 'v' + r.current_version;
							}
						});
					}
				}, wg.t('check_update')),
				E('button', {
					'class': 'cbi-button cbi-button-positive',
					'click': function() {
						updOut.style.display = 'block';
						updOut.className = 'wg-banner';
						updOut.textContent = '...';
						wg.rpc.systemCheckUpdate(mirrorIn.value.trim(), proxyIn.value.trim()).then(function(r) {
							if (!r || !r.ok) {
								updOut.className = 'wg-banner is-error';
								updOut.textContent = (r && r.error) || wg.t('err_generic');
								return;
							}
							if (!r.update_available) {
								updOut.className = 'wg-banner is-ok';
								updOut.textContent = wg.t('up_to_date') + 'v' + r.current_version;
								return;
							}
							wg.rpc.systemDoUpdate(mirrorIn.value.trim(), proxyIn.value.trim(), 'v' + r.latest_version).then(function(u) {
								if (u && u.ok) {
									updOut.className = 'wg-banner is-ok';
									updOut.textContent = wg.t('update_started') + (u.log_path || '/tmp/wrtguard/update.log');
								} else {
									updOut.className = 'wg-banner is-error';
									updOut.textContent = (u && u.error) || wg.t('err_update');
								}
							});
						});
					}
				}, wg.t('do_update'))
			]),
			updOut,

			E('h3', {}, wg.t('log_section')),
			E('div', { 'class': 'wg-form-grid' }, [
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('log_level')), logLevelSel]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('log_max_kb')), logMaxKbIn]),
				E('div', { 'class': 'wg-field' }, [E('label', {}, wg.t('log_rotate_count')), logRotateIn])
			]),
			E('div', { 'class': 'wg-card' }, [
				E('div', { 'class': 'wg-card-head' }, [
					logMeta,
					E('div', { 'class': 'wg-actions' }, [
						logFilterSel,
						logLinesIn,
						E('button', { 'class': 'cbi-button', 'click': reloadLogs }, wg.t('refresh')),
						E('button', {
							'class': 'cbi-button cbi-button-negative',
							'click': function() {
								wg.rpc.logsClear().then(function() {
									ui.addNotification(null, E('p', wg.t('log_cleared_ok')));
									reloadLogs();
								});
							}
						}, wg.t('log_clear'))
					])
				]),
				logPre
			])
		]);
	}
});
