# Чек-лист проверки Atlas Beta

- **Stable (`main`)**: чистая версия от Chris12089 (`upstream/main`).
- **Beta (`beta`)**: наши доработки, заголовок окна `Atlas Beta #<commit>`.

## Загрузка

**Stable:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/MicroRivnexo/atlasbss/main/script.lua"))()
```

**Beta:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/MicroRivnexo/atlasbss/builds/beta.luau"))()
```

---

## Этап 1 — `combococonutfield` и мелкие заглушки
- [x] В заголовке окна отображается `Atlas Beta #<sha>`.
- [x] При включённых `Combo Coconuts` + `Change Field (Alt)` (`combo_field`) бот переходит на поле с активным комбо-кокосом *(исправлен пинг-понг между полями: добавлен lock на 8 сек)*.
- [ ] Приоритет выбора поля: сначала более высокий `Points`, при равенстве — текущее поле, затем ближайший по времени `End`.
- [ ] При достижении целевого значения `combo_amount` (если `< 100`) задача `combococonutfield` отключается.
- [ ] При выключении `combo` или `combo_field` в UI задача сразу останавливается.
- [ ] События `MythicMeteor` и `Triangulate` пока оставлены как `--todo` (нет бакета/переключателя в UI).

## Этап 2 — Боссы и мобы
### Реализовано (`19.vicious.luau`, `20.mondo.luau`)
- [x] `mondo`: при спавне Mondo Chick бот переходит на Mountain Top Field и убивает его (с учётом `avoidmondo`).
- [ ] `mondo_time`: при значении `< 15` бот ждёт, пока оставшееся время на баре Mondo опустится до указанного лимита.
- [ ] `mondo_prep` + `mondo_prep_time`: бот заранее приходит на Mountain Top Field по таймеру `workspace.Clock`.
- [ ] `mondo_loot`: после убийства Mondo собираются дропнутые токены и стикеры.
- [x] `vicious`: при спавне Vicious Bee бот переходит на его поле и убивает его (с учётом `avoidvicious` и `WaitingThorn`).
- [ ] **Boss Timers** (`3.combat.luau`): добавлено обновление таймеров `Commando Chick`, `Coconut Crab`, `Tunnel Bear`, `King Beetle`, `Stump Snail` раз в 1 сек (`Ready` или время кд).
- [ ] `vicious_min` / `vicious_max` / `vicious_gifted`: корректно фильтруются по уровню и gifted-статусу.
- [ ] `baby_love` / `baby_love_farm`: перед началом боя бот дожидается бафа Baby Love (при необходимости фармит его до 20 сек).
- [ ] Проверить `vicious_daily` / `vicious_ignore` (пока оставлено с `-- TODO`: нужен точный ключ дневного бонуса в `ClientStatCache`).

### Реализовано (`21.king_beetle.luau`, `22.tunnel_bear.luau`, `24.windy.luau`)
- [ ] `king_beetle`: проверка `IsMobReady("KingBeetle")`, вход на `Vector3.new(182, 9, 150)`, патруль по периметру арены до убийства / смерти / отмены.
- [ ] `tunnel_bear`: вход с 1 прыжком + глайдером в пике, затем чистая ходьба `48 → 62` студа до конца туннеля (вход и кайт подтверждены в игре; сбор лута с фильтром высоты/туннеля ждёт проверки при реальном убийстве).
- [ ] `king_beetle` и `tunnel_bear`: уважают `baby_love` (не заходят к боссу без бафа Baby Love).
- [ ] `windy`: фильтрация по `windy_min` / `windy_max`, суточный лимит `windy_max_kills`, преследование Windy Bee при смене поля.
- [ ] `vials_donate` + `vials_min`: донат 1 `CloudVial` в Wind Shrine при готовности кд и достаточном количестве.

### Реализовано (`amulets.luau`, `12.crab.luau`, `10.crab.luau`)
- [ ] `amulet_kb` / `amulet_snail` / `amulet_ant` / `amulet_cog` + `*_old`: автовыбор амулетов в `RewardsPopUp` через `2.menus.luau`.
- [ ] **Configure Amulet** модалки (`amulet_kb_open`, `amulet_snail_open`, `amulet_ant_open`, `amulet_cog_open`):
  - пресеты (`Custom`, `Blue Hive`, `Red Hive`, `White Hive`, `Attack`) + качество (`Any` / `Good` / `Godroll`);
  - в `Custom` для King Beetle — **4 реальных слота** (`Convert Rate`, `Attack 1 из 3`, `Field 1`, `Field 2`);
  - для `Ant` / `Shell` / `Cog` — сгруппированные секции статов (официальная Wiki) + `All Selected` / `Any Selected`.
- [x] `crab` + `crab_oil` + `avoidcrab` (`10.crab.luau`): проверено в игре — убивает Coconut Crab нормально, без урона и смертей (полоса вдоль края поля, отступ от обрыва 10 студов, предсказание зоны удара клешнями и обход кокосов).

