# Спецификация HTTP/JSON и ubus API WrtGuard

[English version (API.md)](API.md)

Этот документ является единым источником истины для клиентов удаленного управления (включая `wrtguard-android`).

- **Базовый URL (роутер по умолчанию):** `http://192.168.1.1/cgi-bin/wrtguard-api` (или `https://192.168.1.1/cgi-bin/wrtguard-api`)
- **Маршрутизация:** Поддерживается как `PATH_INFO` (`/cgi-bin/wrtguard-api/v1/rules`), так и query-параметр (`?route=/v1/rules`).
- **Формат:** `application/json; charset=utf-8`
- **Локальный IPC:** Объект OpenWrt `ubus` `wrtguard` (`ubus call wrtguard <метод> '<json>'`).

---

## 1. Аутентификация

Регулируется настройкой `wrtguard.settings.api_auth_mode` (`both`, `token`, `ubus`):

1. **Токен в заголовке:**
   - `Authorization: Bearer <token>` или `X-WrtGuard-Token: <token>`
   - Принимается либо статический `api_token` из настроек WrtGuard, либо активная сессия `ubus_rpc_session` из `/v1/auth/login`.
2. **Вход по логину/паролю OpenWrt (`/v1/auth/login`):**
   - Проверяет учетные данные через `rpcd` `session.login` и выдает токен сессии (срок действия 3600 сек).

### Коды ошибок

| HTTP Статус | `code` | Описание |
|---|---|---|
| `400` | `VALIDATION_ERROR` / `INVALID_ARGUMENT` / `INVALID_JSON` | Ошибка валидации (поле `field` указывает проблемный параметр) |
| `401` | `UNAUTHORIZED` | Отсутствует или неверен токен / логин и пароль |
| `403` | `API_DISABLED` | HTTP API отключен в настройках WrtGuard |
| `404` | `NOT_FOUND` | Правило, группа, пресет или эндпоинт не найдены |
| `413` | `PAYLOAD_TOO_LARGE` | Тело запроса превышает 1 МБ |
| `502` | — | Ошибка обращения к GitHub / зеркалу при проверке обновлений |

Пример ответа с ошибкой:
```json
{
  "ok": false,
  "error": "Регулярное выражение небезопасно (риск ReDoS / вложенные квантификаторы)",
  "field": "regexes",
  "code": "VALIDATION_ERROR"
}
```

---

## 2. Методы API

### 2.1. `auth` / `ping` / `version`

#### `GET /v1/ping` *(публичный)*
Ответ `200`:
```json
{
  "ok": true,
  "service": "wrtguard",
  "version": "1.0.0",
  "timestamp": 1765560000
}
```

#### `GET /v1/version` *(публичный)*
Ответ `200`:
```json
{
  "ok": true,
  "version": "1.0.0",
  "openwrt": {
    "distrib_release": "24.10.0",
    "distrib_target": "x86/64",
    "distrib_arch": "x86_64",
    "pkg_mgr": "opkg"
  }
}
```

#### `POST /v1/auth/login` *(публичный)*
Запрос:
```json
{
  "username": "root",
  "password": "router-password"
}
```
Ответ `200`:
```json
{
  "ok": true,
  "token": "0123456789abcdef0123456789abcdef",
  "auth_type": "ubus",
  "expires": 3600
}
```

---

### 2.2. `devices` и `groups`

#### `GET /v1/devices`
Возвращает обнаруженные устройства сети (DHCP leases, `ip neigh`, статические записи UCI) с их онлайн-статусом и привязанными правилами.

Ответ `200`:
```json
{
  "ok": true,
  "lang": "ru",
  "devices": [
    {
      "mac": "aa:bb:cc:dd:ee:01",
      "hostname": "notebook",
      "display_name": "notebook",
      "ip": "192.168.1.50",
      "ips": ["192.168.1.50"],
      "ipv6s": [],
      "online": true,
      "iface": "br-lan",
      "sources": ["dhcp", "neigh"],
      "status": "allowed",
      "rules": [
        {
          "id": "rule_kids_video",
          "name": "Видео для ребенка",
          "enabled": true,
          "paused": false,
          "status": "allowed",
          "blocking": false,
          "used_sec": 1800,
          "limit_sec": 7200,
          "remaining_sec": 5400,
          "bonus_remaining_sec": 0
        }
      ]
    }
  ],
  "groups": [
    {
      "id": "grp_kids",
      "name": "Устройства ребенка",
      "members": ["notebook", "aa:bb:cc:dd:ee:02"]
    }
  ]
}
```

#### `POST /v1/groups`
Создает или обновляет профиль/группу устройств.

#### `DELETE /v1/groups/{id}`
Удаляет группу.

---

### 2.3. `rules`

