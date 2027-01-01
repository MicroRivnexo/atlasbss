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
local feed_revision = 0

const rj_skip_until: { [string]: number } = {}
const pending_rj_verify: {
	[string]: {
		Eggs: number,
		CellType: unknown,
	}?,
} = {}

const function find_active_quest(target_quest: any): any?
	if Quests.Refresh then
		Quests.Refresh(true)
	end
	for _, q in Quests.State.Priority do
		if
			q == target_quest
			or (q.Type == target_quest.Type and q.Title == target_quest.Title and q.Description == target_quest.Description)
		then
			return q
		end
	end
	return nil
end

const function is_quest_still_active(target_quest: any): boolean
	return find_active_quest(target_quest) ~= nil
end

const function get_feed_needed(quest: any): number
	const cur_s, goal_s = string.match(string.gsub(quest.Description, ",", ""), "(%d+)%s*/%s*(%d+)")
	const prog = quest.Progress
	const cur = (if prog and type(prog[2]) == "number" then prog[2] else nil) or tonumber(cur_s) or 0
	const goal = (if prog and type(prog[3]) == "number" then prog[3] else nil) or tonumber(goal_s) or quest.Amount or 0
	return goal - cur
end

const function get_rj_blocking_reason(settings: any): string?
	if type(settings) ~= "table" then
		return "player settings unavailable (refusing to modify RollTo* settings)"
	end

	const blocking: { string } = {}
	for _, key in { "RollToLegendary", "RollToMythic", "RollToMutation", "RollToGifted" } do
		if settings[key] == true then
			table.insert(blocking, key)
		end
	end
	for _, key in { "RollToBeeType", "RollToRarity", "RollToMutationType" } do
		const v = settings[key]
		if type(v) == "string" and string.find(v, "%S") ~= nil then
			table.insert(blocking, key)
		elseif type(v) == "table" and next(v) ~= nil then
			table.insert(blocking, key)
		end
	end

	if #blocking > 0 then
		return `disable {table.concat(blocking, ", ")} first`
	end
	return nil
end

const function is_rj_cell_pending(cell_key: string, eggs_count: number, cell_type: unknown): boolean
	const pending = pending_rj_verify[cell_key]
	if not pending then
		return false
	end
	-- Do NOT clear on profile change or receiving more Royal Jelly; require cell transformation or decreased RJ count
	if (cell_type ~= nil and cell_type ~= pending.CellType) or eggs_count < pending.Eggs then
		pending_rj_verify[cell_key] = nil
		return false
	end
	return true
end

const function has_any_pending_rj(honeycomb: any, eggs_count: number): boolean
	local any_pending = false
	for key, pending in table.clone(pending_rj_verify) do
		if not pending then
			continue
		end
		const col_k, row_k = string.match(key, "^([^,]+),([^,]+)$")
		const cell = if col_k and row_k and type(honeycomb) == "table" and type(honeycomb[col_k]) == "table"
			then honeycomb[col_k][row_k]
			else nil
		const cell_type = if type(cell) == "table" then cell.Type else nil
		if is_rj_cell_pending(key, eggs_count, cell_type) then
			any_pending = true
		end
	end
	return any_pending
end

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

const function is_rj_cell_allowed(cell: any, blacklist: { [string]: boolean? }): boolean
	if type(cell) ~= "table" or type(cell.Type) ~= "string" then
		return false
	end
	const bee_type = cell.Type
	return ALLOWED_RJ_BEES[bee_type] == true
		and not is_gifted(cell)
		and not blacklist[bee_type .. "Bee"]
		and not blacklist[bee_type]
end

const function get_autofarm_version(): number
	return if Config.GetVersion then Config.GetVersion("autofarm") else 0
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
			if is_rj_cell_allowed(cell, blacklist) then
				const col, row = parse_col_row(col_key, row_key)
				if col and row then
					return col, row, col_key, row_key
				end
			end
		end
	end

	return nil, nil, nil, nil
end

