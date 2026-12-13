'use strict';

import * as uci from 'uci';
import { split_list } from 'wrtguard.common';

export const DOH_IPV4 = [
	'1.1.1.1', '1.0.0.1', '104.16.248.249', '104.16.249.249',
	'8.8.8.8', '8.8.4.4',
	'9.9.9.9', '149.112.112.112',
	'94.140.14.14', '94.140.15.15',
	'208.67.222.222', '208.67.220.220', '208.67.222.123', '208.67.220.123',
	'77.88.8.8', '77.88.8.1', '77.88.8.88', '77.88.8.2',
	'45.90.28.0', '45.90.28.1', '45.90.30.0', '45.90.30.1',
	'185.228.168.9', '185.228.169.9', '185.228.168.168', '185.228.169.168',
	'76.76.2.0', '76.76.10.0', '185.222.222.222', '45.11.45.11', '194.242.2.2'
];

export const DOH_IPV6 = [
	'2606:4700:4700::1111', '2606:4700:4700::1001',
	'2001:4860:4860::8888', '2001:4860:4860::8844',
	'2620:fe::fe', '2620:fe::9',
	'2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff',
	'2620:119:35::35', '2620:119:53::53',
	'2a02:6b8::feed:0ff', '2a02:6b8:0:1::feed:0ff'
];

export const DOH_DOMAINS = [
	'dns.google', 'dns.google.com', '8888.google',
	'cloudflare-dns.com', 'mozilla.cloudflare-dns.com', 'one.one.one.one',
	'dns.quad9.net', 'dns9.quad9.net',
	'dns.adguard-dns.com', 'dns.adguard.com',
	'doh.opendns.com', 'doh.familyshield.opendns.com',
	'dns.nextdns.io', 'common.dot.dns.yandex.net', 'dns.yandex.ru',
	'doh.cleanbrowsing.org', 'freedns.controld.com'
];

