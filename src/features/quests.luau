const Types = require("@s/types")
const Config = require("@s/core/config")
const StateConfig = Config.State
const FieldNames = require("@s/movement/field").FieldNames
const Items = require("@s/listeners/state").Items

const SecureCall = require("@s/remotes/secure_call")
const ReplicatedStorage = require("@s/services").ReplicatedStorage

const Remotes = require("@s/remotes")
const Cache = Remotes.Cache

export type QuestData = {
	Title: string,
	Description: string,
	Theme: string?,

	Type: string,
	Progress: { number }?,
	Amount: number?,
	NPC: string?,
	Field: string?,
	Color: string?,
	Type2: string?,
	Tool: string?,
	MonsterType: string?,
	Toy: string?,
	Planter: string?,
	Item: string?,
	Recipe: string?,
	NectarType: string?,
}

export type StateQuests = {
	TokenGoals: { [string]: boolean },
	List: { QuestData },
	Priority: { QuestData },
	Planters: { QuestData },
	Puffshrooms: { QuestData },

	Current: QuestData?,
	Tasks: {
		DupedTokens: boolean?,
		Petals: boolean?,
		Blooms: boolean?,
	},
}

const REFRESH_INTERVAL = 0.25
local last_refresh = -math.huge

const StateQuests: StateQuests = {
	TokenGoals = {},
	List = {},
	Priority = {},
	Planters = {},
	Puffshrooms = {},
	Tasks = {},
}

const function npc_enabled(npc: string, repeatable: boolean)
	return npc == "Black Bear" and not repeatable and StateConfig.quest_blackbear
		or npc == "Mother Bear" and StateConfig.quest_motherbear
		or npc == "Panda Bear" and StateConfig.quest_pandabear
		or npc == "Science Bear" and StateConfig.quest_sciencebear
		or npc == "Dapper Bear" and StateConfig.quest_dapperbear
		or npc == "Onett" and StateConfig.quest_onett
		or npc == "Spirit Bear" and StateConfig.quest_spiritbear
		or npc == "Black Bear" and repeatable and StateConfig.quest_blackbear2
		or npc == "Brown Bear" and StateConfig.quest_brownbear
		or npc == "Bucko Bee" and StateConfig.quest_buckobee
		or npc == "Riley Bee" and StateConfig.quest_rileybee
		or npc == "Honey Bee" and StateConfig.quest_honeybee
		or npc == "Polar Bear" and StateConfig.quest_polarbear
		--or npc == "Stick Bug" and StateConfig.quest_stickbug
		or string.find(npc, "Gummy Bear", 1, true) and StateConfig.quest_gummybear
		or string.find(npc, "Bee Bear", 1, true) and StateConfig.quest_beebear
end

