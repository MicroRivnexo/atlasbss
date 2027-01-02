# Atlas Beta Testing Checklist

- **Stable (`main`)**: unmodified version from Chris12089 (`upstream/main`).
- **Beta (`beta`)**: our changes, with the window title `Atlas Beta #<commit>`.

## Loading

**Stable:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/MicroRivnexo/atlasbss/main/script.lua"))()
```

**Beta:**
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/MicroRivnexo/atlasbss/builds/beta.luau"))()
```

---

## Stage 1: `combococonutfield` and minor stubs
- [x] The window title displays `Atlas Beta #<sha>`.
- [x] With `Combo Coconuts` + `Change Field (Alt)` (`combo_field`) enabled, the bot moves to a field with an active combo coconut *(fixed switching back and forth between fields by adding an 8-second lock)*.
- [ ] Field selection priority: higher `Points` first; ties favor the current field, then the earliest `End` time.
- [ ] When the `combo_amount` target is reached (if `< 100`), the `combococonutfield` task is disabled.
- [ ] Disabling `combo` or `combo_field` in the UI stops the task immediately.
- [ ] The `MythicMeteor` and `Triangulate` events remain marked `--todo` (no bucket/UI toggle yet).

## Stage 2: Bosses and mobs
### Implemented (`19.vicious.luau`, `20.mondo.luau`)
- [x] `mondo`: when Mondo Chick spawns, the bot moves to Mountain Top Field and defeats it (respecting `avoidmondo`).
- [ ] `mondo_time`: when set to `< 15`, the bot waits until the remaining time on Mondo's bar reaches the specified limit.
- [ ] `mondo_prep` + `mondo_prep_time`: the bot arrives at Mountain Top Field in advance using the `workspace.Clock` timer.
- [ ] `mondo_loot`: after defeating Mondo, collect dropped tokens and stickers.
- [x] `vicious`: when Vicious Bee spawns, the bot moves to its field and defeats it (respecting `avoidvicious` and `WaitingThorn`).
- [ ] **Boss Timers** (`3.combat.luau`): update the `Commando Chick`, `Coconut Crab`, `Tunnel Bear`, `King Beetle`, and `Stump Snail` timers once per second (`Ready` or remaining cooldown).
- [ ] `vicious_min` / `vicious_max` / `vicious_gifted`: filter correctly by level and gifted status.
- [ ] `baby_love` / `baby_love_farm`: wait for the Baby Love buff before combat (farm it for up to 20 seconds if needed).
- [ ] Verify `vicious_daily` / `vicious_ignore` (still marked `-- TODO`: the exact daily bonus key in `ClientStatCache` is needed).

### Implemented (`21.king_beetle.luau`, `22.tunnel_bear.luau`, `24.windy.luau`)
- [x] `king_beetle`: tested in game; successfully defeats King Beetle.
- [ ] `tunnel_bear`: enter with one jump and deploy the glider at the apex, then walk `48 → 62` studs to the end of the tunnel (entry and kiting confirmed in game; loot collection with height/tunnel filtering still requires verification after an actual kill).
- [ ] `king_beetle` and `tunnel_bear`: respect `baby_love` (do not enter combat without the Baby Love buff).
- [ ] `windy`: filter by `windy_min` / `windy_max`, enforce the daily `windy_max_kills` limit, and follow Windy Bee when it changes fields.
- [ ] `vials_donate` + `vials_min`: donate one `CloudVial` to the Wind Shrine when its cooldown is ready and enough vials are available.

### Implemented (`amulets.luau`, `12.crab.luau`, `10.crab.luau`)
- [ ] `amulet_kb` / `amulet_snail` / `amulet_ant` / `amulet_cog` + `*_old`: automatically select amulets in `RewardsPopUp` via `2.menus.luau`.
- [ ] **Configure Amulet** modals (`amulet_kb_open`, `amulet_snail_open`, `amulet_ant_open`, `amulet_cog_open`):
  - presets (`Custom`, `Blue Hive`, `Red Hive`, `White Hive`, `Attack`) plus quality (`Any` / `Good` / `Godroll`);
  - `Custom` for King Beetle: **four actual slots** (`Convert Rate`, one of three `Attack` options, `Field 1`, `Field 2`);
  - for `Ant` / `Shell` / `Cog`: grouped stat sections (official wiki) plus `All Selected` / `Any Selected`.
- [x] `crab` + `crab_oil` + `avoidcrab` (`10.crab.luau`): tested in game; successfully defeats Coconut Crab without damage or deaths (route along the field edge, 10-stud clearance from the cliff, prediction of claw attack areas, and coconut avoidance).

### Remaining in Stage 2
- [ ] `windy_degrade` (stop farming when loot quality degrades).
- [ ] `vicious_daily` / `vicious_ignore` (exact daily bonus key in `ClientStatCache`).

