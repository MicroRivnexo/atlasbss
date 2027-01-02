const Types = require("@s/types")
const State = require("@s/state")
const HttpService = require("@s/services").HttpService

export type ConfigValue = boolean | number | string | { [string]: boolean? } | { [string]: number? }
export type ActionCallback = (new: ConfigValue?, old: ConfigValue?, loaded: boolean?) -> ()

export type ConfigEvents = {
	Update: ((value: ConfigValue) -> ())?,
	Listeners: { (value: ConfigValue) -> ()? },
	DropdownClose: (() -> ())?,
}

const StateConfig: { [string]: ConfigValue? } = {}
const StateVersion: { [string]: number } = {}
const Defaults: { [string]: ConfigValue? } = {}
const Sliders: { [string]: Types.SchemaSlider? } = {}
const Actions: { [string]: { ActionCallback }? } = {}
const Events: { [string]: ConfigEvents? } = {}
const ProfileListeners: { () -> () } = {}
local profile_version = 0

const PRIVATE_FIELDS: { [string]: boolean? } = {
	-- Secrets and personal identifiers
	private_server_link = true,
	webhook_url = true,
	webhook_graph_url = true,
	webhook_disconnect_id = true,
	dashboard_key = true,

	-- Local automation, spending, purchasing, deletion, and outbound permissions + related allow/exclusion lists
	autofarm = true,
	auto_rejoin = true,
	auto_rejoin_public_fallback = true,
	webhook = true,
	webhook_graph = true,
	dashboard = true,

	stacker = true,
	stacker_tickets = true,
	stacker_stickers = true,
	hidden_stickers = true,
	stacker_discard = true,
	discard_stickers = true,
	printer = true,
	printer_eggs = true,
	dapper = true,
	dapper_slots = true,
	bq_del = true,

	quest_enabled = true,
	quest_rj = true,
	quest_rj_bee_bl = true,
	quest_feed_bees = true,
	quest_level_bees = true,
	quest_treats = true,
	quest_presents = true,
	quest_presents_panda = true,
	quest_windshrine = true,
	quest_share_beans = true,
	quest_craft = true,
	quest_items = true,

	ant = true,
	ant_buy_pass = true,
	starsaw = true,
	starsaw_wl = true,
	roboparty_spawn = true,
	planters_enabled = true,
	planters_method = true,
	planters_nectar_allowed_planters = true,
	planters_rewards_enabled = true,
	planters_rewards_swirled = true,
	planters_rewards_swirled_p = true,
	planters_rewards_caustic = true,
	planters_rewards_caustic_p = true,
	convert_honey = true,
	convert_honey_at = true,
	convert_balloon = true,
	convert_balloon_at = true,
	convert_balloon_bag = true,
	convert_balloon_bloat = true,
	rbc_buy_pass = true,
	rbc_buy_drives = true,
	rbc_reroll_bees = true,
	rbc_reroll_upgrades = true,
	rbc_stacker = true,
	rbc_enabled = true,
	rbc_quit_at_round = true,
	rbc_disable_at_round = true,
	rbc_pass_cooldown = true,
	rbc_reroll_bees_max = true,
	rbc_materials = true,
	rbc_boosters = true,
	rbc_booster_srbc = true,
	rbc_boosters_round = true,
	rbc_stacker_rbc = true,
	rbc_stacker_round = true,
	rbc_goo_method = true,
	rbc_reroll_quests = true,
	rbc_reroll_quests_min = true,
	rbc_cog_upgrades = true,
	rbc_reroll_upgrades_max = true,
	rbc_upgrades = true,
	rbc_upgrade_selected = true,
	rbc_upgrade_max_stacks = true,
	rbc_cake_pass_limit = true,
	rbc_cake_cog_limit = true,
	rbc_cake_gumdrops = true,
	rbc_cake_gumdrops_limit = true,

	sprouts_plant = true,
	sprouts_amount = true,

	vials_donate = true,
	windshrine = true,
	windshrine_item = true,
	windshrine_amount = true,

	convert_reset = true,
	convert_instant = true,
	convert_allowed_instants = true,
	convert_enzymes = true,
	convert_snowflake = true,
	convert_coconut_use = true,

	materials = true,
	boosters_enabled = true,
	x4_enabled = true,
	x4_sources = true,
	x4_field = true,
	x4_window = true,
	x4_no_limit = true,
	x4_loaded = true,
	x4_smooth = true,
	x4_normal = true,
	x4_glitter = true,
	boosters_allowed = true,
	condenser = true,
	stingers = true,
	stingers_wl = true,
	crab_oil = true,

	amulet_kb = true,
	amulet_snail = true,
	amulet_ant = true,
	amulet_cog = true,
	amulet_kb_old = true,
	amulet_snail_old = true,
	amulet_ant_old = true,
	amulet_cog_old = true,
}

