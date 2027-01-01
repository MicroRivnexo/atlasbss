-- Observe independently of the farm queue. Never claim a task, move, equip or send input.
const State = require("@s/state")
const Config = require("@s/core/config")
const cfg = Config.State
const Services = require("@s/services")
const Storage = Services.ReplicatedStorage
const Player = Services.LocalPlayer
const Remotes = require("@s/remotes")
const Fields = require("@s/movement/field").FieldNames
const Items = require("@s/listeners/state").Items
const Listeners = require("@s/core/listeners")
const Toggle = require("@s/listeners/events/rbc")
const RBC = require("@s/features/rbc")
const session = RBC.State

const function server_time(): number?
	const clock = workspace:FindFirstChild("ServerTime") :: NumberValue?
	return if clock then clock.Value else nil
end

const function get_active(data: any): any
	const log = data and data.RoboChallenges
	return if type(log) == "table" and type(log.ActiveChallenge) == "table" then log.ActiveChallenge else nil
end

const function coordinate(value: any, prefix: string): number?
	if type(value) == "string" then
		value = tonumber(string.match(value, "^" .. prefix .. "(%d+)$") or "")
	end
	if type(value) == "number" and value > 0 and value % 1 == 0 then return value end
	return nil
end

const function bee_files(options: any, honeycomb: any): any
	const result: any = {}
	if type(honeycomb) ~= "table" then return result end
	const tools = require(Storage.HoneycombFileTools)
	const types = require(Storage.BeeTypes)
	for i, coords in options do
		const x, y = coordinate(coords[1], "x"), coordinate(coords[2], "y")
		if not x or not y then continue end
		const file = Remotes.SecureCall(tools.GetBeeFile, Storage.HoneycombFileTools, honeycomb, x, y)
		if type(file) ~= "table" or type(file.Type) ~= "string" then continue end
		const def = Remotes.SecureCall(types.Get, Storage.BeeTypes, types, file.Type)
		if type(def) ~= "table" then continue end
		result[i] = {
			Type = file.Type, Lvl = file.Lvl, Color = def.ColorType or "None",
			Gifted = type(file.Traits) == "table" and table.find(file.Traits, "Gifted") ~= nil,
		}
	end
	return result
end

local catalog: any = nil
const function upgrades(options: any, active: any, cogs: number)
	if not catalog then
		const module = require(Storage.RBCUpgrades)
		catalog = Remotes.SecureCall(module.GetUpgrades, Storage.RBCUpgrades)
	end
	-- The game edits lock flags locally. Never associate them with a replacement offer.
	const current = active.ActiveUpgradeOptions
	local offers = options
	if type(current) == "table" then
		if #current ~= #options then return nil end
		for i, offer in options do
			const fresh = current[i]
			if offer == "None" then
				if fresh ~= offer then return nil end
			elseif type(fresh) ~= "table" or fresh[1] ~= offer[1] or fresh[2] ~= offer[2] then
				return nil
			end
		end
		offers = current
	end
	return RBC.pick_upgrade(offers, cfg, active, cogs, catalog)
end

const function round_advice(data: any, active: any, server: number?)
	const quest = active.ActiveQuest
	local progress = nil
	if type(quest) == "table" and type(quest.Tasks) == "table" and #quest.Tasks > 0 and #quest.Tasks <= 3 then
		const quests = require(Storage.Quests)
		-- Omitting questName prevents the client's CompleteQuest branch.
		-- GetProgression may update the baseline for negative deltas and score tasks.
		const start = if type(quest.StartValues) == "table" then table.clone(quest.StartValues) else nil
		progress = Remotes.SecureCall(quests.GetProgression, Storage.Quests, quests, quest.Tasks, data, start)
	end
	return RBC.round(active, cfg, progress, server, next(Items.GoldCog) ~= nil, Fields)
end