#### Схема правила
- `id`: строка (опционально при `POST`, обязательно в `PUT /v1/rules/{id}`)
- `name`: строка (1..80 символов)
- `enabled`: boolean
- `paused`: boolean
- `emergency_block`: boolean (экстренная блокировка)
- `target_type`: `"hostname" | "mac" | "ip" | "group"`
- `targets`: массив строк
- `rule_type`: `"preset" | "domain" | "regex" | "ip_port" | "full_block"`
- `domains`: массив доменов/URL (URL автоматически нормализуются в домены)
- `regexes`: массив регулярных выражений (проверяются на ReDoS)
- `ips`: массив IPv4/IPv6/CIDR
- `ports`: массив портов (`"443"`, `"tcp/8080"`, `"udp/50000-50100"`)
- `presets`: массив ID пресетов
- `schedules`: массив `{ "days": [1..7], "start": "HH:MM", "end": "HH:MM" }` или `"1,2,3,4,5|22:00-07:00"` (1=Пн..7=Вс; ночные интервалы поддерживаются; пересечения отклоняются)
- `daily_limit_min`: целое `0..1440` (`0` = без лимита)
- `doh_block`: boolean (по умолчанию `true`)
- `dot_block`: boolean (по умолчанию `true`)
- `quic_block`: `"blocked" | "all" | "off"`

#### `GET /v1/rules`
Список всех правил с текущим состоянием `state.status` (`allowed | schedule_blocked | quota_exceeded | active_blocked | bonus | paused | disabled | emergency`).

#### `POST /v1/rules/validate`
Валидация правила без сохранения.

#### `POST /v1/rules` / `PUT /v1/rules/{id}`
Создание/обновление правила и атомарное применение `nftables`.

#### `DELETE /v1/rules/{id}`
Удаление правила.

#### `POST /v1/rules/{id}/toggle`
```json
{
  "mode": "paused",
  "value": true
}
```
`mode`: `"enabled"`, `"paused"` или `"emergency_block"`. Если `value` не передан — инвертирует текущее значение.

---

### 2.4. `presets`

- `GET /v1/presets` — список категорий (`video_streaming`, `games`, `social`, `telegram`), сценариев (`tpl_entertainment_2h`, `tpl_internet_3h`, `tpl_school_mode`, `tpl_entertainment_block`) и пользовательских пресетов.
- `POST /v1/presets` — редактирование доменов/regex пресета или создание собственного.
- `POST /v1/presets/apply` — применение пресета в 1 клик:
  ```json
  {
    "preset_id": "tpl_entertainment_2h",
    "target_type": "hostname",
    "targets": ["notebook"]
  }
  ```

---

### 2.5. `quota`

- `GET /v1/quota` (опционально `?rule_id=...`) — потраченное и оставшееся время по каждому правилу.
- `POST /v1/quota/bonus` — начисление бонусного времени (`1..1440` минут):
  ```json
  {
    "rule_id": "rule_kids_video",
    "minutes": 30
  }
  ```

---

### 2.6. `stats`

- `GET /v1/stats` — параметры фильтрации: `date_from=YYYY-MM-DD`, `date_to=YYYY-MM-DD`, `device`, `service`.
- `POST /v1/stats/clear` — очистка статистики:
  - Вся статистика: `{"mode": "all", "reset_quotas": false}`
  - По устройству: `{"mode": "device", "device": "notebook"}`
  - Старше N дней: `{"mode": "older_than", "days": 30}`
- `POST /v1/stats/flush` — принудительный сброс статистики и счётчиков из RAM (`/tmp/wrtguard/`) на flash (`/etc/wrtguard/`).

---

### 2.7. `system`

- `GET /v1/system/status` — версия, настройки (без раскрытия raw `api_token`), информация об OpenWrt и статус совместимости с `forkop`/`nftables`/`dnsmasq`.
- `PUT /v1/system/settings` — сохранение глобальных настроек (`enabled`, `lang`, `poll_interval`, `flush_interval`, `stats_retention_days`, `stats_max_kb`, `dns_intercept`, `block_doh`, `block_dot`, `block_quic`, `forkop_compat`, `api_enabled`, `api_auth_mode`, `api_token`, `update_mirror`, `update_proxy`, `lan_iface`, `log_level`, `log_max_kb`, `log_rotate_count`).
- `POST /v1/system/update/check` — проверка обновлений (`mirror`, `proxy`).
- `POST /v1/system/update/apply` — запуск фонового обновления (`mirror`, `proxy`, `version`). Установщик загружается из последнего релиза GitHub; `version` выбирает версию пакетов.

---

### 2.8. `logs`

- `GET /v1/logs` — чтение журнала событий из RAM (`/tmp/wrtguard/wrtguard.log`). Параметры: `lines` (`1..1000`, по умолчанию `200`), `level` (`error|warn|info|debug`). Возвращает строки, размер, параметры ротации и список ротированных файлов.
- `DELETE /v1/logs` / `POST /v1/logs/clear` — очистка активного и ротированных файлов журнала в `/tmp/wrtguard/`.
