const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Field = require("@s/movement/field")
const Quests = require("@s/features/quests")

type MobEntry = {
	read Mob: string,
	read Match: string,
	read Spawner: string,
	read Field: string,
	read Bees: number,
}

-- Verified spawner names & bee gates from atlas v1.lua
const MOB_SPAWNERS: { MobEntry } = {
	{ Mob = "Ladybug", Match = "Ladybug", Spawner = "MushroomBush", Field = "Mushroom Field", Bees = 0 },
	{ Mob = "Ladybug", Match = "Ladybug", Spawner = "Ladybug Bush", Field = "Clover Field", Bees = 0 },
	{ Mob = "Ladybug", Match = "Ladybug", Spawner = "Ladybug Bush 2", Field = "Strawberry Field", Bees = 5 },
	{ Mob = "Ladybug", Match = "Ladybug", Spawner = "Ladybug Bush 3", Field = "Strawberry Field", Bees = 5 },

	{ Mob = "Rhino Beetle", Match = "Rhino", Spawner = "Rhino Bush", Field = "Clover Field", Bees = 0 },
	{ Mob = "Rhino Beetle", Match = "Rhino", Spawner = "Rhino Cave 1", Field = "Blue Flower Field", Bees = 0 },
	{ Mob = "Rhino Beetle", Match = "Rhino", Spawner = "Rhino Cave 2", Field = "Bamboo Field", Bees = 5 },
	{ Mob = "Rhino Beetle", Match = "Rhino", Spawner = "Rhino Cave 3", Field = "Bamboo Field", Bees = 5 },
	{ Mob = "Rhino Beetle", Match = "Rhino", Spawner = "PineappleBeetle", Field = "Pineapple Patch", Bees = 10 },

	{ Mob = "Spider", Match = "Spider", Spawner = "Spider Cave", Field = "Spider Field", Bees = 5 },

	{ Mob = "Mantis", Match = "Mantis", Spawner = "PineappleMantis1", Field = "Pineapple Patch", Bees = 10 },
	{ Mob = "Mantis", Match = "Mantis", Spawner = "ForestMantis1", Field = "Pine Tree Forest", Bees = 15 },
	{ Mob = "Mantis", Match = "Mantis", Spawner = "ForestMantis2", Field = "Pine Tree Forest", Bees = 15 },

	{ Mob = "Scorpion", Match = "Scorpion", Spawner = "RoseBush", Field = "Rose Field", Bees = 15 },
	{ Mob = "Scorpion", Match = "Scorpion", Spawner = "RoseBush2", Field = "Rose Field", Bees = 15 },

	{ Mob = "Werewolf", Match = "Werewolf", Spawner = "WerewolfCave", Field = "Cactus Field", Bees = 15 },
}

const spawner_retry_at: { [string]: number } = {}

const function mob_toggle_enabled(mob: string): boolean
	if mob == "Ladybug" then
		return StateConfig.ladybug
	elseif mob == "Rhino Beetle" then
		return StateConfig.beetle
	elseif mob == "Spider" then
		return StateConfig.spider
	elseif mob == "Mantis" then
		return StateConfig.mantis
	elseif mob == "Scorpion" then
		return StateConfig.scorpion
	elseif mob == "Werewolf" then
		return StateConfig.werewolf
	end
	return false
end

const function any_enabled(): boolean
	return StateConfig.autofarm
		and (
			(StateConfig.quest_enabled and (StateConfig.quest_mobs or StateConfig.quest_rage_tokens))
			or StateConfig.ladybug
			or StateConfig.beetle
			or StateConfig.spider
			or StateConfig.mantis
			or StateConfig.scorpion
			or StateConfig.werewolf
		)
end

const function find_monster(match_text: string): (Model?, BasePart?)
	const monsters = workspace:FindFirstChild("Monsters")
	if not monsters then
		return nil, nil
	end

	local fallback_m: Model?
	local fallback_r: BasePart?
	for _, child in monsters:GetChildren() do
		if not child:IsA("Model") or not string.find(child.Name, match_text, 1, true) then
			continue
		end
		const root = child:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			continue
		end
		const target = child:FindFirstChild("Target")
		if target and target:IsA("ObjectValue") then
			const val = target.Value
			if val == Player or (val and val.Name == Player.Name) then
				return child, root
			elseif val == nil and not fallback_m then
				fallback_m = child
				fallback_r = root
			end
		elseif not fallback_m then
			fallback_m = child
			fallback_r = root
		end
	end

	return fallback_m, fallback_r
end