const function buy_treats(target_level: number, target_quest: any, start_profile: string, start_rev: number): boolean
	if os.clock() < buy_retry_at then
		return false
	end

	const data = Remotes.Cache() :: any
	const init_owned = tonumber(data.Eggs and data.Eggs.Treat) or 0
	const _, _, _, _, init_needed = find_level_cell(target_level)
	const init_amount = (init_needed or 0) - init_owned
	if init_amount <= 0 then
		return false
	end
	const honey = tonumber(data.Honey) or 0
	if honey < init_amount * TREAT_COST then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, `Auto Quest: Buying x{init_amount} Treats`)
	console.Log(`[Quest] Buying x{init_amount} Treats (cost: {init_amount * TREAT_COST} honey)`)

	if not Movement.Move(Shops.TreatShop, "Treat Shop") then
		buy_retry_at = os.clock() + 15
		console.Log(`[Quest] Treat purchase skipped: failed to reach Treat Shop`)
		return false
	end

	task.wait(0.25)
	if
		State.Context.Cancelled
		or not StateConfig.autofarm
		or not StateConfig.quest_enabled
		or not StateConfig.quest_level_bees
		or not StateConfig.quest_treats
		or State.Humanoid.Health <= 0
		or State.ActiveConfig ~= start_profile
		or feed_revision ~= start_rev
		or not is_quest_still_active(target_quest)
	then
		return false
	end

	const fresh_data = Remotes.Cache() :: any
	const before = tonumber(fresh_data.Eggs and fresh_data.Eggs.Treat) or 0
	const _, _, _, _, fresh_needed = find_level_cell(target_level)
	const amount = (fresh_needed or 0) - before
	if amount <= 0 then
		return false
	end
	if (tonumber(fresh_data.Honey) or 0) < amount * TREAT_COST then
		return false
	end
	const call_ok, ok = pcall(Remotes.Event.ItemPackageEvent, "Purchase", {
		Category = "Eggs",
		Type = "Treat",
		Amount = amount,
	})
	if not call_ok then
		buy_retry_at = os.clock() + BUY_RETRY_COOLDOWN
		console.Warn(`[Quest] Treat purchase ambiguous (cooldown 60s): {tostring(ok)}`)
		return false
	end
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

			const needed = get_feed_needed(quest)
			if needed <= 0 or (eggs[item] or 0) < needed then
				continue
			end

			const col, row, col_key, row_key = find_lowest_bond_cell()
			if not col or not row then
				continue
			end

			const start_profile = State.ActiveConfig
			const start_rev = feed_revision
			const start_af_ver = get_autofarm_version()
			if not move_to_hive() then
				return false
			end

			if
				State.Context.Cancelled
				or not StateConfig.autofarm
				or get_autofarm_version() ~= start_af_ver
				or not StateConfig.quest_enabled
				or not StateConfig.quest_feed_bees
				or State.Humanoid.Health <= 0
				or State.ActiveConfig ~= start_profile
				or feed_revision ~= start_rev
			then
				return false
			end

			const fresh_quest = find_active_quest(quest)
			if not fresh_quest then
				return false
			end

			const fresh_needed = get_feed_needed(fresh_quest)
			const fresh_eggs = Remotes.Cache().Eggs :: { [string]: number? }
			if fresh_needed <= 0 or type(fresh_eggs) ~= "table" or (fresh_eggs[item] or 0) < fresh_needed then
				continue
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Feeding x{fresh_needed} {item} to bee at {col_key},{row_key}`)
			console.Log(`[Quest] Feed: {fresh_quest.Title} | x{fresh_needed} {item} -> {col_key},{row_key} | {fresh_quest.Description}`)
			const new_count, ok, extra = Remotes.Event.ConstructHiveCellFromEgg(col, row, item, fresh_needed, false)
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

			const start_profile = State.ActiveConfig
			const start_rev = feed_revision
			const start_af_ver = get_autofarm_version()
			const owned = eggs.Treat or 0
			if owned < treats_needed then
				if not StateConfig.quest_treats then
					continue
				end
				if not buy_treats(target_level, quest, start_profile, start_rev) then
					continue
				end
			end

			if not move_to_hive() then
				return false
			end

			if
				State.Context.Cancelled
				or not StateConfig.autofarm
				or get_autofarm_version() ~= start_af_ver
				or not StateConfig.quest_enabled
				or not StateConfig.quest_level_bees
				or State.Humanoid.Health <= 0
				or State.ActiveConfig ~= start_profile
				or feed_revision ~= start_rev
			then
				return false
			end

			const fresh_quest = find_active_quest(quest)
			if not fresh_quest then
				return false
			end

			const fresh_col, fresh_row, fresh_col_key, fresh_row_key, fresh_treats_needed = find_level_cell(target_level)
			const fresh_eggs = Remotes.Cache().Eggs :: { [string]: number? }
			if
				not fresh_col
				or not fresh_row
				or not fresh_treats_needed
				or fresh_treats_needed <= 0
				or type(fresh_eggs) ~= "table"
				or (fresh_eggs.Treat or 0) < fresh_treats_needed
			then
				continue
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Feeding x{fresh_treats_needed} Treats to level bee at {fresh_col_key},{fresh_row_key}`)
			console.Log(`[Quest] Level: {fresh_quest.Title} | lvl {target_level}, x{fresh_treats_needed} Treats -> {fresh_col_key},{fresh_row_key}`)
			const new_count, ok, extra = Remotes.Event.ConstructHiveCellFromEgg(fresh_col, fresh_row, "Treat", fresh_treats_needed, false)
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

			const init_cache = Remotes.Cache() :: any
			const honeycomb_before = init_cache.Honeycomb
			const before_eggs = eggs.RoyalJelly or 0
			if has_any_pending_rj(honeycomb_before, before_eggs) then
				continue
			end

			const col, row, col_key, row_key = find_rj_cell()
			if not col or not row or not col_key or not row_key then
				continue
			end

			const cell_key = `{col_key},{row_key}`
			const cell_before = if type(honeycomb_before) == "table"
					and type(honeycomb_before[col_key]) == "table"
				then honeycomb_before[col_key][row_key]
				else nil
			const before_type = if type(cell_before) == "table" then cell_before.Type else nil

			const block_reason = get_rj_blocking_reason(init_cache.Settings)
			if block_reason then
				console.Log(`[Quest] RJ skipped: {block_reason}`)
				rj_skip_until[cell_key] = os.clock() + 30
				continue
			end

			const start_profile = State.ActiveConfig
			const start_rev = feed_revision
			const start_af_ver = get_autofarm_version()
			if not move_to_hive() then
				return false
			end

			if
				State.Context.Cancelled
				or not StateConfig.autofarm
				or get_autofarm_version() ~= start_af_ver
				or not StateConfig.quest_enabled
				or not StateConfig.quest_rj
				or State.Humanoid.Health <= 0
				or State.ActiveConfig ~= start_profile
				or feed_revision ~= start_rev
			then
				return false
			end

			const fresh_quest = find_active_quest(quest)
			if not fresh_quest then
				return false
			end

			const fresh_cache = Remotes.Cache() :: any
			const fresh_eggs = fresh_cache.Eggs
			const fresh_rj_count = if type(fresh_eggs) == "table" then (fresh_eggs.RoyalJelly or 0) else 0
			if fresh_rj_count < 1 then
				continue
			end

			const fresh_honeycomb = fresh_cache.Honeycomb
			if has_any_pending_rj(fresh_honeycomb, fresh_rj_count) then
				continue
			end

			const fresh_cell = if type(fresh_honeycomb) == "table"
					and type(fresh_honeycomb[col_key]) == "table"
				then fresh_honeycomb[col_key][row_key]
				else nil
			if not is_rj_cell_allowed(fresh_cell, StateConfig.quest_rj_bee_bl) then
				continue
			end
			if fresh_cell.Type ~= before_type then
				continue
			end

			const fresh_block_reason = get_rj_blocking_reason(fresh_cache.Settings)
			if fresh_block_reason then
				console.Log(`[Quest] RJ skipped after move: {fresh_block_reason}`)
				rj_skip_until[cell_key] = os.clock() + 30
				continue
			end

			last_action = os.clock()
			console.Status(true, `Auto Quest: Using Royal Jelly on bee at {cell_key}`)
			console.Log(`[Quest] RJ: {quest.Title} | RoyalJelly -> {cell_key} | {quest.Description}`)

			const call_ok, new_count, ok, extra =
				pcall(Remotes.Event.ConstructHiveCellFromEgg, col, row, "RoyalJelly", 1, false)
			if not call_ok then
				pending_rj_verify[cell_key] = {
					Eggs = fresh_rj_count,
					CellType = fresh_cell.Type,
				}
				console.Warn(`[Quest] RJ result ambiguous (locked until verified): {tostring(new_count)}`)
				return true
			end

			console.Log(`[Quest] RJ result: ok={tostring(ok)}, count={tostring(new_count)}, extra={tostring(extra)}`)
			if ok == true then
				task.wait(0.25)
				Quests.Reset()
			elseif ok == nil then
				pending_rj_verify[cell_key] = {
					Eggs = fresh_rj_count,
					CellType = fresh_cell.Type,
				}
				console.Warn(`[Quest] RJ result unknown (locked until verified): {cell_key}`)
			else
				rj_skip_until[cell_key] = os.clock() + 30
			end
			return true
		end
	end

	return true
end)

const function refresh()
	feed_revision += 1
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
