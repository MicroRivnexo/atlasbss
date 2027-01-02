const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const Players = Services.Players
const Player = Services.LocalPlayer
const Storage = Services.ReplicatedStorage

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Shops = require("@s/movement/shops")
const Quests = require("@s/features/quests")
const WindShrine = require("@s/features/wind_shrine")
const Field = require("@s/movement/field")

const RETRY_COOLDOWN = 20
const SHARE_COOLDOWN = 30
const ITEM_COOLDOWN = 15

local next_check = 0
local last_share = 0
local last_item = 0

-- Never auto-consume rare/irreversible items for generic "Use Items" quests.
const PROTECTED_ITEMS: { [string]: boolean } = {
	StarTreat = true,
	AtomicTreat = true,
	MythicEgg = true,
	DiamondEgg = true,
	GoldEgg = true,
	SilverEgg = true,
	StarEgg = true,
	GiftedSilverEgg = true,
	GiftedGoldEgg = true,
	GiftedDiamondEgg = true,
	GiftedMythicEgg = true,
	Turpentine = true,
	SuperSmoothie = true,
	SwirledWax = true,
	CausticWax = true,
	DebugWax = true,
	SoftWax = true,
	HardWax = true,
	FestiveBean = true,
	NightBell = true,
	LoadedDice = true,
	PurplePotion = true,
	Glitter = true,
	Translator = true,
}

const DEFAULT_RECIPES = { "Gumdrops", "MoonCharm", "RedExtract", "BlueExtract", "Glue", "Enzymes", "Oil" }

const function remaining_count(quest: Quests.QuestData): number
	const prog = quest.Progress
	if type(prog) == "table" and type(prog[2]) == "number" and type(prog[3]) == "number" then
		return math.max(1, math.ceil(prog[3] - prog[2]))
	end
	return math.max(1, quest.Amount or 1)
end

const function has_nearby_player(max_dist: number): boolean
	const root = State.Root
	if not root then
		return false
	end
	for _, other in Players:GetPlayers() do
		if other == Player then
			continue
		end
		const char = other.Character
		const hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") and (hrp.Position - root.Position).Magnitude <= max_dist then
			return true
		end
	end
	return false
end

const function do_donate(quest: Quests.QuestData, data: any): boolean
	if not StateConfig.quest_windshrine then
		return false
	end
	if WindShrine.GetCooldown(data) > 0 then
		return false
	end
	const shrine = workspace:FindFirstChild("NPCs") and workspace.NPCs:FindFirstChild("Wind Shrine")
	const platform = if shrine then shrine:FindFirstChild("Platform") else nil
	if not shrine or not platform or not platform:IsA("BasePart") then
		return false
	end

	local item: string? = nil
	if quest.Item then
		const def = Remotes.EggTypes[quest.Item]
		if def and def.DonatableToWindShrine and not PROTECTED_ITEMS[quest.Item] and type(data.Eggs) == "table" and (data.Eggs[quest.Item] or 0) >= 1 then
			item = quest.Item
		end
	else
		const configured = WindShrine.FindItem()
		const amount = math.max(1, math.floor(StateConfig.windshrine_amount or 1))
		if configured and not PROTECTED_ITEMS[configured] and type(data.Eggs) == "table" and (data.Eggs[configured] or 0) >= amount then
			item = configured
		end
	end

	if not item then
		return false
	end

	const console = assert(State.Console)
	const amount = if quest.Item then 1 else math.max(1, math.floor(StateConfig.windshrine_amount or 1))
	console.Status(nil, `Quest: Donating {amount} {item} to Wind Shrine`)
	if not Movement.Move(platform.Position, "Wind Shrine", nil, true) then
		return false
	end
	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.quest_windshrine then
		return false
	end
	Remotes.Event.WindShrineDonation(item, amount)
	Remotes.Event.WindShrineTrigger()
	return true
end

const function max_affordable_recipe(recipe_def: any, data: any): number
	if type(recipe_def) ~= "table" or type(data.Eggs) ~= "table" then
		return 0
	end
	if recipe_def.Requirements and not Remotes.StatTools.CheckReqs(data, recipe_def.Requirements) then
		return 0
	end
	local max_count = math.huge
	if type(recipe_def.Ingredients) ~= "table" then
		return 0
	end
	for _, ing in recipe_def.Ingredients do
		if ing.Category ~= "Eggs" or type(ing.Type) ~= "string" or type(ing.Amount) ~= "number" or ing.Amount <= 0 then
			return 0
		end
		const have = data.Eggs[ing.Type] or 0
		max_count = math.min(max_count, math.floor(have / ing.Amount))
	end
	return if max_count < math.huge then max_count else 0
end