const function collect_mob_loot(center: Vector3)
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return
	end

	const deadline = os.clock() + 3.0
	const skip: { [Instance]: number } = {}
	while
		not State.Context.Cancelled
		and StateConfig.autofarm
		and any_enabled()
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		const now = os.clock()
		const root_pos = State.Root.Position
		local best: BasePart?
		local best_dsq = math.huge

		for _, item in collectibles:GetChildren() do
			if not item:IsA("BasePart") or item.Transparency >= 0.7 then
				continue
			end
			const skip_until = skip[item]
			if skip_until and now < skip_until then
				continue
			end
			const p = item.Position
			if math.abs(p.Y - root_pos.Y) > 10 then
				continue
			end
			const cdx = p.X - center.X
			const cdz = p.Z - center.Z
			if cdx * cdx + cdz * cdz > 25 * 25 then
				continue
			end
			const dx = p.X - root_pos.X
			const dz = p.Z - root_pos.Z
			const dsq = dx * dx + dz * dz
			if dsq < best_dsq then
				best_dsq = dsq
				best = item
			end
		end

		if not best then
			break
		end

		const dx = best.Position.X - root_pos.X
		const dz = best.Position.Z - root_pos.Z
		const dist = math.sqrt(dx * dx + dz * dz)
		if dist <= 2.5 then
			skip[best] = now + 0.8
		else
			State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
		end

		RunService.PreRender:Wait()
	end

	pcall(function()
		State.Humanoid:Move(Vector3.zero, false)
	end)
end

const function pick_needed_entry(): (MobEntry?, string?)
	const now = os.clock()

	-- 1. Check active Mob / Rage quests first
	if StateConfig.quest_enabled and (StateConfig.quest_mobs or StateConfig.quest_rage_tokens) then
		Quests.Refresh()
		for _, quest in Quests.State.Priority do
			if quest.Type ~= "Mob" and quest.Type ~= "Rage" then
				continue
			end
			for _, entry in MOB_SPAWNERS do
				if State.Bees < entry.Bees then
					continue
				end
				const retry = spawner_retry_at[entry.Spawner]
				if retry and now < retry then
					continue
				end

				const matches_quest = if quest.Type == "Rage"
					then true
					elseif quest.MonsterType and string.find(quest.MonsterType, entry.Match, 1, true) then true
					elseif string.find(quest.Description, entry.Mob, 1, true) then true
					else false

				if matches_quest and Remotes.IsMobReady(entry.Spawner) then
					return entry, `Quest: {quest.Title}`
				end
			end
		end
	end

	-- 2. Otherwise check Combat > Monsters switches
	for _, entry in MOB_SPAWNERS do
		if not mob_toggle_enabled(entry.Mob) or State.Bees < entry.Bees then
			continue
		end
		const retry = spawner_retry_at[entry.Spawner]
		if retry and now < retry then
			continue
		end
		if Remotes.IsMobReady(entry.Spawner) then
			return entry, `Auto Kill {entry.Mob}`
		end
	end

	return nil, nil
end

const function compute_kite_dir(primary_pos: Vector3, rp: Vector3): Vector3
	const monsters = workspace:FindFirstChild("Monsters")
	local repel_x, repel_z = 0, 0
	local danger_count = 0

	if monsters then
		for _, child in monsters:GetChildren() do
			if not child:IsA("Model") then
				continue
			end
			const target = child:FindFirstChild("Target")
			if not target or not target:IsA("ObjectValue") or target.Value ~= Player then
				continue
			end
			const mr = child:FindFirstChild("HumanoidRootPart")
			if not mr or not mr:IsA("BasePart") then
				continue
			end
			const mp = mr.Position
			const dx = rp.X - mp.X
			const dz = rp.Z - mp.Z
			const dist = math.sqrt(dx * dx + dz * dz)
			if dist < 13 and dist > 0.05 then
				const weight = (13 - dist) / 13
				repel_x += (dx / dist) * weight
				repel_z += (dz / dist) * weight
				danger_count += 1
			end
		end
	end

	if danger_count > 0 then
		const mag = math.sqrt(repel_x * repel_x + repel_z * repel_z)
		if mag > 0.05 then
			const dir_x = repel_x / mag
			const dir_z = repel_z / mag
			-- Keep inside current field bounds so we don't fall off ledges while kiting
			const fp = State.FieldPosition
			const fs = State.FieldSize
			if fp and fs then
				const hx = math.max(fs.X * 0.5 - 4, 4)
				const hz = math.max(fs.Z * 0.5 - 4, 4)
				const next_x = rp.X + dir_x * 4
				const next_z = rp.Z + dir_z * 4
				const clamped_x = math.clamp(next_x, fp.X - hx, fp.X + hx) - rp.X
				const clamped_z = math.clamp(next_z, fp.Z - hz, fp.Z + hz) - rp.Z
				const cmag = math.sqrt(clamped_x * clamped_x + clamped_z * clamped_z)
				if cmag > 0.1 then
					return Vector3.new(clamped_x / cmag, 0, clamped_z / cmag)
				end
			end
			return Vector3.new(dir_x, 0, dir_z)
		end
	end

	const dx = primary_pos.X - rp.X
	const dz = primary_pos.Z - rp.Z
	const dist = math.sqrt(dx * dx + dz * dz)
	if dist > 22 and dist > 0.1 then
		return Vector3.new(dx / dist, 0, dz / dist)
	end

	return Vector3.zero
