const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Player = require("@s/services").LocalPlayer
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Shops = require("@s/movement/shops")
const Quests = require("@s/features/quests")

const ALLOWED_ITEMS: { read [string]: boolean } = {
	Treat = true,
	Strawberry = true,
	Blueberry = true,
	SunflowerSeed = true,
	Pineapple = true,
	Bitterberry = true,
	MoonCharm = true,
}

const PLURAL_MAP: { read [string]: string } = {
	Treats = "Treat",
	Strawberries = "Strawberry",
	Blueberries = "Blueberry",
	["Sunflower Seeds"] = "SunflowerSeed",
	SunflowerSeeds = "SunflowerSeed",
	Pineapples = "Pineapple",
	Bitterberries = "Bitterberry",
	["Moon Charms"] = "MoonCharm",
	MoonCharms = "MoonCharm",
}

const ALLOWED_RJ_BEES: { read [string]: boolean } = {
	Basic = true,
	Bomber = true,
	Brave = true,
	Bumble = true,
	Cool = true,
	Hasty = true,
	Looker = true,
	Rad = true,
	Rascal = true,
	Stubborn = true,
}

-- Exact bond-per-level thresholds from Bee Swarm Simulator (atlas v1.lua)
const BOND_TABLE: { number } = {
	10,
	50,
	250,
	1000,
	5000,
	20000,
	80000,
	350000,
	800000,
	2000000,
	4000000,
	8000000,
	15000000,
	30000000,
	150000000,
	600000000,
	2.5e9,
	1e10,
	2.5e10,
	5e11,
	5e12,
	1e14,
	1e15,
	1e16,
}

const TREAT_COST = 10000
const ACTION_COOLDOWN = 3
const BUY_RETRY_COOLDOWN = 60

local last_action = 0
local buy_retry_at = 0

const rj_skip_until: { [string]: number } = {}

const function normalize_item(raw: string): string
	local cleaned = string.gsub(raw, "^%s*[Aa]ny%s+", "")
	cleaned = string.gsub(cleaned, "^%s+", "")
	cleaned = string.gsub(cleaned, "%s+$", "")
	const mapped = PLURAL_MAP[cleaned]
	if mapped then
		return mapped
	end
	return (string.gsub(cleaned, "%s", ""))
end

const function parse_col_row(col_key: string, row_key: string): (number?, number?)
	return tonumber(string.sub(col_key, 2)), tonumber(string.sub(row_key, 2))
end

const function is_gifted(cell: any): boolean
	const traits = cell.Traits
	if type(traits) ~= "table" then
		return false
	end
	for _, trait in traits do
		if trait == "Gifted" then
			return true
		end
	end
	return false
end

const function move_to_hive(): boolean
	const spawn_pos = Player.SpawnPos.Value.Position
	if (State.Root.Position - spawn_pos).Magnitude > 9 then
		if not Movement.Move(spawn_pos, "Hive") then
			return false
		end
		task.wait(0.5)
	end
	return true
end

const function find_lowest_bond_cell(): (number?, number?, string?, string?)
	const honeycomb = (Remotes.Cache() :: any).Honeycomb
	if type(honeycomb) ~= "table" then
		return nil, nil, nil, nil
	end

	local best_col: string?
	local best_row: string?
	local best_bond = math.huge

	for col_key, rows in honeycomb do
		if type(rows) ~= "table" then
			continue
		end
		for row_key, cell in rows do
			if type(cell) == "table" and type(cell.Bond) == "number" and cell.Bond < best_bond then
				best_col = col_key
				best_row = row_key
				best_bond = cell.Bond
			end
		end
	end

	if not best_col or not best_row then
		return nil, nil, nil, nil
	end

	const col, row = parse_col_row(best_col, best_row)
	return col, row, best_col, best_row
end