## Stage 3: Events and activities
### Implemented (`26.ant.luau`, `27.roboparty.luau`, `28.badges.luau`, `23.toys.luau`)
- [x] `ant` + `ant_buy_pass`: tested in game (Round 12 / Score 60; resume an active round, free and ticket passes, `Auto Dig`, sprinkler, `antfire`, lawnmowers with `R = 13`, token collection, and quota farming when no ants remain). *Still needs additional testing with a large hive.*
- [ ] `roboparty` + `roboparty_spawn` + `roboparty_mobs_bl`: find `Party Cogmower/Cogturret/Mechsquito/Mega Mechsquito` mobs, spawn them via `Robo Party Cake`, and farm in the mob's field (skip `Mountain Top Field` when Mondo is active).
- [ ] `gummy_beacon_activate`: uncommented in `23.toys.luau` (works via `Toys.DoToy`).
- [ ] `badges` + `badges_bl` + `badges_prio`: select a field according to priority (`Highest Level`, `Lowest Level`, `Lowest Pollen Needed`), and disable automatically with a notification when no badges are available.
- [ ] `badges_claim`: collect completed badges every 15 seconds via `BadgeEvent("Collect", set_name)`.

### Remaining in Stage 3
- [ ] `amulet_ant` / `amulet_ant_old` (depends on the implementation in `src/features/amulets.luau`).
- [ ] `gummy_beacon` + `gummy_beacon_fields_bl` (automatically farm the boosted field after activation).

## Stage 4: Major systems
### Implemented (`stickers.luau`, `29.stickers.luau`, `31.quest_feed.luau`, `32.rbc.luau`)
- [x] `stacker` + `stacker_stickers` + `stacker_tickets`: tested in game; sticker activation and the 25-ticket fallback work *(protects `Star Sign` and `Cub Skin`)*.
- [x] `stacker_discard` + `discard_stickers`: tested in game; selected stickers are removed from the book (cooldown reduced from 120s to 10s, with an immediate reset on enabling).
- [x] `quest_feed_bees`: tested in game; completed `Feed any Treat to a Bee.` (`Feed Treats`) in `The Basics of Beesmas` (`ok=true, count=6028`), turned in the quest, and accepted the next one.
- [x] `quest_pollen` (field tokens `In <Field>` + snowflakes `Snowflake` / `TaskPrioTokens`): tested in game; completed `Clover`/`Mushroom` tokens and `Collect 50 Snowflakes.`.
- [x] `quest_mobs`: tested in game; completed `Defeat 5 Ladybugs.` (`5/5`, chaining all ready spawners continuously + `avoidmobs`).
- [x] `quest_presents`: tested in game; opened the dialog, selected `• Give Present to Science Bear.`, gave the present (`1 -> 0`), and completed `"Our First Delivery"`. *(On the next run, verify that NPCs are not skipped during respawn.)*
- [ ] `quest_level_bees` + `quest_treats`: level up a bee to the quest's target level using the bond table (`BOND_TABLE`); purchase additional treats from `TreatShop` via `ItemPackageEvent` if needed (check honey and confirm the purchase).
- [ ] `quest_rj` + `quest_rj_bee_bl`: use Royal Jelly on permitted non-`Gifted` bees (`RollTo*` flags are reset to `false` before rolling).
- [ ] `quest_bear_priority` + `Configure Bear Priority` modal: sort `StateQuests.List` by bear priority (1–14, higher number = higher priority).
- [ ] `rbc` (`32.rbc.luau`): basic integration with `EnabledTasks.rbc` (listeners for `RoboBearRoundStart`/`RoboBearRoundEnd`), move to `rbc_best_blue_field` / `StateConfig.field`, equip the mask if `rbc_mask` is enabled, and farm the active round.

### Remaining in Stage 4
- [ ] Full RBC automation: start rounds automatically, buy passes, select quests/upgrades/bees, reroll, handle `amulet_cog*`, and select red/white fields and tools.

## Stage 5: Webhooks and UI settings
### Implemented (`integrations/webhook.luau`, `33.webhook.luau`, `integrations/init.luau`)
- [ ] `webhook` + `webhook_url` + `webhook_interval`: periodically send a Discord embed with status (player, field, honey, pollen/capacity).
- [ ] `webhook_test`: the **Send Test** button sends a test embed and shows a success/error notification.
- [ ] `webhook_nectars`, `webhook_planters`, `webhook_items`, `webhook_drives`: toggle the corresponding sections in the embed.
- [ ] `anonymous`: hide the nickname in the webhook (`Anonymous`).
- [ ] `auto_rejoin`: in `beta`, restart specifically via `builds/beta.luau` (verify together with `auto_rejoin_public_fallback`).
- [x] `mobile_toggle`: tested in game (enabled by default).
- [ ] Already worked out of the box (verify): `webhook_disconnect` + `webhook_disconnect_id`, `start_minimized`.

### Remaining in Stage 5
- [ ] `webhook_balloon`, `webhook_console`, `webhook_quest_done`, `webhook_stickers`, `webhook_beequips`, `webhook_dappershop`, `webhook_graph`.
- [ ] `dashboard` / `dashboard_key` (marked `--todo dashboard` in `disconnect.luau`).
