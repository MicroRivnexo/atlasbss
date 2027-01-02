const Types = require("@s/types")
const Manager = require("@s/core/manager")

const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Dialog = require("@s/tasks/main/2.menus").Dialog

const CHECK_INTERVAL = 1
const RETRY_COOLDOWN = 60

local next_check = 0
const retry_at: { [string]: number? } = {}

const npc_reqs: { [string]: { Bees: number?, Gate: string? }? } = {
	["Panda Bear"] = { Bees = 5 },
	["Science Bear"] = { Bees = 10 },
	["Dapper Bear"] = { Bees = 10, Gate = "Dapper Shop" },
	["Polar Bear"] = { Bees = 15 },
	["Honey Bee"] = { Bees = 15 },
	["Riley Bee"] = { Bees = 15, Gate = "Red HQ" },
	["Bucko Bee"] = { Gate = "Blue HQ" },
	Onett = { Bees = 30 },
	["Spirit Bear"] = { Bees = 35 },
}

const function is_unlocked(name: string, data: Types.ClientStatCache): boolean
	const reqs = npc_reqs[name]
	if not reqs then
		return true
	end

	if reqs.Bees and State.Bees < reqs.Bees then
		return false
	end

	return not reqs.Gate or Remotes.IsGateOpen(reqs.Gate, data)
end

const function find_npc(name: string): Types.Npc?
	if name ~= "Bee Bear" then
		return Remotes.NPCData[name :: Types.NpcName]
	end

	for _, npc in Remotes.NPCData do
		if npc.DisplayName == "Bee Bear" and npc.Model then
			return npc
		end
	end

	return nil
end

const function get_quest_title(name: string): string
	const quest = Remotes.QuestData[name]
	const display_name = if quest then quest.DisplayName else nil
	return if type(display_name) == "string" then display_name else name
end

const function get_ready_quest(npc: Types.Npc, data: Types.ClientStatCache): (string?, string?, number?)
	const index, phase = Remotes.GetNextEventPhase(npc.Name, data)
	const event = if index and npc.Events then npc.Events[index] else nil

	if event and (phase == "Start" or phase == "Finish") then
		if event.Type == "Single Quest" then
			return phase, event.Quest, index
		elseif event.Type == "Repeat Quest" then
			return phase, nil, index
		end
	end

	const override, override_phase = Remotes.ResolveOverrideEvent(npc.Name)
	if override and override.Type == "Single Quest" and (override_phase == "Start" or override_phase == "Finish") then
		return override_phase, override.Quest, nil
	end

	return nil, nil, nil
end

-- nil means the route became stale, not a failed interaction.
const function claim(name: string, npc: Types.Npc, phase: string, quest: string?, index: number?): boolean?
	const model = npc.Model
	const platform = if model then model:FindFirstChild("Platform") else nil

	if not model or not platform or not platform:IsA("BasePart") then
		return false
	end

	const console = assert(State.Console)
	const title = if quest then get_quest_title(quest) else nil
	const profile = Config.GetProfileVersion()
	const character = State.Character
	console.Status(nil, if phase == "Start" then "Starting" else "Claiming", title or "quest", "from", name)

	const arrived = Move(platform.Position, name)
	if Context.Cancelled or Dialog.Visible or not StateConfig.autofarm or not StateConfig.quest_claim[name]
		or profile ~= Config.GetProfileVersion() or character ~= State.Character
		or find_npc(name) ~= npc or npc.Model ~= model or model:FindFirstChild("Platform") ~= platform then
		return nil
	end
	if not arrived then return false end
	const data = Remotes.Cache()
	const current_phase, current_quest, current_index = get_ready_quest(npc, data)
	if current_phase ~= phase or current_quest ~= quest or current_index ~= index or not is_unlocked(name, data)
		or Context.Cancelled or Dialog.Visible or profile ~= Config.GetProfileVersion() then
		return nil
	end

	Remotes.Button("NPCs", nil, Player, model)
	WaitWhile(function()
		return not Context.Cancelled and not Dialog.Visible
	end, 4)

	if Context.Cancelled or profile ~= Config.GetProfileVersion() then
		return nil
	end

	if not Dialog.Visible then
		console.Error("Failed to open", name, "dialog")
		return false
	end

	task.wait(0.2)
	if phase == "Finish" then
		const snapshot_npc = npc
		const snapshot_quest = quest
		const snapshot_index = index
		const snapshot_label = title or `{name} Quest`
		task.spawn(function()
			const deadline = os.clock() + 20
			while State.Active and Dialog.Visible and os.clock() < deadline do
				task.wait(0.25)
			end
			if not State.Active or Dialog.Visible then
				return
			end
			const after_phase, after_quest, after_index = get_ready_quest(snapshot_npc, Remotes.Cache())
			if after_phase ~= "Finish" or after_quest ~= snapshot_quest or after_index ~= snapshot_index then
				require("@s/integrations/webhook").SendQuestDone(name, snapshot_label)
			end
		end)
	end
	return true
end

Manager.Add("claim_quests", function(context)
	if os.clock() < next_check or context.Cancelled or Dialog.Visible or not StateConfig.autofarm then
		return true
	end

	const data = Remotes.Cache()

	for name, selected in StateConfig.quest_claim do
		if not selected or os.clock() < (retry_at[name] or 0) or not is_unlocked(name, data) then
			continue
		end

		const npc = find_npc(name)
		if not npc then
			continue
		end

		const phase, quest, index = get_ready_quest(npc, data)
		if phase then
			const result = claim(name, npc, phase, quest, index)
			retry_at[name] = os.clock() + (if result == false then RETRY_COOLDOWN else CHECK_INTERVAL)

			-- menus task will handle it
			return false
		end
	end

	next_check = os.clock() + CHECK_INTERVAL
	return true
end, nil, { "Passive" })

const function refresh()
	table.clear(retry_at)
	next_check = 0
	Manager.Cancel("claim_quests", next(StateConfig.quest_claim) ~= nil, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("quest_claim", refresh)
Config.OnProfileChange(refresh)

return nil