const function find_level_cell(target_level: number): (number?, number?, string?, string?, number?)
	const honeycomb = (Remotes.Cache() :: any).Honeycomb
	if type(honeycomb) ~= "table" then
		return nil, nil, nil, nil, nil
	end

	local lvl = target_level
	while lvl > 0 do
		local best_col: string?
		local best_row: string?
		local best_needed: number?

		for col_key, rows in honeycomb do
			if type(rows) ~= "table" then
				continue
			end
			for row_key, cell in rows do
				if type(cell) ~= "table" or type(cell.Lvl) ~= "number" or type(cell.Bond) ~= "number" then
					continue
				end
				const req = BOND_TABLE[cell.Lvl]
				if not req or cell.Lvl + 1 ~= lvl then
					continue
				end
				const needed = req - cell.Bond
				if needed > 0 and (not best_needed or needed < best_needed) then
					best_col = col_key
					best_row = row_key
					best_needed = needed
				end
			end
		end

		if best_col and best_row and best_needed then
			const col, row = parse_col_row(best_col, best_row)
			if col and row then
				return col, row, best_col, best_row, math.ceil(best_needed / 10)
			end
		end

		lvl -= 1
	end

	return nil, nil, nil, nil, nil
end

const function find_rj_cell(): (number?, number?, string?, string?)
	const honeycomb = (Remotes.Cache() :: any).Honeycomb
	if type(honeycomb) ~= "table" then
		return nil, nil, nil, nil
	end

	const blacklist = StateConfig.quest_rj_bee_bl
	const now = os.clock()
	for col_key, rows in honeycomb do
		if type(rows) ~= "table" then
			continue
		end
		for row_key, cell in rows do
			if type(cell) ~= "table" or type(cell.Type) ~= "string" then
				continue
			end
			const cell_id = `{col_key},{row_key}`
			const skip_at = rj_skip_until[cell_id]
			if skip_at and now < skip_at then
				continue
			end
			const bee_type = cell.Type
			if
				ALLOWED_RJ_BEES[bee_type]
				and not is_gifted(cell)
				and not blacklist[bee_type .. "Bee"]
				and not blacklist[bee_type]
			then
				const col, row = parse_col_row(col_key, row_key)
				if col and row then
					return col, row, col_key, row_key
				end
			end
		end
	end

	return nil, nil, nil, nil
end

const function buy_treats(amount: number): boolean
	if amount <= 0 or os.clock() < buy_retry_at then
		return false
	end

	const data = Remotes.Cache() :: any
	const honey = tonumber(data.Honey) or 0
	if honey < amount * TREAT_COST then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, `Auto Quest: Buying x{amount} Treats`)
	console.Log(`[Quest] Buying x{amount} Treats (cost: {amount * TREAT_COST} honey)`)

	if not Movement.Move(Shops.TreatShop, "Treat Shop") then
		buy_retry_at = os.clock() + 15
		console.Log(`[Quest] Treat purchase skipped: failed to reach Treat Shop`)
		return false
	end

	const before = tonumber((Remotes.Cache().Eggs :: { [string]: number? }).Treat) or 0
	task.wait(0.25)
	const ok = Remotes.Event.ItemPackageEvent("Purchase", {
		Category = "Eggs",
		Type = "Treat",
		Amount = amount,
	})
	task.wait(0.3)

	const after = tonumber((Remotes.Cache().Eggs :: { [string]: number? }).Treat) or 0
	if ok and after > before then
		buy_retry_at = 0
		console.Log(`[Quest] Bought Treats: {before} -> {after}`)
		return true
	end

	buy_retry_at = os.clock() + BUY_RETRY_COOLDOWN
	console.Log(`[Quest] Treat purchase failed (ok={tostring(ok)}, {before} -> {after}); retry in 60s`)
	return false
end

const function any_enabled(): boolean
	return StateConfig.quest_enabled
		and (StateConfig.quest_feed_bees or StateConfig.quest_level_bees or StateConfig.quest_rj)
end

