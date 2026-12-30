const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Player = require("@s/services").LocalPlayer
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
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

const function normalize_item(raw: string): string
	const mapped = PLURAL_MAP[raw]
	if mapped then
		return mapped
	end
	return (string.gsub(raw, "%s", ""))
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

	const col = tonumber(string.sub(best_col, 2))
	const row = tonumber(string.sub(best_row, 2))
	return col, row, best_col, best_row
end

Manager.Add("quest_feed", function()
	if not StateConfig.quest_enabled or not StateConfig.quest_feed_bees then
		Manager.EnabledTasks.quest_feed = nil
		return true
	end

	Quests.Refresh()
	const eggs = Remotes.Cache().Eggs :: { [string]: number? }
	const console = assert(State.Console)

	for _, quest in Quests.State.Priority do
		if quest.Type ~= "Feed" then
			continue
		end

		const raw_item = string.match(quest.Description, "Feed%s+%d*%s*([%a%s]-)%s+to")
		const cur_s, goal_s = string.match(quest.Description, "(%d+)%s*/%s*(%d+)")
		if not raw_item or not cur_s or not goal_s then
			continue
		end

		const item = normalize_item(raw_item)
		if not ALLOWED_ITEMS[item] then
			continue
		end

		const cur = tonumber(cur_s) or 0
		const goal = tonumber(goal_s) or 0
		const needed = goal - cur
		if needed <= 0 or (eggs[item] or 0) < needed then
			continue
		end

		const col, row, col_key, row_key = find_lowest_bond_cell()
		if not col or not row then
			continue
		end

		const spawn_pos = Player.SpawnPos.Value.Position
		if (State.Root.Position - spawn_pos).Magnitude > 9 then
			if not Movement.Move(spawn_pos, "Hive") then
				return false
			end
			task.wait(0.5)
		end

		console.Status(nil, `Auto Quest: Feeding x{needed} {item} to bee at {col_key},{row_key}`)
		const _new_count, ok = Remotes.Event.ConstructHiveCellFromEgg(col, row, item, needed, false)
		if ok then
			task.wait(0.25)
			Quests.Reset()
		end
		return true
	end

	return true
end)

const function refresh()
	const enabled = StateConfig.quest_enabled and StateConfig.quest_feed_bees
	Manager.Cancel("quest_feed", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("quest_enabled", refresh)
Config.OnChange("quest_feed_bees", refresh)
return nil