const BUILTIN_CATEGORIES = [
	{
		id: 'video_streaming',
		kind: 'category',
		name_ru: 'Видео и стриминг',
		name_en: 'Video & Streaming',
		desc_ru: 'YouTube, TikTok, Twitch, VK Video, Rutube, Netflix и видеоплатформы',
		desc_en: 'YouTube, TikTok, Twitch, VK Video, Rutube, Netflix and streaming services',
		domains: [
			'youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com',
			'tv.youtube.com', 'kids.youtube.com', 'studio.youtube.com', 'accounts.youtube.com',
			'youtu.be', 'youtubekids.com', 'youtube-nocookie.com',
			'googlevideo.com', 'redirector.googlevideo.com', 'manifest.googlevideo.com',
			'ytimg.com', 'i.ytimg.com', 's.ytimg.com', 'i9.ytimg.com',
			'ggpht.com', 'yt3.ggpht.com', 'yt4.ggpht.com', 'yt3.googleusercontent.com',
			'youtubei.googleapis.com', 'youtube.googleapis.com', 'youtubeembeddedplayer.googleapis.com', 'jnn-pa.googleapis.com',
			'gvt1.com', 'gvt2.com',
			'wide-youtube.l.google.com', 'youtube-ui.l.google.com', 'youtube.l.google.com',
			'ytstatic.l.google.com', 'ytimg.l.google.com',
			'suggestqueries.google.com', 'suggestqueries-clients6.google.com',
			'tiktok.com', 'tiktokv.com', 'tiktokcdn.com', 'musical.ly', 'byteoversea.com',
			'twitch.tv', 'ttvnw.net', 'jtvnw.net',
			'vkvideo.ru', 'rutube.ru', 'rtbcdn.ru',
			'netflix.com', 'nflxvideo.net', 'nflximg.net', 'nflxso.net',
			'kinopoisk.ru', 'ivi.ru', 'okko.tv', 'premier.one', 'wink.ru', 'vimeo.com'
		],
		regexes: ['^(.*\\.)?(youtube|youtubekids|googlevideo|ytimg|ggpht|gvt1|gvt2|tiktok|twitch|rutube|netflix)\\.[a-z]{2,}$', '^(.*\\.)?youtubei?\\.googleapis\\.com$'],
		ips: [],
		ports: []
	},
	{
		id: 'games',
		kind: 'category',
		name_ru: 'Игры и игровые сервисы',
		name_en: 'Games & Gaming Platforms',
		desc_ru: 'Roblox, Steam, Epic Games, Minecraft auth/servers, Discord и др.',
		desc_en: 'Roblox, Steam, Epic Games, Minecraft auth/servers, Discord, etc.',
		domains: [
			'roblox.com', 'rbxcdn.com', 'robloxlabs.com', 'arkoselabs.com',
			'steampowered.com', 'steamcommunity.com', 'steamstatic.com', 'steamcontent.com', 'valve.net',
			'epicgames.com', 'unrealengine.com', 'ol.epicgames.com', 'fortnite.com',
			'minecraft.net', 'mojang.com', 'minecraftservices.com', 'xboxlive.com',
			'discord.com', 'discordapp.com', 'discord.gg', 'discordapp.net', 'discord.media',
			'battle.net', 'blizzard.com', 'ea.com', 'riotgames.com', 'leagueoflegends.com', 'brawlstars.com', 'supercell.com'
		],
		regexes: ['^(.*\\.)?(roblox|rbxcdn|steampowered|epicgames|minecraft|mojang|discord)\\.(com|net|gg)$'],
		ips: [],
		ports: ['udp/50000-50100']
	},
	{
		id: 'social',
		kind: 'category',
		name_ru: 'Социальные сети',
		name_en: 'Social Networks',
		desc_ru: 'Instagram, X/Twitter, Reddit, VK, OK и социальные платформы',
		desc_en: 'Instagram, X/Twitter, Reddit, VK, OK and social platforms',
		domains: [
			'instagram.com', 'cdninstagram.com', 'facebook.com', 'fbcdn.net', 'threads.net',
			'x.com', 'twitter.com', 'twimg.com', 't.co',
			'reddit.com', 'redd.it', 'redditmedia.com', 'redditstatic.com',
			'vk.com', 'vk.ru', 'userapi.com', 'vk-cdn.net', 'ok.ru', 'mycdn.me',
			'snapchat.com', 'pinterest.com', 'likee.video'
		],
		regexes: ['^(.*\\.)?(instagram|twitter|reddit|vk)\\.(com|ru)$'],
		ips: [],
		ports: []
	},
	{
		id: 'telegram',
		kind: 'category',
		name_ru: 'Telegram (опционально)',
		name_en: 'Telegram (optional)',
		desc_ru: 'Домены, CDN и подсети мессенджера Telegram',
		desc_en: 'Telegram messenger domains, CDN and IP ranges',
		domains: [
			'telegram.org', 't.me', 'telegram.me', 'telegra.ph', 'telesco.pe',
			'web.telegram.org', 'tdesktop.com'
		],
		regexes: ['^(.*\\.)?telegram\\.(org|me)$'],
		ips: ['91.108.4.0/22', '91.108.8.0/22', '91.108.12.0/22', '91.108.16.0/22', '91.108.56.0/22', '149.154.160.0/20', '2001:67c:4e8::/48', '2001:b28:f23d::/48'],
		ports: []
	},
	{
		id: 'max',
		kind: 'category',
		name_ru: 'Мессенджер MAX (опционально)',
		name_en: 'MAX Messenger (optional)',
		desc_ru: 'Домены, WebSocket и медиа-серверы мессенджера MAX (веб и приложение)',
		desc_en: 'MAX messenger domains, WebSocket and media servers (web and app)',
		domains: [
			'max.ru', 'web.max.ru', 'st.max.ru', 'api.max.ru', 'platform-api2.max.ru',
			'oneme.ru', 'ws-api.oneme.ru', 'i.oneme.ru', 'api.oneme.ru',
			'calls.okcdn.ru'
		],
		regexes: ['^(.*\\.)?(max|oneme)\\.ru$'],
		ips: [],
		ports: []
	}
];

const BUILTIN_SCENARIOS = [
	{
		id: 'tpl_entertainment_2h',
		kind: 'scenario',
		name_ru: 'Развлечения: не более 2 часов в день',
		name_en: 'Entertainment: max 2 hours per day',
		desc_ru: 'Ограничение видео, игр и соцсетей суммарно до 2 часов в день',
		desc_en: 'Limit video, games and social networks to 2 hours per day',
		rule_type: 'preset',
		presets: ['video_streaming', 'games', 'social'],
		daily_limit_min: 120,
		schedules: []
	},
	{
		id: 'tpl_internet_3h',
		kind: 'scenario',
		name_ru: 'Весь интернет: не более 3 часов в день',
		name_en: 'All Internet: max 3 hours per day',
		desc_ru: 'Дневной лимит 3 часа на весь интернет-трафик устройства',
		desc_en: 'Daily 3-hour limit on all internet access for the device',
		rule_type: 'full_block',
		presets: [],
		daily_limit_min: 180,
		schedules: []
	},
	{
		id: 'tpl_school_mode',
		kind: 'scenario',
		name_ru: 'Школьный режим',
		name_en: 'School Mode',
		desc_ru: 'Запрет развлечений Пн–Пт 08:00–17:00 и ночной сон 21:30–07:00',
		desc_en: 'Block entertainment Mon–Fri 08:00–17:00 and bedtime 21:30–07:00',
		rule_type: 'preset',
		presets: ['video_streaming', 'games', 'social'],
		daily_limit_min: 0,
		schedules: [
			{ days: [1, 2, 3, 4, 5], start: '08:00', end: '17:00' },
			{ days: [1, 2, 3, 4, 5, 6, 7], start: '21:30', end: '07:00' }
		]
	},
	{
		id: 'tpl_entertainment_block',
		kind: 'scenario',
		name_ru: 'Полный запрет развлечений',
		name_en: 'Block All Entertainment',
		desc_ru: 'Постоянная блокировка видео, игр и соцсетей',
		desc_en: 'Always block video streaming, games and social networks',
		rule_type: 'preset',
		presets: ['video_streaming', 'games', 'social'],
		daily_limit_min: 0,
		schedules: []
	}
];