const PUBLIC_SAFE_FIELDS: { [string]: boolean? } = {
	-- Farming preferences (non-spending, non-automation-arming)
	field = true,
	face_balloons = true,
	face_gballoons = true,
	face_bubbles = true,
	face_gbubbles = true,
	face_blooms = true,
	face_center = true,
	face_direction = true,
	face_direction_dir = true,
	face_fires = true,
	face_refresh = true,
	face_method = true,
	guiding = true,
	follow = true,
	follow_sprinkler_only = true,
	badges = true,
	badges_prio = true,
	smiley = true,
	duped_tokens = true,
	duped_tokens_wl = true,
	priority_tokens = true,
	honey_tokens = true,
	gummy_star = true,
	blooms = true,
	petals = true,
	lobs = true,
	fuzzbombs = true,
	puppy_ball = true,
	leaves = true,
	marks = true,
	clouds = true,
	balloons = true,
	scorching = true,
	scorching_score = true,
	xflame = true,
	xflame_tokens = true,
	flames = true,
	precise = true,
	precise_mark = true,
	precise_mark_stand = true,
	pop_star = true,
	bubbles = true,
	combo = true,
	combo_field = true,
	combo_amount = true,
	coconuts = true,
	showers = true,
	falling_token_prio = true,
	falling_token_min = true,

	-- Convert preferences (non-spending)
	convert_wait = true,
	convert_wait_time = true,
	convert_precise_stand = true,
	convert_precise_stand_at = true,
	convert_coconut_stand = true,
	convert_coconut_stand_at = true,
	convert_festive_gift = true,
	convert_field = true,
	convert_honey_mask = true,
	convert_honey_mask_wreath = true,
	convert_default_mask = true,

	-- Sprouts & Puffshrooms (non-planting)
	sprouts_enabled = true,
	sprouts_fields_bl = true,
	sprouts_rarity_bl = true,
	sprouts_collect = true,
	puffs_enabled = true,
	puffs_high_lvl_priority = true,
	puffs_maintain = true,
	puffs_min_lvl = true,
	puffs_max_lvl = true,
	puffs_min_time = true,
	puffs_min_rarity = true,

	-- Combat preferences (non-spending, non-purchasing)
	demon_mask = true,
	demon_mask_wl = true,
	baby_love = true,
	baby_love_farm = true,
	tunnel_bear = true,
	king_beetle = true,
	avoid_mobs = true,
	aphid = true,
	ladybug = true,
	beetle = true,
	spider = true,
	mantis = true,
	scorpion = true,
	werewolf = true,
	snowbear = true,
	roboparty = true,
	roboparty_mobs_bl = true,

	-- Planters (harvest/threshold preferences)
	planters_manual_farm_field = true,
	planters_nectar_farm_field = true,
	planters_nectar_ignore_smoking = true,
	planters_nectar_ignore_field_degradation = true,
	planters_nectar_preset = true,
	planters_nectar_fields_bl = true,
	planters_nectar_harvest_at_percentage = true,
	planters_nectar_harvest_at = true,
	planters_nectar_harvest_after_time = true,
	planters_nectar_time_to_harvest = true,

	-- Movement & visual preferences (non-privacy, non-network)
	cannon = true,
	jump_shortcuts = true,
	glider = true,
	slider_text_boxes = true,
	mobile_toggle = true,
	start_minimized = true,
	window_title = true,
	window_background = true,
	window_scale = true,
	color = true,
	hide_tokens = true,
	hide_honey_tokens = true,
	hide_particles = true,
	hide_particles_bl = true,
	hide_duped_tokens = true,
	hide_blooms = true,
	hide_marks = true,
	hide_bees = true,
	hide_textures = true,
	hide_decorations = true,
	hide_other_players = true,
	hide_bss_ui = true,
}