end

Manager.Add("quest_mobs", function()
	if not any_enabled() then
		Manager.EnabledTasks.quest_mobs = nil
		return true
	end

	const console = assert(State.Console)
	local did_any = false

	-- Chain ALL ready needed mobs in one sweep without returning to the farm field in between
	while any_enabled() and not State.Context.Cancelled and StateConfig.autofarm and State.Humanoid.Health > 0 do
		const entry, reason = pick_needed_entry()
		if not entry then
			break
		end

		did_any = true
		console.Status(true, `Defeating {entry.Mob} in {entry.Field} ({reason})`)
		console.Log(`[Mobs] {reason}: {entry.Mob} ({entry.Spawner}) -> {entry.Field}`)

		Field.Set(entry.Field, true)
		const field_pos = State.FieldPosition
		if not field_pos or not Movement.Move(field_pos, entry.Field) then
			if not State.Context.Cancelled and StateConfig.autofarm and any_enabled() and State.Humanoid.Health > 0 then
				spawner_retry_at[entry.Spawner] = os.clock() + 30
			end
			continue
		end

		-- Kill all spawned matching mobs in this field (e.g. Ladybug Bush 2 & 3 on Strawberry)
		local kills_here = 0
		while any_enabled() and not State.Context.Cancelled and StateConfig.autofarm and State.Humanoid.Health > 0 do
			local mob: Model?
			local mob_root: BasePart?
			const spawn_deadline = os.clock() + (if kills_here == 0 then 3.0 else 0.7)
			while
				not mob
				and any_enabled()
				and not State.Context.Cancelled
				and StateConfig.autofarm
				and State.Humanoid.Health > 0
				and os.clock() < spawn_deadline
			do
				mob, mob_root = find_monster(entry.Match)
				if not mob then
					RunService.Heartbeat:Wait()
				end
			end

			if State.Context.Cancelled or not StateConfig.autofarm or not any_enabled() or State.Humanoid.Health <= 0 then
				break
			end

			if not mob or not mob_root then
				if kills_here == 0 then
					spawner_retry_at[entry.Spawner] = os.clock() + 20
				end
				break
			end

			local last_pos = mob_root.Position
			const fight_deadline = os.clock() + 25
			while
				mob.Parent
				and mob_root.Parent
				and any_enabled()
				and not State.Context.Cancelled
				and StateConfig.autofarm
				and State.Humanoid.Health > 0
				and os.clock() < fight_deadline
			do
				State.StopDig = nil
				last_pos = mob_root.Position
				const move_dir = compute_kite_dir(last_pos, State.Root.Position)
				State.Humanoid:Move(move_dir, false)
				RunService.Heartbeat:Wait()
			end

			pcall(function()
				State.Humanoid:Move(Vector3.zero, false)
			end)

			if State.Context.Cancelled or not StateConfig.autofarm or not any_enabled() or State.Humanoid.Health <= 0 then
				break
			end

			if not mob.Parent and State.Humanoid.Health > 0 then
				kills_here += 1
				collect_mob_loot(last_pos)
				if not State.Context.Cancelled and StateConfig.autofarm and any_enabled() and State.Humanoid.Health > 0 then
					console.Log(`[Mobs] Defeated {entry.Mob} ({entry.Spawner}) in {entry.Field}`)
					spawner_retry_at[entry.Spawner] = os.clock() + 15
					Quests.Reset()
				end
			else
				spawner_retry_at[entry.Spawner] = os.clock() + 25
				break
			end
		end

		if kills_here > 0 then
			-- Also mark sibling spawners on the same field as recently checked if none left
			for _, other in MOB_SPAWNERS do
				if other.Field == entry.Field and other.Mob == entry.Mob and not Remotes.IsMobReady(other.Spawner) then
					spawner_retry_at[other.Spawner] = os.clock() + 15
				end
			end
		end
	end

	return true
end)

const function refresh()
	Manager.Cancel("quest_mobs", any_enabled(), State.Task1, "Cancelled", true)
end

refresh()
for _, key in
	{
		"autofarm",
		"quest_enabled",
		"quest_mobs",
		"quest_rage_tokens",
		"ladybug",
		"beetle",
		"spider",
		"mantis",
		"scorpion",
		"werewolf",
	}
do
	Config.OnChange(key, refresh)
end
return nil