const function dialog_advice(screen: any, data: any, server: number?)
	const npc = screen and screen:FindFirstChild("NPC")
	if not npc or not npc.Visible or not RBC.isDialog(npc) then return nil end
	-- ActionTag can be private to the NPC controller. Do not infer it from translated button text.
	const tag = npc:GetAttribute("ActionTag")
	if type(tag) ~= "string" then return RBC.dialog(nil, data, cfg, server, nil, false, false) end
	const place = require(Services.ReplicatedFirst.PlaceInfo)
	return RBC.dialog(tag, data, cfg, server, nil, Player.Honeycomb.Value ~= nil, place.IsMain == true)
end

const function observe(data: any, active: any, screen: any, server: number?)
	const phase = session.phase
	if phase == "EndScreen" then return RBC.claim() end
	if phase == "Idle" or phase == "BetweenRounds" then return dialog_advice(screen, data, server) end
	if not active or active.Round ~= session.round then return nil end
	const cogs = data.Eggs and data.Eggs.Cog or 0
	if phase == "BeeSelect" then
		return RBC.pick_bee(bee_files(session.options, data.Honeycomb), cfg, active, cogs)
	elseif phase == "QuestSelect" then
		return RBC.pick_quest(session.options, cfg, active, session.free)
	elseif phase == "UpgradeSelect" then
		return upgrades(session.options, active, cogs)
	elseif RBC.running(active) then
		return round_advice(data, active, server)
	end
	return nil
end

const function ready(): boolean
	return State.Active and cfg.autofarm and cfg.rbc_enabled and not State.Context.Cancelled
		and session.profile == State.ActiveConfig and State.Humanoid ~= nil and State.Humanoid.Health > 0
end

const function receive(kind: string, payload: any, second: any, _third: any)
	if not State.Active or not cfg.rbc_enabled then return end
	if session.profile ~= State.ActiveConfig then RBC.Reset(State.ActiveConfig) end
	RBC.Receive(kind, payload, second, get_active(Remotes.Cache()), os.clock(), server_time())
end

const watched_configs = {
	"autofarm",
	"rbc_enabled",
	"rbc_preset",
	"rbc_upgrades",
	"rbc_upgrade_selected",
	"rbc_upgrade_max_stacks",
	"rbc_upgrade_list",
	"rbc_highest_cog",
	"rbc_cog_convert",
	"rbc_cog_max_round",
	"rbc_reroll_bees",
	"rbc_reroll_bees_max",
	"rbc_reroll_upgrades",
	"rbc_reroll_upgrades_max",
	"rbc_reroll_quests",
	"rbc_reroll_quests_min",
	"rbc_mask",
	"rbc_mask_min_round",
	"rbc_red_mask",
	"rbc_blue_mask",
	"rbc_white_mask",
	"rbc_tool",
	"rbc_tool_min_round",
	"rbc_red_tool",
	"rbc_blue_tool",
	"rbc_white_tool",
	"rbc_gold_cog",
	"rbc_gold_cog_max",
	"rbc_precise",
	"rbc_precise_min",
	"rbc_homepage",
	"rbc_homepage_min",
	"rbc_quit_at_round",
	"rbc_disable_at_round",
	"rbc_disable_at_round_min",
	"rbc_best_red_field",
	"rbc_best_blue_field",
	"rbc_best_white_field",
	"rbc_buy_pass",
	"rbc_pass_cooldown",
	"field",
}

const function snapshot_versions(): ({ [string]: number }, number)
	const versions: { [string]: number } = {}
	for _, key in watched_configs do
		versions[key] = Config.GetVersion(key)
	end
	const profile_version = if Config.GetProfileVersion then Config.GetProfileVersion() else 0
	return versions, profile_version
end

const function versions_match(versions: { [string]: number }, profile_version: number): boolean
	if (if Config.GetProfileVersion then Config.GetProfileVersion() else 0) ~= profile_version then
		return false
	end
	for _, key in watched_configs do
		if Config.GetVersion(key) ~= versions[key] then
			return false
		end
	end
	return true
