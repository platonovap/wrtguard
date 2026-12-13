'use strict';
'require baseclass';
'require rpc';

var rpcPing = rpc.declare({ object: 'wrtguard', method: 'ping' });
var rpcDevicesList = rpc.declare({ object: 'wrtguard', method: 'devices_list' });
var rpcGroupSave = rpc.declare({ object: 'wrtguard', method: 'group_save', params: ['id', 'name', 'members'] });
var rpcGroupDelete = rpc.declare({ object: 'wrtguard', method: 'group_delete', params: ['id'] });
var rpcRulesList = rpc.declare({ object: 'wrtguard', method: 'rules_list' });
var rpcRuleValidate = rpc.declare({
	object: 'wrtguard',
	method: 'rule_validate',
	params: ['id', 'name', 'enabled', 'paused', 'emergency_block', 'target_type', 'targets', 'rule_type', 'domains', 'regexes', 'ips', 'ports', 'presets', 'schedules', 'daily_limit_min', 'doh_block', 'dot_block', 'quic_block']
});
var rpcRuleSave = rpc.declare({
	object: 'wrtguard',
	method: 'rule_save',
	params: ['id', 'name', 'enabled', 'paused', 'emergency_block', 'target_type', 'targets', 'rule_type', 'domains', 'regexes', 'ips', 'ports', 'presets', 'schedules', 'daily_limit_min', 'doh_block', 'dot_block', 'quic_block']
});
var rpcRuleDelete = rpc.declare({ object: 'wrtguard', method: 'rule_delete', params: ['id'] });
var rpcRuleToggle = rpc.declare({ object: 'wrtguard', method: 'rule_toggle', params: ['id', 'mode', 'value'] });
var rpcPresetsList = rpc.declare({ object: 'wrtguard', method: 'presets_list' });
var rpcPresetSave = rpc.declare({ object: 'wrtguard', method: 'preset_save', params: ['id', 'name_ru', 'name_en', 'desc_ru', 'desc_en', 'domains', 'regexes', 'ips', 'ports'] });
var rpcPresetApply = rpc.declare({ object: 'wrtguard', method: 'preset_apply', params: ['preset_id', 'target_type', 'targets', 'name'] });
var rpcQuotaStatus = rpc.declare({ object: 'wrtguard', method: 'quota_status', params: ['rule_id'] });
var rpcQuotaBonus = rpc.declare({ object: 'wrtguard', method: 'quota_bonus', params: ['rule_id', 'minutes'] });
var rpcStatsGet = rpc.declare({ object: 'wrtguard', method: 'stats_get', params: ['date_from', 'date_to', 'device', 'service'] });
var rpcStatsClear = rpc.declare({ object: 'wrtguard', method: 'stats_clear', params: ['mode', 'device', 'days', 'reset_quotas'] });
var rpcStatsFlush = rpc.declare({ object: 'wrtguard', method: 'stats_flush' });
var rpcSystemStatus = rpc.declare({ object: 'wrtguard', method: 'system_status' });
var rpcSystemSaveSettings = rpc.declare({
	object: 'wrtguard',
	method: 'system_save_settings',
	params: ['enabled', 'lang', 'poll_interval', 'flush_interval', 'stats_retention_days', 'stats_max_kb', 'dns_intercept', 'block_doh', 'block_dot', 'block_quic', 'forkop_compat', 'api_enabled', 'api_auth_mode', 'api_token', 'update_mirror', 'update_proxy', 'lan_iface', 'log_level', 'log_max_kb', 'log_rotate_count']
});
var rpcSystemCheckUpdate = rpc.declare({ object: 'wrtguard', method: 'system_check_update', params: ['mirror', 'proxy'] });
var rpcSystemDoUpdate = rpc.declare({ object: 'wrtguard', method: 'system_do_update', params: ['mirror', 'proxy', 'version'] });
var rpcLogsGet = rpc.declare({ object: 'wrtguard', method: 'logs_get', params: ['lines', 'level'] });
var rpcLogsClear = rpc.declare({ object: 'wrtguard', method: 'logs_clear' });

