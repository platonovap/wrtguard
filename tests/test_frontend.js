#!/usr/bin/env node
'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const RES_DIR = path.join(ROOT, 'luci-app-wrtguard', 'htdocs', 'luci-static', 'resources');

function makeElement(tag, attrs, children) {
	return {
		tagName: tag,
		attrs: attrs || {},
		children: Array.isArray(children) ? children : (children != null ? [children] : []),
		style: {},
		innerHTML: '',
		textContent: '',
		value: (attrs && attrs.value) || '',
		checked: !!(attrs && attrs.checked !== undefined && attrs.checked !== null),
		appendChild(ch) { this.children.push(ch); },
		addEventListener() {}
	};
}

function loadLuciModule(filePath, extraModules) {
	const code = fs.readFileSync(filePath, 'utf8');
	const requires = [];
	const reqRe = /'require\s+([^']+)'/g;
	let m;
	while ((m = reqRe.exec(code)) !== null) {
		const parts = m[1].split(/\s+as\s+/);
		requires.push({ name: parts[0].trim(), alias: (parts[1] || parts[0].split('.').pop()).trim() });
	}

	let exported = null;
	const baseStub = {
		extend(proto) {
			const obj = Object.create(proto);
			exported = obj;
			return obj;
		}
	};

	const sandbox = {
		console,
		Object, Array, String, Number, Boolean, RegExp, Math, Promise, JSON, Date, parseInt, isNaN,
		document: {
			getElementById() { return null; },
			createElement(t) { return makeElement(t); },
			head: { appendChild() {} }
		},
		window: { location: { reload() {} } },
		confirm() { return true; },
		E: makeElement,
		L: {
			env: { lang: 'ru' },
			resource(p) { return '/luci-static/resources/' + p; }
		},
		baseclass: baseStub,
		view: baseStub,
		rpc: {
			declare(spec) {
				return function() { return Promise.resolve({}); };
			}
		},
		poll: { add() {} },
		ui: {
			addNotification() {},
			showModal() {},
			hideModal() {}
		}
	};

	for (const r of requires) {
		if (extraModules && extraModules[r.name]) {
			sandbox[r.alias] = extraModules[r.name];
		}
	}

	const wrapped = `(function() {\n${code}\n})();`;
	vm.runInNewContext(wrapped, sandbox, { filename: filePath });
	return exported;
}

// 1. Load common.js and test all validators + i18n parity
const commonPath = path.join(RES_DIR, 'wrtguard', 'common.js');
const wg = loadLuciModule(commonPath, {});
assert(wg, 'common.js should export baseclass instance');

// Check RU/EN parity & formatting
wg.setLang('ru');
assert.strictEqual(wg.formatDuration(3 * 3600 + 25 * 60), '3ч 25мин');
assert.strictEqual(wg.formatDuration(30), '30сек');
assert.strictEqual(wg.formatDateDisplay('2027-12-11'), '11.12.2027');

wg.setLang('en');
assert.strictEqual(wg.formatDuration(3 * 3600 + 25 * 60), '3h 25m');
assert.strictEqual(wg.formatDuration(30), '30s');
assert.strictEqual(wg.formatDateDisplay('2027-12-11'), '2027-12-11');

// Validators
assert.strictEqual(wg.validateDomainOrUrl('https://www.youtube.com/watch?v=1'), true);
assert.strictEqual(wg.validateDomainOrUrl('*.tiktok.com'), true);
assert.strictEqual(wg.validateDomainOrUrl('not a domain!!'), false);
assert.strictEqual(wg.validateDomainOrUrl('localhost'), false);

assert.strictEqual(wg.validateMac('AA:BB:CC:DD:EE:FF'), true);
assert.strictEqual(wg.validateMac('aa-bb-cc-dd-ee-01'), true);
assert.strictEqual(wg.validateMac('zz:bb:cc:dd:ee:01'), false);

assert.strictEqual(wg.validateIpCidr('192.168.1.50'), true);
assert.strictEqual(wg.validateIpCidr('10.0.0.0/8'), true);
assert.strictEqual(wg.validateIpCidr('999.1.1.1'), false);
assert.strictEqual(wg.validateIpCidr('2001:db8::/32'), true);

assert.strictEqual(wg.validatePortSpec('443'), true);
assert.strictEqual(wg.validatePortSpec('udp/50000-50100'), true);
assert.strictEqual(wg.validatePortSpec('tcp/70000'), false);
assert.strictEqual(wg.validatePortSpec('500-100'), false);

// Regex & ReDoS protection
assert.strictEqual(wg.validateRegexSafe('^(.*\\.)?youtube\\.com$').ok, true);
assert.strictEqual(wg.validateRegexSafe('(a+)+').ok, false);
assert.strictEqual(wg.validateRegexSafe('([a-z]+)*').ok, false);
assert.strictEqual(wg.validateRegexSafe('.*.*').ok, false);
assert.strictEqual(wg.validateRegexSafe('[unclosed').ok, false);

