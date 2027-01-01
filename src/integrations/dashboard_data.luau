-- Build new, explicit payloads. Never serialize the cache, config, or a Roblox Instance.
const Remotes = require("@s/remotes")
const Services = require("@s/services")
const Field = require("@s/movement/field")
const Planters = require("@s/features/planters")
const NECTARS = { "Comforting", "Motivating", "Satisfying", "Refreshing", "Invigorating" }
const DRIVES = { "Red Drive", "White Drive", "Blue Drive", "Glitched Drive" }
const TIERS = { "Cadet", "Hotshot", "Ace", "Master", "Grandmaster" }

const function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

const function badges(data: any)
	const source = Services.ReplicatedStorage.Badges
	const module = require(source)
	const list = {}
	const sets = Remotes.SecureCall(module.GetSets, source)
	for name in sets do
		const info = Remotes.SecureCall(module.GetSetData, source, name, data)
		if type(name) == "string" and info and finite(info.CurrentAmount) then
			table.insert(list, {
				name = name, tier = TIERS[info.LastTier or 0] or "Junior",
				value = math.floor(info.CurrentAmount),
				goal = if finite(info.GoalAmount) then info.GoalAmount else nil,
			})
		end
	end
	return if #list > 0 then list else nil
end

const function planters()
	const list = {}
	for _, planter in Remotes.GetPlanters() do
		if not planter.Active or planter.Collected or not planter.Pos or not finite(planter.GrowthPercent) then
			continue
		end
		const field = Field.Find(planter.Pos)
		const def = Remotes.PlanterTypes[planter.Type]
		if field and def then
			table.insert(list, {
				field = field, name = def.DisplayName,
				percent_complete = math.floor(math.clamp(planter.GrowthPercent, 0, 1) * 100),
			})
		end
	end
	return list
end

const function quest(data: any, active: any)
	const def: any = Remotes.QuestData[active.Name]
	if not def or def.Hidden or type(def.NPC) ~= "string" or type(def.Tasks) ~= "table" then return nil end
	if finite(def.Expiration) and def.Expiration <= workspace:GetServerTimeNow() then return nil end
	const progress = Remotes.QuestProgress(def.Tasks, data, active.StartValues, def.Name)
	if type(progress) ~= "table" then return nil end
	const nodes = {}
	for i, objective in ipairs(def.Tasks) do
		const p = progress[i]
		if type(p) == "table" and finite(p[1]) and finite(p[2]) and finite(p[3]) then
			table.insert(nodes, {
				index = i,
				description = if type(objective.Description) == "string" then objective.Description else objective.Type,
				completed = p[1] >= 1, progress = math.floor(p[2]), goal = math.floor(p[3]),
			})
		end
	end
	if #nodes == 0 then return nil end
	return {
		name = if type(def.DisplayName) == "string" then def.DisplayName else def.Name,
		giver = (def.NPC:gsub("%s*%d+$", "")), nodes = nodes,
		is_main_questline = not def.Repeatable, is_beesmas = def.Theme == "Xmas",
	}
end

const function Stats(data: any, id: string, honey: number, initial: number, elapsed: number)
	const payload: { [string]: any } = {
		roblox_account_id = id, honey = honey,
		honey_per_hour = if elapsed >= 1 then math.floor((honey - initial) * 3600 / elapsed) else 0,
		macro_uptime_seconds = math.floor(elapsed),
	}
	for _, name in NECTARS do
		const ok, hours = pcall(Planters.GetNectarHours, name)
		if ok and finite(hours) then
			payload["nectar_" .. string.lower(name) .. "_seconds"] = math.floor(math.clamp(hours, 0, 24) * 3600)
		end
	end
	const ok, planted = pcall(planters)
	if ok then payload.planter_states = planted end
	const gotBadges, badgeList = pcall(badges, data)
	if gotBadges then payload.badges = badgeList end
	if type(data.Quests) == "table" and type(data.Quests.Active) == "table" then
		const list = {}
		for _, active in data.Quests.Active do
			const success, item = pcall(quest, data, active)
			if success and item then table.insert(list, item) end
		end
		if #list > 0 or not next(data.Quests.Active) then payload.quests = { quests_list = list } end
	end
	const totals = data.Totals
	if type(totals) == "table" and type(totals.QuestPoolCounts) == "table" then
		const counts = {}
		for npc, count in totals.QuestPoolCounts do
			if type(npc) == "string" and npc ~= "Sticker-Seeker" and finite(count) then
				counts[(npc:gsub(" 2$", ""))] = count + (if npc == "Polar Bear" then 1 else 0)
			end
		end
		if finite(totals.DBQuests) then counts["Dapper Bear"] = totals.DBQuests end
		if next(counts) then payload.quests_completed = counts end
	end
	return payload