var DICT = {
	ru: {
		app_title: 'WrtGuard — Родительский контроль',
		dashboard_title: 'Обзор устройств и правил',
		rules_title: 'Правила, устройства и группы',
		presets_title: 'Готовые пресеты и сценарии',
		stats_title: 'Статистика использования',
		settings_title: 'Настройки, совместимость и обновление',
		refresh: 'Обновить',
		save: 'Сохранить',
		cancel: 'Отмена',
		edit: 'Изменить',
		delete: 'Удалить',
		apply: 'Применить',
		add_rule: 'Добавить правило',
		add_group: 'Добавить группу',
		active_devices: 'Контролируемые устройства',
		all_devices: 'Все устройства сети',
		no_controlled_devices: 'Пока нет контролируемых устройств. Создайте правило или примените пресет.',
		status_allowed: 'Активно (разрешено)',
		status_schedule_blocked: 'Заблокировано (расписание)',
		status_quota_exceeded: 'Лимит исчерпан',
		status_active_blocked: 'Заблокировано',
		status_bonus: 'Бонусное время',
		status_paused: 'Приостановлено',
		status_disabled: 'Выключено',
		status_emergency: 'Экстренная блокировка',
		status_uncontrolled: 'Без ограничений',
		spent: 'Потрачено',
		remaining: 'Осталось',
		unlimited: 'Без лимита',
		pause: 'Пауза',
		resume: 'Возобновить',
		enable: 'Включить',
		disable: 'Выключить',
		block_now: 'Заблокировать сейчас',
		unblock_now: 'Снять блок',
		custom_min: 'Мин...',
		add_custom_bonus: '+ Мин',
		online: 'В сети',
		offline: 'Не в сети',
		rule_name: 'Название правила',
		target_type: 'Идентификация устройства',
		target_hostname: 'По имени устройства (по умолчанию)',
		target_mac: 'По MAC-адресу',
		target_ip: 'По IP-адресу',
		target_group: 'Группа / профиль',
		targets: 'Устройства / цели (через запятую или с новой строки)',
		pick_device: 'Выбрать обнаруженное устройство...',
		rule_type: 'Тип ограничения',
		type_preset: 'Категории / пресеты',
		type_domain: 'Домены / URL',
		type_regex: 'Регулярные выражения (Regex)',
		type_ip_port: 'IP / CIDR / Порты',
		type_full_block: 'Полная блокировка интернета',
		domains_label: 'Домены или URL (по одному в строке или через запятую)',
		regexes_label: 'Регулярные выражения для доменов (с проверкой ReDoS)',
		ips_label: 'IP-адреса / CIDR',
		ports_label: 'Порты (например: 443, tcp/8080, udp/50000-50100)',
		presets_select: 'Выберите пресеты категорий',
		daily_limit_min: 'Дневной лимит (минут, 0 = без лимита)',
		schedules: 'Расписание блокировок',
		add_schedule: 'Добавить интервал',
		anti_bypass: 'Защита от обхода (DoH / DoT / QUIC)',
		block_doh: 'Блокировать DoH',
		block_dot: 'Блокировать DoT (853)',
		quic_mode: 'Блокировка QUIC (UDP 443)',
		quic_blocked: 'Только для заблокированных сайтов (рекомендуется)',
		quic_all: 'Весь QUIC для устройства (строгий)',
		quic_off: 'Отключена',
		days: ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'],
		groups_title: 'Группы / профили устройств',
		group_name: 'Название группы (например: Устройства ребенка)',
		group_members: 'Участники (имена, MAC или IP через запятую)',
		presets_scenarios: 'Готовые сценарии (1 клик)',
		presets_categories: 'Категории ресурсов',
		apply_to_device: 'Применить к устройству / группе',
		edit_preset: 'Редактировать домены/regex пресета',
		date_from: 'С даты',
		date_to: 'По дату',
		device_filter: 'Устройство',
		service_filter: 'Сервис / правило',
		filter_btn: 'Показать',
		clear_all: 'Очистить всю статистику',
		clear_device: 'Удалить по устройству',
		clear_older: 'Удалить старше N дней',
		col_date: 'Дата',
		col_device: 'Устройство',
		col_service: 'Сервис / категория',
		col_time: 'Активное время',
		no_stats: 'Данных статистики за выбранный период нет.',
		total_time: 'Всего за период',
		srv_enabled: 'Включить службу WrtGuard',
		ui_lang: 'Язык интерфейса и сообщений',
		poll_interval: 'Интервал опроса счетчиков (сек)',
		flush_interval: 'Сброс статистики на Flash (мин)',
		retention_days: 'Хранить статистику (дней)',
		stats_max_kb: 'Макс. размер статистики (КБ, 1024 = 1 МБ)',
		dns_intercept: 'Принудительный перехват DNS (порт 53) для контролируемых устройств',
		forkop_compat: 'Режим совместимости с forkop >= 2.0.0 (приоритет -180/-120)',
		lan_iface: 'LAN-интерфейс (по умолчанию br-lan)',
		api_settings: 'Настройки HTTP/JSON API (Android-клиент)',
		api_enabled: 'Включить HTTP API (/cgi-bin/wrtguard-api)',
		api_auth_mode: 'Режим авторизации API',
		auth_both: 'Bearer Token + логин OpenWrt',
		auth_token: 'Только Bearer Token',
		auth_ubus: 'Только логин OpenWrt',
		api_token: 'API Token (оставьте пустым чтобы не менять / отключить)',
		update_section: 'Обновление WrtGuard',
		update_mirror: 'Зеркало GitHub',
		update_proxy: 'Прокси (HTTP/HTTPS/SOCKS5, опционально)',
		check_update: 'Проверить обновления',
		do_update: 'Проверить и обновить',
		compat_status: 'Статус совместимости и системы',
		forkop_detected: 'Обнаружен forkop / DPI-bypass',
		dnsmasq_nftset: 'dnsmasq nftset активен',
		nft_table: 'Таблица inet wrtguard',
		yes: 'Да',
		no: 'Нет',
		saved_ok: 'Сохранено успешно',
		applied_ok: 'Пресет применен',
		deleted_ok: 'Удалено',
		bonus_ok: 'Бонусное время начислено',
		cleared_ok: 'Статистика очищена',
		update_started: 'Обновление запущено в фоне. Лог: ',
		up_to_date: 'Установлена актуальная версия: ',
		update_available: 'Доступна новая версия: ',
		confirm_delete: 'Удалить выбранный элемент?',
		confirm_clear: 'Подтвердить очистку статистики?',
		err_name: 'Укажите название',
		err_targets: 'Укажите хотя бы одно устройство или группу',
		err_mac: 'Некорректный MAC-адрес',
		err_ip: 'Некорректный IP/CIDR',
		err_domain: 'Некорректный домен или URL',
		err_regex: 'Некорректное регулярное выражение',
		err_redos: 'Опасное регулярное выражение (риск ReDoS)',
		err_port: 'Некорректный порт',
		err_quota: 'Лимит должен быть от 0 до 1440 мин',
		err_sched_overlap: 'Интервалы расписания пересекаются',
		err_sched_empty: 'Выберите хотя бы один день и корректное время',
		err_generic: 'Ошибка',
		err_update: 'Ошибка обновления',
		valid_ok: 'Проверка пройдена',
		all_items: 'Все',
		pick_device_filter: 'Выбрать устройство...',
		pick_service_filter: 'Выбрать сервис / правило...',
		log_section: 'Журнал событий (в RAM /tmp/wrtguard)',
		log_level: 'Уровень логирования',
		log_level_off: 'Отключено (off)',
		log_level_error: 'Ошибки (error)',
		log_level_warn: 'Предупреждения (warn)',
		log_level_info: 'Информация (info)',
		log_level_debug: 'Отладка (debug)',
		log_max_kb: 'Макс. размер файла лога (КБ)',
		log_rotate_count: 'Количество ротируемых файлов',
		log_lines: 'Строк',
		log_filter: 'Фильтр уровня',
		log_all: 'Все уровни',
		log_clear: 'Очистить журнал',
		log_cleared_ok: 'Журнал очищен',
		log_empty: 'Записей в журнале пока нет.',
		log_size: 'Размер',
		flush_now: 'Сбросить на Flash',
		flushed_ok: 'Статистика сохранена на Flash',
		col_status: 'Статус',
		dnsmasq_nftset_hint: 'Рекомендуется установить dnsmasq-full для мгновенной блокировки доменов (nftset).'
	},
	en: {
		app_title: 'WrtGuard — Parental Control',
		dashboard_title: 'Devices & Rules Overview',
		rules_title: 'Rules, Devices & Groups',
		presets_title: 'Built-in Presets & Scenarios',
		stats_title: 'Usage Statistics',
		settings_title: 'Settings, Compatibility & Updates',
		refresh: 'Refresh',
		save: 'Save',
		cancel: 'Cancel',
		edit: 'Edit',
		delete: 'Delete',
		apply: 'Apply',
		add_rule: 'Add Rule',
		add_group: 'Add Group',
		active_devices: 'Controlled Devices',
		all_devices: 'All Network Devices',
		no_controlled_devices: 'No controlled devices yet. Create a rule or apply a preset.',
		status_allowed: 'Active (Allowed)',
		status_schedule_blocked: 'Blocked (Schedule)',
		status_quota_exceeded: 'Quota Exhausted',
		status_active_blocked: 'Blocked',
		status_bonus: 'Bonus Time',
		status_paused: 'Paused',
		status_disabled: 'Disabled',
		status_emergency: 'Emergency Block',
		status_uncontrolled: 'Unrestricted',
		spent: 'Spent',
		remaining: 'Remaining',
		unlimited: 'Unlimited',
		pause: 'Pause',
		resume: 'Resume',
		enable: 'Enable',
		disable: 'Disable',
		block_now: 'Block Now',
		unblock_now: 'Unblock',
		custom_min: 'Min...',
		add_custom_bonus: '+ Min',
		online: 'Online',
		offline: 'Offline',
		rule_name: 'Rule Name',
		target_type: 'Device Identification',
		target_hostname: 'By hostname (default)',
		target_mac: 'By MAC address',
		target_ip: 'By IP address',
		target_group: 'Device Group / Profile',
		targets: 'Devices / Targets (comma or newline separated)',
		pick_device: 'Pick discovered device...',
		rule_type: 'Restriction Type',
		type_preset: 'Categories / Presets',
		type_domain: 'Domains / URLs',
		type_regex: 'Regular Expressions (Regex)',
		type_ip_port: 'IP / CIDR / Ports',
		type_full_block: 'Full Internet Block',
		domains_label: 'Domains or URLs (one per line or comma separated)',
		regexes_label: 'Domain Regular Expressions (ReDoS-checked)',
		ips_label: 'IP Addresses / CIDR',
		ports_label: 'Ports (e.g., 443, tcp/8080, udp/50000-50100)',
		presets_select: 'Select category presets',
		daily_limit_min: 'Daily Limit (minutes, 0 = no limit)',
		schedules: 'Blocking Schedules',
		add_schedule: 'Add Interval',
		anti_bypass: 'Anti-Bypass Protection (DoH / DoT / QUIC)',
		block_doh: 'Block DoH',
		block_dot: 'Block DoT (853)',
		quic_mode: 'QUIC Blocking (UDP 443)',
		quic_blocked: 'Only for blocked sites (recommended)',
		quic_all: 'All QUIC for device (strict)',
		quic_off: 'Disabled',
		days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
		groups_title: 'Device Groups / Profiles',
		group_name: 'Group Name (e.g., Kids Devices)',
		group_members: 'Members (hostnames, MACs or IPs, comma separated)',
		presets_scenarios: 'Ready Scenarios (1-Click)',
		presets_categories: 'Resource Categories',
		apply_to_device: 'Apply to device / group',
		edit_preset: 'Edit preset domains/regex',
		date_from: 'From date',
		date_to: 'To date',
		device_filter: 'Device',
		service_filter: 'Service / Rule',
		filter_btn: 'Filter',
		clear_all: 'Clear All Statistics',
		clear_device: 'Clear by Device',
		clear_older: 'Delete older than N days',
		col_date: 'Date',
		col_device: 'Device',
		col_service: 'Service / Category',
		col_time: 'Active Time',
		no_stats: 'No statistics recorded for the selected period.',
		total_time: 'Total for period',
		srv_enabled: 'Enable WrtGuard Service',
		ui_lang: 'Interface & Messages Language',
		poll_interval: 'Counter Poll Interval (sec)',
		flush_interval: 'Flash Flush Interval (min)',
		retention_days: 'Stats Retention (days)',
		stats_max_kb: 'Max Statistics Size (KB, 1024 = 1 MB)',
		dns_intercept: 'Force DNS Interception (port 53) for controlled devices',
		forkop_compat: 'forkop >= 2.0.0 Compatibility Mode (priority -180/-120)',
		lan_iface: 'LAN Interface (default br-lan)',
		api_settings: 'HTTP/JSON API Settings (Android Client)',
		api_enabled: 'Enable HTTP API (/cgi-bin/wrtguard-api)',
		api_auth_mode: 'API Authentication Mode',
		auth_both: 'Bearer Token + OpenWrt Login',
		auth_token: 'Bearer Token only',
		auth_ubus: 'OpenWrt Login only',
		api_token: 'API Token (leave blank to keep / disable)',
		update_section: 'WrtGuard Update',
		update_mirror: 'GitHub Mirror',
		update_proxy: 'Proxy (HTTP/HTTPS/SOCKS5, optional)',
		check_update: 'Check Updates',
		do_update: 'Check & Update',
		compat_status: 'Compatibility & System Status',
		forkop_detected: 'forkop / DPI-bypass detected',
		dnsmasq_nftset: 'dnsmasq nftset active',
		nft_table: 'Table inet wrtguard',
		yes: 'Yes',
		no: 'No',
		saved_ok: 'Saved successfully',
		applied_ok: 'Preset applied',
		deleted_ok: 'Deleted',
		bonus_ok: 'Bonus time granted',
		cleared_ok: 'Statistics cleared',
		update_started: 'Update started in background. Log: ',
		up_to_date: 'Already up to date: ',
		update_available: 'New version available: ',
		confirm_delete: 'Delete selected item?',
		confirm_clear: 'Confirm clearing statistics?',
		err_name: 'Name is required',
		err_targets: 'Specify at least one device or group',
		err_mac: 'Invalid MAC address',
		err_ip: 'Invalid IP/CIDR',
		err_domain: 'Invalid domain or URL',
		err_regex: 'Invalid regular expression',
		err_redos: 'Unsafe regex (ReDoS risk)',
		err_port: 'Invalid port specification',
		err_quota: 'Limit must be 0..1440 minutes',
		err_sched_overlap: 'Schedule intervals overlap',
		err_sched_empty: 'Pick at least one day and valid times',
		err_generic: 'Error',
		err_update: 'Update error',
		valid_ok: 'Validation passed',
		all_items: 'All',
		pick_device_filter: 'Select device...',
		pick_service_filter: 'Select service / rule...',
		log_section: 'Event Log (in RAM /tmp/wrtguard)',
		log_level: 'Log Level',
		log_level_off: 'Disabled (off)',
		log_level_error: 'Error (error)',
		log_level_warn: 'Warning (warn)',
		log_level_info: 'Info (info)',
		log_level_debug: 'Debug (debug)',
		log_max_kb: 'Max Log File Size (KB)',
		log_rotate_count: 'Rotated Files Count',
		log_lines: 'Lines',
		log_filter: 'Level Filter',
		log_all: 'All levels',
		log_clear: 'Clear Log',
		log_cleared_ok: 'Log cleared',
		log_empty: 'No log entries yet.',
		log_size: 'Size',
		flush_now: 'Flush to Flash',
		flushed_ok: 'Statistics flushed to flash',
		col_status: 'Status',
		dnsmasq_nftset_hint: 'Install dnsmasq-full for instant domain blocking (nftset support).'
	}
};

