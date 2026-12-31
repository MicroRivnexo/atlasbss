const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Quests = require("@s/features/quests")
const MenuTask = require("@s/tasks/main/2.menus")
const Dialog = MenuTask.Dialog

type PresentTarget = {
	read Name: string,
	read Bees: number,
	read RequiresMask: string?,
}

-- Exact Blue Hive meta priority order requested by user:
-- Bucko > BBM > Robo > Gummy > Panda (Tad Sync only) > Spirit > Black > Stick Bug > Science > Mother
const PRESENT_ORDER: { PresentTarget } = {
	{ Name = "Bucko Bee", Bees = 5 },
	{ Name = "Bubble Bee Man", Bees = 30 },
	{ Name = "Robo Bear", Bees = 25 },
	{ Name = "Gummy Bear", Bees = 20, RequiresMask = "Gummy Mask" },
	{ Name = "Panda Bear", Bees = 5 },
	{ Name = "Spirit Bear", Bees = 35 },
	{ Name = "Black Bear", Bees = 0 },
	{ Name = "Stick Bug", Bees = 10 },
	{ Name = "Science Bear", Bees = 10 },
	{ Name = "Mother Bear", Bees = 0 },
}

const SKIP_COOLDOWN = 300
const skip_until: { [string]: number } = {}
local last_skip_log = 0

const function log_skip(msg: string)
	const now = os.clock()
	if now - last_skip_log >= 20 then
		last_skip_log = now
		const console = State.Console
		if console then
			console.Log(msg)
		end
	end
end

const function has_delivered_flag(flags: any, npc_name: string): boolean
	if type(flags) ~= "table" then
		return false
	end
	for _, flag in flags do
		if type(flag) == "string" and (flag == npc_name .. "Xmas2025" or flag == npc_name .. "Xmas2026") then
			return true
		end
	end
	return false
end

const function has_accessory(data: any, name: string): boolean
	const acc = data and data.Accessories
	if type(acc) ~= "table" then
		return false
	end
	return table.find(acc, name) ~= nil
end

const function needs_present_delivery(): boolean
	Quests.Refresh()
	for _, quest in Quests.State.Priority do
		if quest.Type == "Present" then
			return true
		end
	end
	return false
end

const function find_target_npc(data: any): (string?, Instance?, BasePart?)
	const npcs = workspace:FindFirstChild("NPCs")
	if not npcs then
		return nil, nil, nil
	end

	const now = os.clock()
	for _, target in PRESENT_ORDER do
		const name = target.Name
		if name == "Panda Bear" and not StateConfig.quest_presents_panda then
			continue
		end

		if State.Bees < target.Bees then
			continue
		end

		if target.RequiresMask and not has_accessory(data, target.RequiresMask) then
			continue
		end

		const skip = skip_until[name]
		if skip and now < skip then
			continue
		end

		if has_delivered_flag(data.Flags, name) then
			continue
		end

		const npc = npcs:FindFirstChild(name)
		const platform = if npc then npc:FindFirstChild("Platform") else nil
		if npc and platform and platform:IsA("BasePart") then
			return name, npc, platform
		end
	end

	return nil, nil, nil
end

Manager.Add("quest_presents", function()
	if not StateConfig.autofarm or not StateConfig.quest_enabled or not StateConfig.quest_presents then
		Manager.EnabledTasks.quest_presents = nil
		return true
	end

	if not needs_present_delivery() then
		return true
	end

	const data = Remotes.Cache() :: any
	const eggs = data and data.Eggs
	const presents = tonumber(eggs and (eggs.Present or eggs["Present"])) or 0
	if presents < 1 then
		log_skip(`[Present] Skipped: no Presents in inventory (count={presents})`)
		return true
	end

	const console = assert(State.Console)
	for _ = 1, #PRESENT_ORDER do
		if not StateConfig.autofarm or not StateConfig.quest_enabled or not StateConfig.quest_presents or State.Humanoid.Health <= 0 then
			break
		end

		-- Clear Context.Cancelled (Bee Swarm fires DisablePlayerMovement when opening NPC dialogs)
		Context.Cancelled = nil

		const cur_data = Remotes.Cache() :: any
		const cur_eggs = cur_data and cur_data.Eggs
		const cur_presents = tonumber(cur_eggs and (cur_eggs.Present or cur_eggs["Present"])) or 0
		if cur_presents < 1 then
			break
		end

		const npc_name, npc, platform = find_target_npc(cur_data)
		if not npc_name or not npc or not platform then
			log_skip(`[Present] Skipped: no eligible NPC found (presents={cur_presents}, bees={State.Bees}, panda={StateConfig.quest_presents_panda})`)
			break
		end

		console.Status(true, `Delivering Present to {npc_name}`)
		console.Log(`[Present] Moving to {npc_name} (Presents={cur_presents})`)

		const dest_label = if npc_name == "Gummy Bear" then "Gummy Mask" else npc_name
		if not Movement.Move(platform.Position, dest_label) then
			skip_until[npc_name] = os.clock() + 30
			console.Log(`[Present] Could not reach {npc_name} — skipping 30s`)
			continue
		end

		task.wait(0.3)
		Remotes.Button("NPCs", false, Player, npc)

		const open_deadline = os.clock() + 3.0
		while not Dialog.Visible and StateConfig.autofarm and StateConfig.quest_presents and os.clock() < open_deadline do
			RunService.Heartbeat:Wait()
		end

		if not Dialog.Visible then
			skip_until[npc_name] = os.clock() + SKIP_COOLDOWN
			console.Log(`[Present] Dialog did not open for {npc_name} — skipping 5m`)
			continue
		end

		const dialog_text = string.lower(Dialog.TextBox.Text or "")
		if string.find(dialog_text, "translator", 1, true) then
			skip_until[npc_name] = os.clock() + 1800
			console.Log(`[Present] {npc_name} needs a Translator — skipping 30m`)
			continue
		end

		Context.Cancelled = nil
		MenuTask.DoDialog(true)
		task.wait(1.0)
		Context.Cancelled = nil

		const after = tonumber((Remotes.Cache().Eggs :: { [string]: number? }).Present) or 0
		if after < cur_presents then
			console.Log(`[Present] Delivered Present to {npc_name}! ({cur_presents} -> {after})`)
			Quests.Reset()
			task.wait(3.0)
			break
		else
			skip_until[npc_name] = os.clock() + SKIP_COOLDOWN
			console.Log(`[Present] {npc_name} did not accept Present ({cur_presents} -> {after}) — skipping 5m`)
		end
	end

	return true
end)

const function refresh()
	table.clear(skip_until)
	last_skip_log = 0
	Quests.Reset()
	const enabled = StateConfig.autofarm and StateConfig.quest_enabled and StateConfig.quest_presents
	Manager.Cancel("quest_presents", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("autofarm", refresh)
Config.OnChange("quest_enabled", refresh)
Config.OnChange("quest_presents", refresh)
Config.OnChange("quest_presents_panda", refresh)
return nil
