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
- [ ] В заголовке окна отображается `Atlas Beta #<sha>`.
- [ ] При включённых `Combo Coconuts` + `Change Field (Alt)` (`combo_field`) бот переходит на поле с активным комбо-кокосом.
- [ ] Приоритет выбора поля: сначала более высокий `Points`, при равенстве — текущее поле, затем ближайший по времени `End`.
- [ ] При достижении целевого значения `combo_amount` (если `< 100`) задача `combococonutfield` отключается.
- [ ] При выключении `combo` или `combo_field` в UI задача сразу останавливается.
- [ ] События `MythicMeteor` и `Triangulate` пока оставлены как `--todo` (нет бакета/переключателя в UI).

## Этап 2 — Боссы и мобы
### Реализовано (`19.vicious.luau`, `20.mondo.luau`)
- [ ] `mondo`: при спавне Mondo Chick бот переходит на Mountain Top Field и убивает его (с учётом `avoidmondo`).
- [ ] `mondo_time`: при значении `< 15` бот ждёт, пока оставшееся время на баре Mondo опустится до указанного лимита.
- [ ] `mondo_prep` + `mondo_prep_time`: бот заранее приходит на Mountain Top Field по таймеру `workspace.Clock`.
- [ ] `mondo_loot`: после убийства Mondo собираются дропнутые токены и стикеры.
- [ ] `vicious`: при спавне Vicious Bee бот переходит на его поле и убивает его (с учётом `avoidvicious` и `WaitingThorn`).
- [ ] `vicious_min` / `vicious_max` / `vicious_gifted`: корректно фильтруются по уровню и gifted-статусу.
- [ ] `baby_love` / `baby_love_farm`: перед началом боя бот дожидается бафа Baby Love (при необходимости фармит его до 20 сек).
- [ ] Проверить `vicious_daily` / `vicious_ignore` (пока оставлено с `-- TODO`: нужен точный ключ дневного бонуса в `ClientStatCache`).

### Осталось в Этапе 2
- [ ] `windy` (+ `vials_donate`)
- [ ] `tunnel_bear`, `king_beetle`, `amulet_kb`, `amulet_snail`, `crab_oil`

## Этап 3 — Ивенты и активности *(в плане)*
- [ ] `ant` (`ant_buy_pass`, `amulet_ant`)
- [ ] `roboparty`
- [ ] `gummy_beacon`
- [ ] `badges`

## Этап 4 — Крупные системы *(в плане)*
- [ ] `rbc` (`rbc_*`, `amulet_cog*`)
- [ ] `quest_feed_bees`, `quest_treats`, `stacker_stickers`, `discard_stickers`

## Этап 5 — Вебхуки и настройки UI *(в плане)*
- [ ] `webhook_*`
- [ ] `auto_rejoin`, `anonymous`, `mobile_toggle`, `start_minimized`, `dashboard_key`