return baseclass.extend({
	lang: (typeof L !== 'undefined' && L.env && L.env.lang === 'en') ? 'en' : 'ru',
	_tabObserver: null,
	_tabTimer: null,

	setLang: function(l) {
		this.lang = (l === 'en') ? 'en' : 'ru';
		this.scheduleTabTranslation();
	},

	scheduleTabTranslation: function() {
		var self = this;
		this.translateTabs();
		if (typeof setTimeout === 'function') {
			setTimeout(function() { self.translateTabs(); }, 0);
			setTimeout(function() { self.translateTabs(); }, 150);
			setTimeout(function() { self.translateTabs(); }, 500);
		}
		if (!this._tabObserver && typeof MutationObserver !== 'undefined' && typeof document !== 'undefined' && document.body) {
			this._tabObserver = new MutationObserver(function() {
				if (self._tabTimer) return;
				self._tabTimer = setTimeout(function() {
					self._tabTimer = null;
					self.translateTabs();
				}, 50);
			});
			this._tabObserver.observe(document.body, { childList: true, subtree: true });
		}
	},

	translateTabs: function() {
		if (typeof document === 'undefined' || !document.querySelectorAll)
			return;
		var mapRu = {
			'Overview': 'Обзор',
			'Rules & Devices': 'Правила и устройства',
			'Presets': 'Пресеты',
			'Statistics': 'Статистика',
			'Settings & Update': 'Настройки и обновление'
		};
		var mapEn = {
			'Обзор': 'Overview',
			'Правила и устройства': 'Rules & Devices',
			'Пресеты': 'Presets',
			'Статистика': 'Statistics',
			'Настройки и обновление': 'Settings & Update'
		};
		var tbl = (this.lang === 'en') ? mapEn : mapRu;
		var nodes = document.querySelectorAll('#tabmenu a, #mainmenu a, .tabs a, .tabmenu a, .cbi-tabmenu a, .nav-tabs a, .nav a, .menu a, .slide-menu a, nav a');
		for (var i = 0; i < nodes.length; i++) {
			var el = nodes[i];
			var txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
			var repl = tbl[txt];
			if (!repl) continue;
			if (!el.children || el.children.length === 0) {
				el.textContent = repl;
			} else {
				for (var c = 0; c < el.childNodes.length; c++) {
					var cn = el.childNodes[c];
					if (cn && cn.nodeType === 3) {
						var ctxt = (cn.nodeValue || '').replace(/\s+/g, ' ').trim();
						if (tbl[ctxt]) {
							cn.nodeValue = cn.nodeValue.replace(ctxt, tbl[ctxt]);
							break;
						}
					}
				}
			}
		}
	},

	t: function(key) {
		var tbl = DICT[this.lang] || DICT.ru;
		return (tbl[key] !== undefined) ? tbl[key] : (DICT.en[key] || key);
	},

	ensureCss: function() {
		if (document.getElementById('wg-css-link'))
			return;
		var link = document.createElement('link');
		link.id = 'wg-css-link';
		link.rel = 'stylesheet';
		link.href = L.resource('wrtguard/wrtguard.css');
		document.head.appendChild(link);
	},

	rpc: {
		ping: rpcPing,
		devicesList: rpcDevicesList,
		groupSave: rpcGroupSave,
		groupDelete: rpcGroupDelete,
		rulesList: rpcRulesList,
		ruleValidate: rpcRuleValidate,
		ruleSave: rpcRuleSave,
		ruleDelete: rpcRuleDelete,
		ruleToggle: rpcRuleToggle,
		presetsList: rpcPresetsList,
		presetSave: rpcPresetSave,
		presetApply: rpcPresetApply,
		quotaStatus: rpcQuotaStatus,
		quotaBonus: rpcQuotaBonus,
		statsGet: rpcStatsGet,
		statsClear: rpcStatsClear,
		statsFlush: rpcStatsFlush,
		systemStatus: rpcSystemStatus,
		systemSaveSettings: rpcSystemSaveSettings,
		systemCheckUpdate: rpcSystemCheckUpdate,
		systemDoUpdate: rpcSystemDoUpdate,
		logsGet: rpcLogsGet,
		logsClear: rpcLogsClear
	},

	formatDuration: function(sec) {
		var s = Math.max(0, parseInt(sec || 0, 10));
		var h = Math.floor(s / 3600);
		var m = Math.floor((s % 3600) / 60);
		if (this.lang === 'en') {
			if (h > 0) return h + 'h ' + m + 'm';
			if (m > 0 || s === 0) return m + 'm';
			return s + 's';
		}
		if (h > 0) return h + 'ч ' + m + 'мин';
		if (m > 0 || s === 0) return m + 'мин';
		return s + 'сек';
	},

	formatDateDisplay: function(iso) {
		var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso || '');
		if (!m) return iso || '';
		return (this.lang === 'en') ? iso : (m[3] + '.' + m[2] + '.' + m[1]);
	},

	statusBadgeClass: function(status) {
		if (status === 'allowed') return 'wg-badge wg-badge-ok';
		if (status === 'bonus') return 'wg-badge wg-badge-bonus';
		if (status === 'paused' || status === 'disabled' || status === 'uncontrolled') return 'wg-badge wg-badge-muted';
		if (status === 'quota_exceeded' || status === 'schedule_blocked') return 'wg-badge wg-badge-warn';
		return 'wg-badge wg-badge-block';
	},

	statusLabel: function(status) {
		return this.t('status_' + status) || status;
	},

	splitList: function(raw) {
		if (Array.isArray(raw)) return raw;
		return String(raw || '').split(/[\s,;]+/).map(function(x) { return x.trim(); }).filter(Boolean);
	},

	validateDomainOrUrl: function(raw) {
		var s = String(raw || '').trim().toLowerCase();
		s = s.replace(/^[a-z][a-z0-9+.-]*:\/\//, '').replace(/^[^\/@]+@/, '').replace(/[\/?#].*$/, '').replace(/:\d+$/, '').replace(/^\*\./, '').replace(/\.$/, '');
		if (!s || s.length > 253 || s.indexOf('.') < 0) return false;
		var labels = s.split('.');
		for (var i = 0; i < labels.length; i++) {
			if (!labels[i] || labels[i].length > 63 || !/^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/.test(labels[i]))
				return false;
		}
		return true;
	},

	validateMac: function(raw) {
		return /^([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$/.test(String(raw || '').trim());
	},

	validateIpCidr: function(raw) {
		var s = String(raw || '').trim();
		var m4 = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(\/(\d{1,2}))?$/.exec(s);
		if (m4) {
			for (var i = 1; i <= 4; i++) if (parseInt(m4[i], 10) > 255) return false;
			if (m4[6] !== undefined && parseInt(m4[6], 10) > 32) return false;
			return true;
		}
		return /^[0-9a-fA-F:]+(\/\d{1,3})?$/.test(s) && s.indexOf(':') >= 0;
	},

	validateRegexSafe: function(pat) {
		var p = String(pat || '').trim();
		if (!p || p.length > 200) return { ok: false, error: this.t('err_regex') };
		if (/\([^)]*([+*]|\{[0-9]+,[0-9]*\})[^)]*\)\s*([+*]|\{[0-9]+,[0-9]*\})/.test(p) ||
		    /(\.\*|\.\+)\s*(\.\*|\.\+)/.test(p) ||
		    /\\[1-9]/.test(p)) {
			return { ok: false, error: this.t('err_redos') };
		}
		try {
			new RegExp(p, 'i');
		} catch (e) {
			return { ok: false, error: this.t('err_regex') };
		}
		return { ok: true };
	},

	validatePortSpec: function(raw) {
		var m = /^(?:(?:tcp|udp|both)\/)?(\d{1,5})(?:-(\d{1,5}))?$/i.exec(String(raw || '').trim());
		if (!m) return false;
		var p1 = parseInt(m[1], 10), p2 = m[2] ? parseInt(m[2], 10) : p1;
		return p1 >= 1 && p1 <= 65535 && p2 >= 1 && p2 <= 65535 && p1 <= p2;
	},

	validateSchedules: function(list) {
		var segs = [];
		for (var i = 0; i < list.length; i++) {
			var it = list[i];
			if (!it.days || !it.days.length || !/^\d{2}:\d{2}$/.test(it.start) || !/^\d{2}:\d{2}$/.test(it.end) || it.start === it.end)
				return { ok: false, error: this.t('err_sched_empty') };
			var sp = it.start.split(':'), ep = it.end.split(':');
			var sMin = parseInt(sp[0], 10) * 60 + parseInt(sp[1], 10);
			var eMin = parseInt(ep[0], 10) * 60 + parseInt(ep[1], 10);
			for (var dIdx = 0; dIdx < it.days.length; dIdx++) {
				var d = it.days[dIdx];
				var curSegs = (sMin < eMin)
					? [{ day: d, start: sMin, end: eMin }]
					: [{ day: d, start: sMin, end: 1440 }, { day: (d % 7) + 1, start: 0, end: eMin }];
				for (var cs = 0; cs < curSegs.length; cs++) {
					var sg = curSegs[cs];
					for (var ex = 0; ex < segs.length; ex++) {
						if (segs[ex].day === sg.day && sg.start < segs[ex].end && segs[ex].start < sg.end)
							return { ok: false, error: this.t('err_sched_overlap') };
					}
					segs.push(sg);
				}
			}
		}
		return { ok: true };
	}
});