### Осталось в Этапе 2
- [ ] `windy_degrade` (остановка фарма при деградации лута)
- [ ] `vicious_daily` / `vicious_ignore` (точный ключ дневного бонуса в `ClientStatCache`)

## Этап 3 — Ивенты и активности
### Реализовано (`26.ant.luau`, `27.roboparty.luau`, `28.badges.luau`, `23.toys.luau`)
- [x] `ant` + `ant_buy_pass`: проверено в игре (Round 12 / Score 60; подхват активного раунда, бесплатный и тикетный пасс, `Auto Dig`, спринклер, `antfire`, газонокосилки с `R = 13`, сбор токенов и фарм квоты без антов). *Дополнительно ждёт проверки на большом хайве.*
- [ ] `roboparty` + `roboparty_spawn` + `roboparty_mobs_bl`: поиск мобов `Party Cogmower/Cogturret/Mechsquito/Mega Mechsquito`, спавн через `Robo Party Cake`, фарм на поле моба (пропуск `Mountain Top Field`, если активен Mondo).
- [ ] `gummy_beacon_activate`: раскомментирован в `23.toys.luau` (работает через `Toys.DoToy`).
- [ ] `badges` + `badges_bl` + `badges_prio`: выбор поля по приоритету (`Highest Level`, `Lowest Level`, `Lowest Pollen Needed`), автовыключение с уведомлением при отсутствии доступных бейджей.
- [ ] `badges_claim`: раз в 15 сек собирает готовые бейджи через `BadgeEvent("Collect", set_name)`.

### Осталось в Этапе 3
- [ ] `amulet_ant` / `amulet_ant_old` (зависит от реализации `src/features/amulets.luau`)
- [ ] `gummy_beacon` + `gummy_beacon_fields_bl` (автофарм буст-поля после активации)

## Этап 4 — Крупные системы
### Реализовано (`stickers.luau`, `29.stickers.luau`, `31.quest_feed.luau`, `32.rbc.luau`)
- [x] `stacker` + `stacker_stickers`: активация Sticker Stacker **стикером** подтверждена в игре *(защита `Star Sign` и `Cub Skin`; fallback на 25 тикетов `stacker_tickets` отдельно ещё проверить)*.
- [ ] `stacker_discard` + `discard_stickers`: удаление выбранных стикеров (уменьшен кд со 120s до 10s + мгновенный сброс при включении; перепроверить реальное удаление `Elliptic Leaf` в книге).
- [ ] `quest_feed_bees`: выполнение приоритетных квестов `Feed` на минимальной по bond пчеле в своём улье (`ConstructHiveCellFromEgg`), разрешены только безопасные корма (`Treat`, `Strawberry`, `Blueberry`, `SunflowerSeed`, `Pineapple`, `Bitterberry`, `MoonCharm`).
- [ ] `rbc` (`32.rbc.luau`): базовое подключение к `EnabledTasks.rbc` (слушатели `RoboBearRoundStart`/`RoboBearRoundEnd`), переход на `rbc_best_blue_field` / `StateConfig.field`, надевание маски при `rbc_mask` и фарм активного раунда.

### Осталось в Этапе 4
- [ ] Полный автомат RBC: автостарт раундов, покупка пассов, выбор квестов/апгрейдов/пчёл, рероллы, `amulet_cog*`, выбор красного/белого поля и инструментов.
- [ ] `quest_treats` (автопокупка тритов за мёд) и `quest_rj_bee_bl` / `quest_bear_priority`.

## Этап 5 — Вебхуки и настройки UI
### Реализовано (`integrations/webhook.luau`, `33.webhook.luau`, `integrations/init.luau`)
- [ ] `webhook` + `webhook_url` + `webhook_interval`: периодическая отправка Discord embed со статусом (игрок, поле, мёд, пыльца/вместимость).
- [ ] `webhook_test`: кнопка **Send Test** отправляет тестовый embed и показывает уведомление об успехе/ошибке.
- [ ] `webhook_nectars`, `webhook_planters`, `webhook_items`, `webhook_drives`: включение/выключение соответствующих секций в embed.
- [ ] `anonymous`: скрывает ник в вебхуке (`Anonymous`).
- [ ] `auto_rejoin`: в `beta` перезапускает именно `builds/beta.luau` (проверить вместе с `auto_rejoin_public_fallback`).
- [ ] Уже работало из коробки (проверить): `webhook_disconnect` + `webhook_disconnect_id`, `mobile_toggle`, `start_minimized`.

### Осталось в Этапе 5
- [ ] `webhook_balloon`, `webhook_console`, `webhook_quest_done`, `webhook_stickers`, `webhook_beequips`, `webhook_dappershop`, `webhook_graph`.
- [ ] `dashboard` / `dashboard_key` (помечено `--todo dashboard` в `disconnect.luau`).