function clone_preset(p) {
	return {
		id: p.id,
		kind: p.kind,
		builtin: true,
		name_ru: p.name_ru,
		name_en: p.name_en,
		desc_ru: p.desc_ru,
		desc_en: p.desc_en,
		rule_type: p.rule_type || 'preset',
		domains: p.domains ? [...p.domains] : [],
		regexes: p.regexes ? [...p.regexes] : [],
		ips: p.ips ? [...p.ips] : [],
		ports: p.ports ? [...p.ports] : [],
		presets: p.presets ? [...p.presets] : [],
		daily_limit_min: p.daily_limit_min || 0,
		schedules: p.schedules ? [...p.schedules] : []
	};
};

export function list_presets(cursor) {
	let c = cursor || uci.cursor();
	c.load('wrtguard');
	let all_sections = c.get_all('wrtguard') || {};

	let map = {};
	let list = [];
	for (let p in BUILTIN_CATEGORIES) {
		let cp = clone_preset(p);
		map[cp.id] = cp;
		push(list, cp);
	}
	for (let s in BUILTIN_SCENARIOS) {
		let cp = clone_preset(s);
		map[cp.id] = cp;
		push(list, cp);
	}

	// Apply user overrides or custom presets from UCI
	for (let sec_name, sec in all_sections) {
		let stype = sec['.type'];
		if (stype === 'preset_override' && map[sec_name]) {
			let target = map[sec_name];
			if (sec.domains != null) target.domains = split_list(sec.domains);
			if (sec.regexes != null) target.regexes = (type(sec.regexes) === 'array') ? sec.regexes : split_list(sec.regexes);
			if (sec.ips != null) target.ips = split_list(sec.ips);
			if (sec.ports != null) target.ports = split_list(sec.ports);
			if (sec.name_ru) target.name_ru = sec.name_ru;
			if (sec.name_en) target.name_en = sec.name_en;
			target.customized = true;
		} else if (stype === 'custom_preset') {
			let cp = {
				id: sec_name,
				kind: sec.kind || 'category',
				builtin: false,
				name_ru: sec.name_ru || sec_name,
				name_en: sec.name_en || sec_name,
				desc_ru: sec.desc_ru || '',
				desc_en: sec.desc_en || '',
				rule_type: sec.rule_type || 'domain',
				domains: split_list(sec.domains),
				regexes: (type(sec.regexes) === 'array') ? sec.regexes : split_list(sec.regexes),
				ips: split_list(sec.ips),
				ports: split_list(sec.ports),
				presets: split_list(sec.presets),
				daily_limit_min: int(sec.daily_limit_min || 0),
				schedules: []
			};
			map[cp.id] = cp;
			push(list, cp);
		}
	}

	return { list: list, map: map };
};

export function get_preset_by_id(id, cursor) {
	let data = list_presets(cursor);
	return data.map[id] || null;
};

export function localize_preset(p, lang) {
	let is_en = (lang === 'en');
	return {
		id: p.id,
		kind: p.kind,
		builtin: p.builtin,
		customized: !!p.customized,
		name: is_en ? p.name_en : p.name_ru,
		name_ru: p.name_ru,
		name_en: p.name_en,
		description: is_en ? p.desc_en : p.desc_ru,
		desc_ru: p.desc_ru,
		desc_en: p.desc_en,
		rule_type: p.rule_type,
		domains: p.domains,
		regexes: p.regexes,
		ips: p.ips,
		ports: p.ports,
		presets: p.presets,
		daily_limit_min: p.daily_limit_min,
		schedules: p.schedules
	};
};