const function get_quest_type(task_info: Types.QuestTask): string?
	if task_info.Type == "Collect Pollen" then
		if task_info.Zone == "Ant Field" then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_pollen then "Farm" else nil
		end
	elseif task_info.Type == "Collect Goo" then
		if task_info.Zone == "Ant Field" then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_goo then "Goo" else nil
		end
	elseif task_info.Type == "Defeat Monsters" then
		if type(task_info.MonsterType) ~= "string" then return nil end
		if string.find(task_info.MonsterType, "Ant", 1, true) then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_mobs then "Mob" else nil
		end
	elseif task_info.Type == "Collect Tokens" then
		if StateConfig.quest_duped_tokens and task_info.Tag == "Duped Ability" then
			return "Duped"
		elseif StateConfig.quest_rage_tokens and task_info.Tag == "Rage" then
			return "Rage"
		elseif StateConfig.quest_planters and type(task_info.Tag) == "string" and string.find(task_info.Tag, "Planter", 1, true) then
			return "Planter Tokens"
		elseif task_info.Tag == "Snowflake" or task_info.Tag == "Snowflakes" then
			return if StateConfig.quest_pollen then "Snowflake" else nil
		elseif task_info.Zone and FieldNames[task_info.Zone] then
			return if StateConfig.quest_pollen then "Tokens" else nil
		elseif type(task_info.Tag) == "string" then
			const zone = string.gsub(task_info.Tag, "^In%s+", "")
			if FieldNames[zone] then
				return if StateConfig.quest_pollen then "Tokens" else nil
			end
		end
	elseif task_info.Type == "Use Toy" then
		return if StateConfig.quest_toys then "Toy" else nil
	elseif task_info.Type == "Match Pairs" then
		return if StateConfig.quest_memory_match then "Match" else nil
	elseif task_info.Type == "Donate To Wind Shrine" then
		return if StateConfig.quest_windshrine then "Donate" else nil
	elseif task_info.Type == "Craft Ingredients" then
		return if StateConfig.quest_craft then "Craft" else nil
	elseif task_info.Type == "Share Jelly Beans" then
		return if StateConfig.quest_share_beans then "Share" else nil
	elseif task_info.Type == "Defeat Puffshrooms" then
		return if StateConfig.quest_puffs then "Puffshrooms" else nil
	elseif task_info.Type == "Have Total" then
		const tag = task_info.Tag
		if StateConfig.quest_petals and type(tag) == "table" and tag[1] == "Petals" then
			return "Petals"
		end
	elseif task_info.Type == "Use Items" then
		if task_info.Item == "RoyalJelly" then
			return if StateConfig.quest_rj then "RJ" else nil
		else
			return if StateConfig.quest_items then "Items" else nil
		end
	elseif task_info.Type == "Deliver Presents" or task_info.Type == "Give Presents" then
		return if StateConfig.quest_presents then "Present" else nil
	elseif task_info.Type == "Feed Treats" then
		return if StateConfig.quest_feed_bees then "Feed" else nil
	elseif task_info.Type == "Have Bees" then
		return if StateConfig.quest_level_bees and task_info.Level then "Level" else nil
	elseif task_info.Type == "Collect Items" then
		if task_info.Item == "Snowflake" then
			return if StateConfig.quest_pollen then "Snowflake" else nil
		end
		return if StateConfig.quest_planters and task_info.Source == "Planter" then "Planter Items" else nil
	elseif task_info.Type == "Collect Nectar" then
		return if StateConfig.quest_planters and task_info.NectarType then "Planter Nectar" else nil
	end

	return nil
end

const function is_current(quest: QuestData): boolean
	-- Generic pollen progresses on any field, so it should never lock the route.
	if quest.Type == "Farm" and not quest.Type2 then return false end
	const current = StateQuests.Current
	return current ~= nil and quest.Title == current.Title and quest.Description == current.Description
		and quest.NPC == current.NPC and quest.Type == current.Type
		and quest.Field == current.Field and quest.Color == current.Color
end

const function get_score(quest: QuestData): number
	local score = 0

	if quest.Type == "Duped" then
		score += 20
	elseif quest.Type2 == "Field" then
		score += 2
	elseif quest.Type2 == "Color" then
		score += 1
	end

	if quest.Type == "Goo" then
		score += 5
	end

	if StateConfig.quest_xmas_prio and quest.Theme == "Xmas" then
		score += 10
	end

	return score
end

const function get_bear_priority(npc: string?): number
	if not npc then
		return 1
	end

	local name = npc
	if string.find(npc, "Gummy Bear", 1, true) then
		name = "Gummy Bear"
	elseif string.find(npc, "Bee Bear", 1, true) then
		name = "Bee Bear"
	end

	const key = "quest_bear_prio_" .. string.lower((string.gsub(name, "%s+", "_")))
	const val = Config.Values[key]
	return if type(val) == "number" then val else 1
end

const function compare(a: QuestData, b: QuestData): boolean
	--finish the current quest first
	const current_a, current_b = is_current(a), is_current(b)
	if current_a ~= current_b then
		return current_a
	end

	if StateConfig.quest_bear_priority then
		const bp_a, bp_b = get_bear_priority(a.NPC), get_bear_priority(b.NPC)
		if bp_a ~= bp_b then
			return bp_a > bp_b
		end
	end

	const score_a, score_b = get_score(a), get_score(b)
	if score_a ~= score_b then
		return score_a > score_b
	end

	return (a.Amount or math.huge) < (b.Amount or math.huge)
end

