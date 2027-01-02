const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Quests = require("@s/features/quests")
const StateQuests = Quests.State
const QuestTasks = StateQuests.Tasks

const Field = require("@s/movement/field")
const FieldNames = Field.FieldNames

const FieldAvailable = require("@s/features/field_available")
const FindWinds = require("@s/features/winds")
const PetalFields = require("@s/utils/constants/petal_fields")
const TaskPrioTokens = require("@s/listeners/state").Items.TaskPrioTokens

const function find_available(list: { string }?): string?
	if list then
		for _, field in list do
			if FieldAvailable(field) then
				return field
			end
		end
	end

	return nil
end

const function get_best_field(color: string): string?
	local field: string
	local list: { string }

	if color == "Blue" then
		field, list = StateConfig.quest_best_blue_field, Field.ListBlue()
	elseif color == "Red" then
		field, list = StateConfig.quest_best_red_field, Field.ListRed()
	elseif color == "White" then
		field, list = StateConfig.quest_best_white_field, Field.ListWhite()
	else
		return nil
	end

	if FieldNames[field] and table.find(list, field) and FieldAvailable(field) then
		return field
	end
	for i = #list, 1, -1 do
		if FieldAvailable(list[i]) then return list[i] end
	end
	return nil
end

const function get_quest_field(quest: Types.QuestData): string?
	const field = quest.Field
	if field then
		return if FieldAvailable(field) then field else nil
	end

	const color = quest.Color
	if not color then
		return nil
	end

	if quest.Type ~= "Petals" then
		return get_best_field(color)
	end

	return if color == "Any" then StateConfig.field else find_available(PetalFields[color])
end

local last_logged_key: string? = nil

const function get_target(quest: Types.QuestData): string
	if quest.Type == "Duped" then
		return "duped tokens"
	elseif quest.Type == "Tokens" then
		return "tokens"
	elseif quest.Type == "Snowflake" then
		return "snowflakes"
	elseif quest.Type == "Goo" then
		return "goo"
	end

	const name = if quest.Type == "Petals" then "petals" else "pollen"
	return if quest.Color then `{string.lower(quest.Color)} {name}` else name
end

local snowflake_quest_active = false

Manager.Add("quests", function(context)
	Quests.Refresh()
	table.clear(QuestTasks)
	if snowflake_quest_active then
		snowflake_quest_active = false
		TaskPrioTokens.Snowflake = nil
	end

	if StateConfig.winds_farm and StateConfig.winds_ignore_quests and FindWinds() then
		StateQuests.Current = nil
		return true
	end

	for _, quest in StateQuests.List do
		const field = get_quest_field(quest)
		if not field then
			continue
		end

		if field ~= State.FieldName then
			Field.Set(field, true, true)
		end

		if quest.Type == "Duped" then
			QuestTasks.DupedTokens = true
		elseif quest.Type == "Snowflake" then
			snowflake_quest_active = true
			TaskPrioTokens.Snowflake = true
		elseif quest.Type == "Petals" then
			QuestTasks.Petals = true
			QuestTasks.Blooms = StateConfig.quest_near_blooms or nil
		elseif quest.Type == "Goo" and StateConfig.quest_goo_method == "Gumdrops" then
			context.Gumdrops = true
			Manager.EnabledTasks.materials = true
		end

		StateQuests.Current = quest
		const console = assert(State.Console)
		const status_msg = `Auto Quest: Collecting {get_target(quest)} in {field} ({quest.Title})`
		console.Status(true, status_msg)

		const log_key = `{quest.Title}|{quest.NPC or ""}|{field}|{quest.Type}`
		if log_key ~= last_logged_key then
			last_logged_key = log_key
			const npc_label = if quest.NPC then ` [{quest.NPC}]` else ""
			console.Log(`[Quest]{npc_label} {quest.Title} -> {field} | {quest.Description}`)
		end
		return "farm"
	end

	StateQuests.Current = nil
	if last_logged_key ~= "__none__" then
		last_logged_key = "__none__"
		const console = State.Console
		if console then
			console.Log(`[Quest] No runnable field quests (List={#StateQuests.List}, Priority={#StateQuests.Priority})`)
		end
	end
	return true
end)

const FlowersToggle = require("@s/listeners/events/flowers")
Config.OnChange("quest_ants", FlowersToggle)
FlowersToggle()

const BloomsToggle = require("@s/listeners/functions/blooms")
Config.OnChange("quest_near_blooms", BloomsToggle)
BloomsToggle()

const PuffshroomsToggle = require("@s/listeners/events/puffshrooms")
Config.OnChange("quest_puffs", PuffshroomsToggle)
PuffshroomsToggle()

const function refresh()
	last_logged_key = nil
	if snowflake_quest_active then
		snowflake_quest_active = false
		TaskPrioTokens.Snowflake = nil
	end
	Quests.Reset()
	Manager.Cancel("quests", StateConfig.quest_enabled, State.Task1, "Cancelled", true)
end

for _, name in
	{
		"quest_best_blue_field",
		"quest_best_red_field",
		"quest_best_white_field",
		"quest_goo_method",
		"quest_xmas",
		"quest_xmas_prio",
		"quest_pollen",
		"quest_goo",
		"quest_petals",
		"quest_bear_priority",
		"quest_beebear",
		"quest_gummybear",
		"quest_blackbear",
		"quest_blackbear2",
		"quest_motherbear",
		"quest_pandabear",
		"quest_sciencebear",
		"quest_dapperbear",
		"quest_onett",
		"quest_spiritbear",
		"quest_brownbear",
		"quest_buckobee",
		"quest_rileybee",
		"quest_honeybee",
		"quest_polarbear",
		"quest_duped_tokens",
		"quest_tools",
		"quest_toys",
		"quest_memory_match",
	}
do
	Config.OnChange(name, refresh)
end

Config.OnChange("quest_enabled", function()
	refresh()
	PuffshroomsToggle()
end)

if Config.OnProfileChange then Config.OnProfileChange(refresh) end
refresh()
return nil