const function do_craft(quest: Quests.QuestData, data: any): boolean
	if not StateConfig.quest_craft or data.BlenderState ~= nil then
		return false
	end
	const mod = Storage:FindFirstChild("BlenderRecipes")
	if not mod then
		return false
	end
	const ok_mod, recipes_mod = pcall(require, mod)
	if not ok_mod or type(recipes_mod) ~= "table" or type(recipes_mod.Get) ~= "function" then
		return false
	end

	const need = math.min(remaining_count(quest), 50)
	const candidates: { string } = if quest.Recipe then { quest.Recipe } else DEFAULT_RECIPES
	local chosen_recipe: string? = nil
	local chosen_count = 0

	for _, name in candidates do
		const ok_r, def = pcall(Remotes.SecureCall, recipes_mod.Get, mod, name)
		if not ok_r or not def then
			continue
		end
		const avail = max_affordable_recipe(def, data)
		if avail >= 1 then
			chosen_recipe = name
			chosen_count = math.min(need, avail)
			break
		end
	end

	if not chosen_recipe or chosen_count < 1 then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, `Quest: Crafting {chosen_count}x {chosen_recipe}`)
	if not Movement.Move(Shops.BadgeBearersGuild, "Blender", nil, true) then
		return false
	end
	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.quest_craft then
		return false
	end

	const ok, res = pcall(Remotes.Event.BlenderCommand, "PlaceOrder", {
		Recipe = chosen_recipe,
		Count = chosen_count,
	})
	if ok and res then
		data.BlenderState = res
		console.Log(`Quest: Placed blender order for {chosen_count}x {chosen_recipe}`)
		return true
	end
	console.Warn(`Quest: Failed to place blender order for {chosen_recipe}`)
	return false
end

const function do_share_beans(data: any): boolean
	if not StateConfig.quest_share_beans or os.clock() - last_share < SHARE_COOLDOWN then
		return false
	end
	if type(data.Eggs) ~= "table" or (data.Eggs.JellyBeans or 0) <= 0 then
		return false
	end
	const field = State.FieldName or StateConfig.field
	if not field or not has_nearby_player(90) then
		return false
	end
	if Field.Find(State.Root.Position) ~= field then
		Field.Set(field, true, true)
		return false
	end
	const now = workspace:GetServerTimeNow()
	const times = data.PlayerActiveTimes
	if type(times) == "table" and type(times["Jelly Beans"]) == "number" and now - times["Jelly Beans"] < 15 then
		return false
	end
	const console = assert(State.Console)
	console.Log("Quest: Sharing Jelly Beans")
	Remotes.Event.PlayerActivesCommand({ Name = "Jelly Beans" })
	if type(times) == "table" then
		times["Jelly Beans"] = now
	end
	last_share = os.clock()
	return true
end

const function do_use_item(quest: Quests.QuestData, data: any): boolean
	if not StateConfig.quest_items or os.clock() - last_item < ITEM_COOLDOWN then
		return false
	end
	const item = quest.Item
	if not item or PROTECTED_ITEMS[item] then
		return false
	end
	const def = Remotes.EggTypes[item]
	if not def or not def.Usable then
		return false
	end
	if item == "Snowflake" and Remotes.IsBeesmas == false then
		return false
	end
	if type(data.Eggs) ~= "table" or (data.Eggs[item] or 0) <= 0 then
		return false
	end
	const now = workspace:GetServerTimeNow()
	const times = data.PlayerActiveTimes
	const cd = if type(def.UseCooldown) == "number" then def.UseCooldown else 3
	if type(times) == "table" and type(times[item]) == "number" and now - times[item] < cd + 0.5 then
		return false
	end
	const active_name = if type(def.DisplayName) == "string" then def.DisplayName else item
	const console = assert(State.Console)
	console.Log(`Quest: Using item {active_name}`)
	Remotes.Event.PlayerActivesCommand({ Name = active_name })
	if type(times) == "table" then
		times[active_name] = now
	end
	last_item = os.clock()
	return true
end

Manager.Add("quest_actions", function()
	if
		not StateConfig.autofarm
		or not StateConfig.quest_enabled
		or not (StateConfig.quest_windshrine or StateConfig.quest_craft or StateConfig.quest_share_beans or StateConfig.quest_items)
	then
		Manager.EnabledTasks.quest_actions = nil
		return true
	end

	if os.clock() < next_check then
		return true
	end

	Quests.Refresh()
	const data = Remotes.Cache()
	if type(data) ~= "table" then
		next_check = os.clock() + RETRY_COOLDOWN
		return true
	end

	local acted = false
	for _, quest in Quests.State.Priority do
		if Context.Cancelled then
			return false
		end
		if quest.Type == "Donate" then
			acted = do_donate(quest, data)
		elseif quest.Type == "Craft" then
			acted = do_craft(quest, data)
		elseif quest.Type == "Share" then
			acted = do_share_beans(data)
		elseif quest.Type == "Items" then
			acted = do_use_item(quest, data)
		end
		if acted then
			break
		end
	end

	next_check = os.clock() + (if acted then 3 else RETRY_COOLDOWN)
	return not Context.Cancelled
end, nil, { "Passive" })

const function refresh()
	next_check = 0
	const enabled = StateConfig.autofarm
		and StateConfig.quest_enabled
		and (StateConfig.quest_windshrine or StateConfig.quest_craft or StateConfig.quest_share_beans or StateConfig.quest_items)
	Manager.Cancel("quest_actions", enabled, State.Task1, "Cancelled", true)
end

refresh()
for _, key in { "autofarm", "quest_enabled", "quest_windshrine", "quest_craft", "quest_share_beans", "quest_items" } do
	Config.OnChange(key, refresh)
end
return nil