end

const function is_visible(obj: any, stop: any): boolean
	local cur = obj
	while cur and cur ~= stop do
		if cur.Visible == false then
			return false
		end
		cur = cur.Parent
	end
	return true
end

local nextCheck = 0
local busy = false
local warned = false
const function check()
	if session.profile ~= State.ActiveConfig then RBC.Reset(State.ActiveConfig) end
	if not ready() or not State.Console then return end
	const now = os.clock()
	if now < nextCheck or now - session.logged < 0.25 or now - session.opened < 0.35 then return end
	const data = Remotes.Cache() :: any
	if type(data) ~= "table" or type(data.RoboChallenges) ~= "table" then return end
	const active = get_active(data)
	const screen = Player.PlayerGui:FindFirstChild("ScreenGui")
	const prompt = screen and screen:FindFirstChild("RoboBearPrompt") :: GuiObject?
	RBC.Sync(active, now, if prompt then prompt.Visible else nil)
	if now - session.opened < 0.35 then return end
	local panel: GuiObject? = nil
	if session.options or session.phase == "EndScreen" then
		if not prompt or not is_visible(prompt, screen) then return end
		const name = if session.options then session.phase .. "Screen" else "EndScreen"
		panel = prompt:FindFirstChild(name, true) :: GuiObject?
		if not panel or not is_visible(panel, screen) then return end
	end

	const revision = session.revision
	const profile = State.ActiveConfig
	const context = State.Context
	const humanoid = State.Humanoid
	const versions, profile_version = snapshot_versions()
	const choice = observe(data, active, screen, server_time())
	if not ready() or revision ~= session.revision or profile ~= State.ActiveConfig
		or context ~= State.Context or humanoid ~= State.Humanoid then
		nextCheck = 0
		return
	end
	if not versions_match(versions, profile_version) then
		nextCheck = 0
		return
	end
	if not choice then
		nextCheck = now + 0.25
		return
	end
	if active ~= get_active(Remotes.Cache()) or (active and session.round > 0 and active.Round ~= session.round) then
		nextCheck = 0
		return
	end
	if screen ~= Player.PlayerGui:FindFirstChild("ScreenGui") then
		nextCheck = 0
		return
	end
	if session.options or session.phase == "EndScreen" then
		if not prompt or not panel or not screen then return end
		const name = if session.options then session.phase .. "Screen" else "EndScreen"
		if screen:FindFirstChild("RoboBearPrompt") ~= prompt or not is_visible(prompt, screen)
			or prompt:FindFirstChild(name, true) ~= panel or not is_visible(panel, screen) then return end
	end
	nextCheck = now + 0.25
	RBC.Publish(choice, now, State.Console.Log)
end

const function heartbeat()
	if busy or os.clock() < nextCheck then return end
	busy = true
	const ok, err = pcall(check)
	busy = false
	if not ok then
		nextCheck = os.clock() + 1
		if not warned and State.Console then
			State.Console.Warn("RBC observation paused", tostring(err))
			warned = true
		end
	else
		warned = false
	end
end

const function refresh()
	Listeners.Disconnect("RBCObserver")
	RBC.Reset(State.ActiveConfig)
	nextCheck = 0
	const enabled = cfg.rbc_enabled == true
	if Toggle(enabled, receive) then
		Listeners.Add("RBCObserver", Services.RunService.Heartbeat:Connect(heartbeat))
	elseif enabled and State.Console then
		State.Console.Warn("RBC signals unavailable. Toggle recommendations after the game finishes loading.")
	end
end

if Config.OnProfileChange then
	Config.OnProfileChange(function()
		RBC.Reset(State.ActiveConfig)
		nextCheck = 0
	end)
end

Config.Subscribe("rbc_enabled", refresh)
refresh()
return nil