const function IsPrivate(id: string): boolean
	return PRIVATE_FIELDS[id] == true
end

const function IsPublicSafe(id: string): boolean
	return PUBLIC_SAFE_FIELDS[id] == true and not PRIVATE_FIELDS[id]
end

const function values_equal(a: ConfigValue?, b: ConfigValue?): boolean
	if a == b then
		return true
	end

	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end

	for key, value in a do
		if b[key] ~= value then
			return false
		end
	end

	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

const function GetSliderValue(value: number, min: number, max: number, step: number?): number
	const clamped = math.clamp(value, min, max)
	const rounded = if step then math.floor(clamped / step + 0.5) * step else math.floor(clamped)
	return math.clamp(rounded, min, max)
end

const function GenerateDefaults(schema: Types.Schema)
	for _, tab in schema do
		const folders: { Types.SchemaFolder } = {}

		for _, child in tab.Children do
			if child.Kind == "navbar" then
				for _, folder in child.Children do
					table.insert(folders, folder)
				end
			else
				table.insert(folders, child)
			end
		end

		for _, folder in folders do
			if not folder.Children then
				continue
			end

			for _, item in folder.Children do
				local id: string
				local default: ConfigValue?

				if item.Kind == "slider" then
					id = item.ID
					Sliders[id] = item

					const val = item.Default or item.Min
					const step = if item.Options then item.Options.Step else nil
					default = GetSliderValue(val, item.Min, item.Max, step)
				elseif item.Kind == "dropdown" then
					id = item.ID
					default = item.Default

					if default == nil and item.Options and (item.Options.Multiple or item.Options.Blacklist) then
						default = {}
					end
				elseif item.Kind == "switch" or item.Kind == "textbox" or item.Kind == "colorpicker" then
					id = item.ID
					default = item.Default
				else
					continue
				end

				if default ~= nil then
					assert(Defaults[id] == nil, `Duplicate ID: {id}`)
					StateConfig[id] = default
					Defaults[id] = default
				end
			end
		end
	end

	if Defaults.rbc_upgrade_max_stacks == nil then
		const caps: { [string]: number? } = {}
		StateConfig.rbc_upgrade_max_stacks = caps
		Defaults.rbc_upgrade_max_stacks = caps
	end
end

const function Export(include_private: boolean?): string
	const config = {}

	for id, default in Defaults do
		const current = StateConfig[id]

		if (include_private or IsPublicSafe(id)) and not values_equal(current, default) then
			config[id] = current
		end
	end

	return HttpService:JSONEncode(config)
end

const function WriteConfig(name: string, contents: string?): (boolean, string?)
	const ok, err = pcall(function()
		-- stylua: ignore
		if not isfolder("atlas") then makefolder("atlas") end
		writefile(`atlas/{name}.json`, contents or Export(true))
	end)

	return ok, if ok then nil else tostring(err)
end

local pending_save: thread?
local changed = false

const function SaveConfig(now: boolean?, force: boolean?): (boolean, string?)
	if pending_save then
		task.cancel(pending_save)
		pending_save = nil
	end

	if now then
		-- stylua: ignore start
		changed = changed or force == true
		if not changed then return true, nil end

		const ok, err = WriteConfig(State.ActiveConfig)
		if not ok then return false, err end
		changed = false
	else
		changed = true
		pending_save = task.delay(1, function()
			pending_save = nil
			const ok, err = SaveConfig(true)

			if not ok and err then
				const notify = State.Notify
				if notify then
					notify("Failed to save config", err, { Type = "error" })
				else
					warn(`Failed to save config: {err}`)
				end
			end
		end)
	end

	return true, nil
end

const function run_action(
	id: string,
	value: ConfigValue?,
	old: ConfigValue?,
	loaded: boolean?,
	expected_version: number?
)
	-- stylua: ignore start
	const list = Actions[id]
	if not list or #list == 0 then return end
	-- stylua: ignore end

	const snapshot = table.clone(list)
	for _, action in snapshot do
		if expected_version and StateVersion[id] ~= expected_version then
			return
		end

		const ok, err = pcall(action, value, old, loaded)
		if not ok then
			const notify = State.Notify
			const shown = if notify
				then pcall(notify, `Action Failed: {id}`, tostring(err), { Type = "error" })
				else false
			if not shown then
				warn(`Config action failed for {id}: {err}`)
			end
		end
	end