// Verify all built-in preset regexes pass ReDoS & syntax validation
const presetsUc = fs.readFileSync(path.join(ROOT, 'wrtguard', 'files', 'usr', 'share', 'ucode', 'wrtguard', 'presets.uc'), 'utf8');
for (const m of presetsUc.matchAll(/regexes:\s*\[([^\]]+)\]/g)) {
	for (const s of m[1].matchAll(/'([^']+)'/g)) {
		const pat = s[1].replace(/\\\\/g, '\\');
		assert.strictEqual(wg.validateRegexSafe(pat).ok, true, `Preset regex failed safety check: ${pat}`);
	}
}

// Schedules: overnight valid, overlapping rejected
assert.strictEqual(wg.validateSchedules([
	{ days: [1, 2, 3, 4, 5], start: '08:00', end: '17:00' },
	{ days: [1, 2, 3, 4, 5, 6, 7], start: '21:30', end: '07:00' }
]).ok, true);

assert.strictEqual(wg.validateSchedules([
	{ days: [1, 2], start: '22:00', end: '07:00' },
	{ days: [2, 3], start: '06:00', end: '09:00' }
]).ok, false);

// 2. Load & render all 5 LuCI views against mock data
const mockSys = {
	version: '1.0.0',
	settings: { lang: 'ru', enabled: true, block_quic: 'blocked', api_enabled: true, api_auth_mode: 'both' },
	openwrt: { distrib_release: '24.10.0', pkg_mgr: 'opkg' },
	environment: { wrtguard_table_active: true, dnsmasq_nftset: true, forkop_detected: true }
};
const mockDevs = {
	devices: [{ mac: 'aa:bb:cc:dd:ee:01', hostname: 'notebook', display_name: 'notebook', ip: '192.168.1.50', ips: ['192.168.1.50'], online: true, status: 'allowed', rules: [{ id: 'r1', name: 'YouTube' }] }],
	groups: [{ id: 'g1', name: 'Kids', members: ['notebook'] }]
};
const mockRules = {
	rules: [{
		id: 'r1', name: 'YouTube 2h', enabled: true, paused: false, emergency_block: false,
		target_type: 'hostname', targets: ['notebook'], rule_type: 'preset', presets: ['video_streaming'],
		domains: ['youtube.com'], regexes: [], ips: [], ports: [], schedules: [], daily_limit_min: 120,
		state: { status: 'allowed', blocking: false, used_sec: 1800, limit_sec: 7200, remaining_sec: 5400, bonus_remaining_sec: 0 }
	}]
};
const mockPresets = {
	presets: [
		{ id: 'tpl_entertainment_2h', kind: 'scenario', name: 'Развлечения 2ч', description: 'desc', domains: [] },
		{ id: 'video_streaming', kind: 'category', name: 'Видео', description: 'desc', domains: ['youtube.com'] }
	]
};
const mockStats = {
	total_seconds: 12300,
	rows: [{ date: '2027-12-11', device: 'notebook', service: 'YouTube', seconds: 12300 }]
};

const viewDir = path.join(RES_DIR, 'view', 'wrtguard');
const viewInputs = {
	'dashboard.js': [mockSys, mockDevs, mockRules],
	'rules.js': [mockSys, mockDevs, mockRules, mockPresets],
	'presets.js': [mockSys, mockPresets, mockDevs],
	'stats.js': [mockSys, mockStats, mockDevs],
	'settings.js': mockSys
};

for (const [vf, data] of Object.entries(viewInputs)) {
	const v = loadLuciModule(path.join(viewDir, vf), { 'wrtguard.common': wg });
	assert(v && typeof v.render === 'function', `${vf} must export render()`);
	const dom = v.render(data);
	assert(dom && dom.tagName === 'div', `${vf} render() must return root div`);
}

// 3. Check RU/EN dictionary parity directly from source
const commonSrc = fs.readFileSync(commonPath, 'utf8');
const ruBlock = commonSrc.match(/ru:\s*\{([\s\S]*?)\n\t\},\n\ten:/)[1];
const enBlock = commonSrc.match(/en:\s*\{([\s\S]*?)\n\t\}\n\};/)[1];
const extractKeys = (blk) => [...blk.matchAll(/^\s*([a-z0-9_]+)\s*:/gm)].map(m => m[1]);
const ruKeys = new Set(extractKeys(ruBlock));
const enKeys = new Set(extractKeys(enBlock));
for (const k of ruKeys) assert(enKeys.has(k), `Missing EN translation key: ${k}`);
for (const k of enKeys) assert(ruKeys.has(k), `Missing RU translation key: ${k}`);

console.log(`ALL FRONTEND & VALIDATOR TESTS PASSED (${ruKeys.size} i18n keys, 5 LuCI views rendered)`);