const function Refresh(force: boolean?)
	if not force and os.clock() - last_refresh < REFRESH_INTERVAL then
		return
	end

	const data = Cache()
	const list, priority = StateQuests.List, StateQuests.Priority
	const planters, puffshrooms = StateQuests.Planters, StateQuests.Puffshrooms

	table.clear(list)
	table.clear(priority)
	table.clear(planters)
	table.clear(puffshrooms)
	table.clear(StateQuests.TokenGoals)

	if not data or not data.Quests or type(data.Quests.Active) ~= "table" then return end
	for _, v in data.Quests.Active do
		if type(v) ~= "table" or type(v.Name) ~= "string" then continue end
		const quest_data = Remotes.QuestData[v.Name]

		if
			quest_data
			and type(quest_data.NPC) == "string"
			and not quest_data.Hidden
			and (StateConfig.quest_xmas and quest_data.Theme == "Xmas" or quest_data.Theme ~= "Xmas")
			and npc_enabled(quest_data.NPC, quest_data.Repeatable)
		then
			local tasks = quest_data.Tasks
			if type(tasks) == "function" then
				const ok, resolved = pcall(SecureCall, tasks, ReplicatedStorage.Quests, data)
				if not ok then continue end
				tasks = resolved
			end

			if type(tasks) == "table" then
				const ok, progress = pcall(Remotes.QuestProgress, tasks, data, v.StartValues)
				if not ok or type(progress) ~= "table" then continue end
				for i, task_prog in progress do
					if type(task_prog) ~= "table" or type(task_prog[1]) ~= "number"
						or not (task_prog[1] >= 0 and task_prog[1] < 1) then
						continue
					end

					const task_info = tasks[i]
					if type(task_info) ~= "table" then continue end
					if StateConfig.quest_pollen and task_info.Type == "Collect Tokens"
						and (task_info.Tag == "Honey" or task_info.Tag == "Treat") and not task_info.Zone then
						StateQuests.TokenGoals[task_info.Tag] = true
						continue
					end
					const quest_type = get_quest_type(task_info)

					if not quest_type then
						continue
					end

					local description = task_info.Description or task_info.Desc
					if type(description) == "function" then
						const success, text = pcall(SecureCall, description, ReplicatedStorage.Gui.QuestMenu.QuestMenuData, data)
						description = if success then text else nil
					end
					if type(description) ~= "string" then
						description = task_info.Type
					end

					local display_name = quest_data.DisplayName
					if display_name then
						if type(display_name) == "function" then
							const success, title = pcall(SecureCall, display_name, ReplicatedStorage.Gui.QuestMenu.QuestMenuData, data)
							display_name = if success then title else quest_data.Name
						end
						if type(display_name) ~= "string" then
							continue
						end
					end

					const quest: QuestData = {
						Type = quest_type,
						Title = display_name or quest_data.Name,
						Description = description,
						Theme = quest_data.Theme,
					}

					if quest_type == "Farm" or quest_type == "Goo" then
						if StateConfig.quest_tools and task_info.Tag then
							const collector = Remotes.Collectors[task_info.Tag]
							if not collector or collector.Restricted then
								continue
							end

							quest.Type = "Tool"
							quest.Tool = task_info.Tag
							table.insert(priority, quest)
							continue
						end

						const is_zone = task_info.Zone and FieldNames[task_info.Zone] ~= nil
						const color = task_info.Color

						if task_info.Zone and not is_zone then
							continue
						end
						if not is_zone and (not color or color == "Any") and (task_info.Tag or task_info.Tags or not FieldNames[StateConfig.field]) then
							continue
						end

						-- GetProgression resolves dynamic amounts and GetGoal tasks in this snapshot.
						const amount = task_prog[3] or task_info.Amount
						if type(amount) ~= "number" or not (amount > 0 and amount < math.huge) then
							continue
						end

						quest.Amount = amount
						quest.NPC = quest_data.NPC

						if is_zone then
							quest.Type2 = "Field"
							quest.Field = task_info.Zone
						elseif color and color ~= "Any" then
							quest.Type2 = "Color"
							quest.Color = color
						else
							-- An unrestricted goal also progresses while farming a specific zone.
							quest.Field = StateConfig.field
						end

						table.insert(list, quest)
					elseif quest_type == "Tokens" then
						const tag_zone = if type(task_info.Tag) == "string" then string.gsub(task_info.Tag, "^In%s+", "") else nil
						const field = if task_info.Zone and FieldNames[task_info.Zone]
							then task_info.Zone
							elseif tag_zone and FieldNames[tag_zone] then tag_zone
							else nil
						if not field then
							continue
						end
						quest.Field = field
						quest.NPC = quest_data.NPC
						quest.Amount = if type(task_info.Amount) == "number" then task_info.Amount else nil
						table.insert(list, quest)
					elseif quest_type == "Snowflake" then
						quest.Field = StateConfig.field
						quest.NPC = quest_data.NPC
						quest.Amount = if type(task_info.Amount) == "number" then task_info.Amount else nil
						table.insert(list, quest)
					elseif quest_type == "Duped" then
						const field = Items.CorruptedField
						if not field then
							continue
						end

						quest.NPC = quest_data.NPC
						quest.Field = field
						table.insert(list, quest)
					elseif quest_type == "Petals" then
						const field = if (task_info.Tag[3] == "InByColor" or task_info.Tag[3] == "In")
							then task_info.Tag[4]
							else nil

						const color = if field then task_info.Tag[5] else task_info.Tag[3]

						if field and FieldNames[field] then
							quest.Field = field
							quest.NPC = quest_data.NPC
							table.insert(list, quest)
						elseif not field and color then
							quest.Color = color
							quest.NPC = quest_data.NPC
							table.insert(list, quest)
						end
					elseif quest_type == "Feed" or (quest_type == "Items" and string.find(quest.Description, "Feed", 1, true)) then
						quest.Type = "Feed"
						quest.Progress = task_prog
						quest.Amount = if type(task_info.Amount) == "number" then task_info.Amount else nil
						table.insert(priority, quest)
					elseif
						quest_type == "Craft"
						or quest_type == "Share"
						or quest_type == "RJ"
						or quest_type == "Donate"
						or quest_type == "Items"
					then
						quest.Progress = task_prog
						quest.Amount = if type(task_info.Amount) == "number" then task_info.Amount else nil
						quest.Item = if type(task_info.Item) == "string" then task_info.Item else nil
						quest.Recipe = if type(task_info.Recipe) == "string" then task_info.Recipe else nil
						table.insert(priority, quest)
					elseif quest_type == "Present" then
						quest.Progress = task_prog
						quest.Amount = if type(task_info.Amount) == "number" then task_info.Amount else nil
						table.insert(priority, quest)
					elseif quest_type == "Level" then
						quest.Progress = task_prog
						quest.Amount = task_info.Level
						table.insert(priority, quest)
					elseif quest_type == "Puffshrooms" then
						quest.Field = task_info.Zone
						table.insert(puffshrooms, quest)
					elseif quest_type == "Ant" or quest_type == "Rage" or quest_type == "Match" then
						table.insert(priority, quest)
					elseif quest_type == "Mob" then
						quest.MonsterType = task_info.MonsterType
						table.insert(priority, quest)
					elseif quest_type == "Toy" then
						quest.Toy = task_info.Toy
						table.insert(priority, quest)
					elseif quest_type == "Planter Tokens" then
						const field, count = string.gsub(task_info.Tag, "Planter In ", "")
						if FieldNames[field] then
							quest.Field = field
						elseif count == 0 then
							quest.Planter = task_info.Tag
						end

						if quest.Field or quest.Planter then
							table.insert(planters, quest)
						end
					elseif quest_type == "Planter Items" then
						quest.Item = task_info.Item
						table.insert(planters, quest)
					elseif quest_type == "Planter Nectar" then
						quest.NectarType = task_info.NectarType
						quest.Progress = task_prog
						table.insert(planters, quest)
					end
				end
			end
		end
	end

	last_refresh = os.clock()
	table.sort(list, compare)

	--nectar last
	table.sort(planters, function(a, b)
		return a.Type ~= "Planter Nectar" and b.Type == "Planter Nectar"
	end)
end

const function Reset()
	last_refresh = -math.huge
	table.clear(StateQuests.TokenGoals)
	StateQuests.Current = nil
	table.clear(StateQuests.Tasks)
end

return {
	State = StateQuests,
	Refresh = Refresh,
	Reset = Reset,
}