Manager.Add("quest_feed", function()
	if not any_enabled() then
		Manager.EnabledTasks.quest_feed = nil
		return true
	end

	if os.clock() - last_action < ACTION_COOLDOWN then
		return true
	end

	Quests.Refresh()
	const eggs = Remotes.Cache().Eggs :: { [string]: number? }
	const console = assert(State.Console)

	for _, quest in Quests.State.Priority do
		if quest.Type == "Feed" and StateConfig.quest_feed_bees then
			const raw_item = string.match(quest.Description, "Feed%s+%d*%s*([%a%s]-)%s+to")
			if not raw_item then
				console.Log(`[Quest] Feed skipped (unmatched text): {quest.Description}`)
				continue
			end

			const item = normalize_item(raw_item)
			if not ALLOWED_ITEMS[item] then
				console.Log(`[Quest] Feed skipped (item not allowed: {item}): {quest.Description}`)
				continue
			end

			const cur_s, goal_s = string.match(string.gsub(quest.Description, ",", ""), "(%d+)%s*/%s*(%d+)")
			const prog = quest.Progress
			const cur = (if prog and type(prog[2]) == "number" then prog[2] else nil) or tonumber(cur_s) or 0
			const goal = (if prog and type(prog[3]) == "number" then prog[3] else nil) or tonumber(goal_s) or quest.Amount or 0
			const needed = goal - cur
			if needed <= 0 or (eggs[item] or 0) < needed then
				continue
			end

			const col, row, col_key, row_key = find_lowest_bond_cell()
			if not col or not row then
				continue
			end

			if not move_to_hive() then
				return false
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Feeding x{needed} {item} to bee at {col_key},{row_key}`)
			console.Log(`[Quest] Feed: {quest.Title} | x{needed} {item} -> {col_key},{row_key} | {quest.Description}`)
			const new_count, ok, extra = Remotes.Event.ConstructHiveCellFromEgg(col, row, item, needed, false)
			console.Log(`[Quest] Feed result: ok={tostring(ok)}, count={tostring(new_count)}, extra={tostring(extra)}`)
			if ok then
				task.wait(0.25)
				Quests.Reset()
			end
			return true
		elseif quest.Type == "Level" and StateConfig.quest_level_bees then
			const target_level = quest.Amount or tonumber(string.match(quest.Description, "Level%s+(%d+)"))
			if not target_level then
				continue
			end

			const col, row, col_key, row_key, treats_needed = find_level_cell(target_level)
			if not col or not row or not treats_needed or treats_needed <= 0 then
				continue
			end

			const owned = eggs.Treat or 0
			if owned < treats_needed then
				if not StateConfig.quest_treats then
					continue
				end
				const missing = treats_needed - owned
				if not buy_treats(missing) then
					continue
				end
			end

			if not move_to_hive() then
				return false
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Feeding x{treats_needed} Treats to level bee at {col_key},{row_key}`)
			console.Log(`[Quest] Level: {quest.Title} | lvl {target_level}, x{treats_needed} Treats -> {col_key},{row_key}`)
			const new_count, ok, extra = Remotes.Event.ConstructHiveCellFromEgg(col, row, "Treat", treats_needed, false)
			console.Log(`[Quest] Level result: ok={tostring(ok)}, count={tostring(new_count)}, extra={tostring(extra)}`)
			if ok then
				task.wait(0.25)
				Quests.Reset()
			end
			return true
		elseif quest.Type == "RJ" and StateConfig.quest_rj then
			if (eggs.RoyalJelly or 0) < 1 then
				continue
			end

			const col, row, col_key, row_key = find_rj_cell()
			if not col or not row then
				continue
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Using Royal Jelly on bee at {col_key},{row_key}`)
			console.Log(`[Quest] RJ: {quest.Title} | RoyalJelly -> {col_key},{row_key} | {quest.Description}`)
			Remotes.Event.PlayerSettingsEvent("RollToLegendary", false)
			Remotes.Event.PlayerSettingsEvent("RollToMythic", false)
			Remotes.Event.PlayerSettingsEvent("RollToMutation", false)
			Remotes.Event.PlayerSettingsEvent("RollToGifted", false)

			if not move_to_hive() then
				return false
			end

			const new_count, ok, extra = Remotes.Event.ConstructHiveCellFromEgg(col, row, "RoyalJelly", 1, false)
			console.Log(`[Quest] RJ result: ok={tostring(ok)}, count={tostring(new_count)}, extra={tostring(extra)}`)
			if ok then
				task.wait(0.25)
				Quests.Reset()
			else
				rj_skip_until[`{col_key},{row_key}`] = os.clock() + 30
			end
			return true
		end
	end

	return true
end)

const function refresh()
	last_action = 0
	buy_retry_at = 0
	Quests.Reset()
	Manager.Cancel("quest_feed", any_enabled(), State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("quest_enabled", refresh)
Config.OnChange("quest_feed_bees", refresh)
Config.OnChange("quest_level_bees", refresh)
Config.OnChange("quest_treats", refresh)
Config.OnChange("quest_rj", refresh)
Config.OnChange("quest_rj_bee_bl", refresh)
return nil