end

const function Inventory(data: any, id: string, initial: { [string]: number }?)
	if type(data.Eggs) ~= "table" then return nil end
	const items: { [string]: number } = {}
	for key, amount in data.Eggs do
		const def = Remotes.EggTypes[key]
		const name = def and def.DisplayName
		if type(name) ~= "string" or not finite(amount) or amount <= 0 then continue end
		const lower = string.lower(name)
		if lower:find("planter") or lower:find("token") or lower:find("beequip") or lower:find("quest tracker")
			or lower:find("the games") or lower:find("xmas") or lower:find("cheater flag") or lower:find("roblox")
			or lower:find("plastic egg") then continue end
		items[name] = amount
	end
	if not next(items) then return nil end
	const changes = {}
	if initial then
		for k, amount in items do
			if initial[k] ~= amount then changes[k] = amount - (initial[k] or 0) end
		end
		for k, amount in initial do
			if not items[k] then changes[k] = -amount end
		end
	end
	return { roblox_account_id = id, inventory = items, changes = if next(changes) then changes else nil }
end

const function Hive(data: any, id: string)
	if type(data.Honeycomb) ~= "table" then return nil end
	const drives = data.MiscInfo and data.MiscInfo.DBDrives
	const slots = {}
	for col, rows in data.Honeycomb do
		const x = tonumber((tostring(col):match("^[xX]?(%d+)$")))
		if not x or type(rows) ~= "table" then continue end
		for row, bee in rows do
			const y = tonumber((tostring(row):match("^[yY]?(%d+)$")))
			if not y or type(bee) ~= "table" or type(bee.Type) ~= "string" or not finite(bee.Lvl) then continue end
			local counts = nil
			if bee.Type == "Digital" and drives and type(drives.Counts) == "table" then
				counts = {}
				for i, name in DRIVES do
					const n = drives.Counts[i]
					if finite(n) then table.insert(counts, { name = name, count = math.clamp(n, 0, 500) }) end
				end
			end
			table.insert(slots, {
				x = x, y = y, bee_type = bee.Type .. " Bee", level = bee.Lvl,
				is_gifted = type(bee.Traits) == "table" and table.find(bee.Traits, "Gifted") ~= nil,
				drives = counts,
			})
		end
	end
	if #slots == 0 then return nil end
	return { roblox_account_id = id, slots = slots }
end

const function Stickers(data: any, id: string)
	const stack = data.Stickers and data.Stickers.Stack
	if not stack or type(stack.IDs) ~= "table" then return nil end
	const ids, stickers = {}, {}
	for _, value in stack.IDs do ids[tostring(value)] = true end
	for name, def in Remotes.StickerTypes do
		if type(name) == "string" and def.ID and type(def.CosmeticType) == "string" then
			table.insert(stickers, {
				name = name, stacked = ids[tostring(def.ID)] == true,
				category = if def.CosmeticType == "Sticker" then "Hive Stickers" else def.CosmeticType .. "s",
			})
		end
	end
	if #stickers == 0 then return nil end
	return { roblox_account_id = id, stickers = stickers }
end

return { Stats = Stats, Inventory = Inventory, Hive = Hive, Stickers = Stickers }