end

const function RunAction(id: string, value: ConfigValue?, old: ConfigValue?)
	run_action(id, value, old, nil, StateVersion[id])
end

--- For values that came from loading a config instead of changing in ui
const function RunLoadedAction(id: string, value: ConfigValue?, old: ConfigValue?, expected_version: number?)
	run_action(id, value, old, true, expected_version or StateVersion[id])
end

const function GetVersion(id: string): number
	return StateVersion[id] or 0
end

const function GetProfileVersion(): number
	return profile_version
end

const function NotifyProfileChange()
	profile_version += 1
	const snapshot = table.clone(ProfileListeners)
	for _, fn in snapshot do
		const ok, err = pcall(fn)
		if not ok then
			warn(`Profile change listener failed: {err}`)
		end
	end
end

const function OnProfileChange(fn: () -> ()): () -> ()
	if not table.find(ProfileListeners, fn) then
		table.insert(ProfileListeners, fn)
	end

	return function()
		const idx = table.find(ProfileListeners, fn)
		if idx then
			table.remove(ProfileListeners, idx)
		end
	end
end

--- `silent = true` skips calling the action and automatic save but still updates the UI.
const function Set(id: string, value: ConfigValue, silent: boolean?): (boolean, number?)
	const old = StateConfig[id]
	if values_equal(old, value) then
		return false, nil
	end

	const version = (StateVersion[id] or 0) + 1
	StateVersion[id] = version
	StateConfig[id] = value
	const events_map = Events[id]

	if events_map then
		-- stylua: ignore start
		const update = events_map.Update
		if update then update(value) end
		-- stylua: ignore end

		for _, listener in events_map.Listeners do
			if StateVersion[id] ~= version then
				break
			end
			listener(value)
		end
	end

	if not silent then
		run_action(id, value, old, nil, version)

		if Defaults[id] ~= nil then
			SaveConfig()
		end
	end
	return true, version
end

const function GetUpdateEvent(id: string): ((value: ConfigValue) -> ())?
	const events_map = Events[id]
	return events_map and events_map.Update
end

const function GetEvents(id: string): ConfigEvents
	local events_map = Events[id]
	if events_map then
		return events_map
	else
		const new: ConfigEvents = { Listeners = {} }
		Events[id] = new
		return new
	end
end

const function BindUpdate(instance: Instance, id: string, update: (ConfigValue) -> ())
	const events = GetEvents(id)
	events.Update = update

	instance.Destroying:Once(function()
		events.Update = nil
	end)
end

const function OnChange(id: string, fn: ActionCallback): () -> ()
	local list = Actions[id]
	if not list then
		list = {}
		Actions[id] = list
	end
	if not table.find(list :: { ActionCallback }, fn) then
		table.insert(list :: { ActionCallback }, fn)
	end

	return function()
		const current = Actions[id]
		if not current then
			return
		end
		const idx = table.find(current, fn)
		if idx then
			table.remove(current, idx)
		end
	end
end

const function Subscribe(id: string, fn: (value: ConfigValue) -> ())
	const listeners = GetEvents(id).Listeners
	table.insert(listeners, fn)

	return function()
		const index = table.find(listeners, fn)
		if index then
			table.remove(listeners, index)
		end
	end
end

return {
	State = StateConfig :: Types.StateConfig,
	Values = StateConfig,
	Defaults = Defaults,
	Sliders = Sliders,
	Events = Events,

	IsPrivate = IsPrivate,
	IsPublicSafe = IsPublicSafe,
	GetVersion = GetVersion,
	GetProfileVersion = GetProfileVersion,
	NotifyProfileChange = NotifyProfileChange,
	OnProfileChange = OnProfileChange,
	GenerateDefaults = GenerateDefaults,
	GetSliderValue = GetSliderValue,
	SaveConfig = SaveConfig,
	WriteConfig = WriteConfig,
	Export = Export,

	RunAction = RunAction,
	RunLoadedAction = RunLoadedAction,
	Set = Set,

	GetUpdateEvent = GetUpdateEvent,
	GetEvents = GetEvents,
	BindUpdate = BindUpdate,
	OnChange = OnChange,
	Subscribe = Subscribe,
}
