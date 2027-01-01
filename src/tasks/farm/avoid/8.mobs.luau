const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const Items = require("@s/listeners/state").Items
const Remotes = require("@s/remotes")
const AvoidContext = require("@s/tasks/farm/avoid/settings")

const Mobs = Items.Mob

const RBC_BUCKETS = {
	{ Key = "Cog", Radius = 16 },
	{ Key = "GoldCog", Radius = 10 },
	{ Key = "PartyCog", Radius = 16 },
	{ Key = "CogTurret", Radius = 14 },
	{ Key = "PartyCogTurret", Radius = 14 },
	{ Key = "Mech", Radius = 14 },
	{ Key = "PartyMech", Radius = 14 },
	{ Key = "MegaMech", Radius = 18 },
	{ Key = "PartyMegaMech", Radius = 18 },
}

const function get_rbc_entity_pos(entity: any): Vector3?
	if type(entity) ~= "table" and typeof(entity) ~= "Instance" then
		return nil
	end
	const ok, pos = pcall(function()
		if entity.Alive == false or entity.Active == false then
			return nil
		end
		const inner = entity.Entity
		if type(inner) == "table" then
			if inner.Alive == false then
				return nil
			end
			if inner.Pos then
				return inner.Pos
			end
			if inner.Part and inner.Part.Position then
				return inner.Part.Position
			end
		end
		const model = entity.Model
		if model then
			if typeof(model) == "Instance" and model.Parent == nil then
				return nil
			end
			const primary = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Body")
			if primary and primary.Position then
				return primary.Position
			end
		end
		if entity.Part and entity.Part.Position then
			return entity.Part.Position
		end
		const root = entity.RootPart
		if root and root.Position then
			return root.Position
		end
		return entity.Position or entity.Pos
	end)
	return if ok then pos else nil
end

const function snap(n: number, step: number): number
	return math.floor(n / step + 0.5) * step
end

const function get_mob_radius(name: string): (number?, boolean)
	if string.find(name, "Ladybug", 1, true) or string.find(name, "Rhino", 1, true) then
		return 10, true
	elseif
		name == "Spider (Lvl 4)"
		or string.find(name, "Mantis", 1, true)
		or string.find(name, "Scorpion", 1, true)
		or name == "Werewolf (Lvl 7)"
	then
		return 14, true
	elseif string.find(name, "Mega Mech", 1, true) or string.find(name, "MegaMech", 1, true) then
		return 18, false
	elseif string.find(name, "Gold", 1, true) and string.find(name, "Cog", 1, true) then
		return 10, false
	elseif string.find(name, "Cogmower", 1, true) then
		return 16, false
	elseif string.find(name, "Cogturret", 1, true) or string.find(name, "Mechsquito", 1, true) then
		return 14, false
	end
	return nil, true
end

const function get_floor_y(): number
	const field_pos = State.FieldPosition
	const field_size = State.FieldSize
	if field_pos and field_size then
		return math.floor(field_pos.Y - field_size.Y * 0.5 + 1)
	end
	return math.floor(State.Root.Position.Y)
end

Manager.Add("avoidmobs", function(context)
	if not StateConfig.avoid_mobs then
		Manager.EnabledTasks.avoidmobs = nil
		return true
	end

	const field_pos = State.FieldPosition
	const field_size = State.FieldSize
	if not field_pos or not field_size then
		return true
	end

	const rp = State.Root.Position
	const half_x = field_size.X * 0.5 + 12
	const half_z = field_size.Z * 0.5 + 12
	const floor_y = get_floor_y()
	local avoid: { [any]: number }? = nil
	local found_any = false
	local repel_x, repel_z = 0, 0
	local need_escape = false
	-- The sprinkler task checks the actual route against the avoidance map.
	-- Preserve any explicit skip requested by the caller or another hazard.
	const skip_sprinklers = context.SkipSprinklers

	for mob in Mobs do
		if not mob.Parent then
			Mobs[mob] = nil
			continue
		end

		const radius, need_target = get_mob_radius(mob.Name)
		if not radius then
			continue
		end

		if need_target then
			const target = mob:FindFirstChild("Target")
			if not target or not target:IsA("ObjectValue") or not target.Value or target.Value.Name ~= Player.Name then
				continue
			end
		end

		const body = mob:FindFirstChild("HumanoidRootPart")
		if not body or not body:IsA("BasePart") then
			continue
		end

		const mp = body.Position
		if
			math.abs(mp.X - field_pos.X) > half_x
			or math.abs(mp.Z - field_pos.Z) > half_z
			or math.abs(mp.Y - floor_y) > 16
		then
			continue
		end

		found_any = true
		if not avoid then
			avoid = AvoidContext(context)
		end
		(avoid :: any)[Vector3.new(snap(mp.X, 2), floor_y, snap(mp.Z, 2))] = radius

		const dx = rp.X - mp.X
		const dz = rp.Z - mp.Z
		const dist = math.sqrt(dx * dx + dz * dz)
		const trigger = radius + 4
		if dist < trigger and dist > 0.05 then
			const weight = (trigger - dist) / trigger
			repel_x += (dx / dist) * weight
			repel_z += (dz / dist) * weight
			need_escape = true
		end
	end

	const seen_entities: { [any]: boolean } = {}
	for _, entry in RBC_BUCKETS do
		const bucket = (Items :: any)[entry.Key]
		if type(bucket) ~= "table" then
			continue
		end
		const radius = entry.Radius
		for _, entity in bucket do
			seen_entities[entity] = true
			const mp = get_rbc_entity_pos(entity)
			if not mp then
				continue
			end
			if
				math.abs(mp.X - field_pos.X) > half_x
				or math.abs(mp.Z - field_pos.Z) > half_z
				or math.abs(mp.Y - floor_y) > 24
			then
				continue
			end
			found_any = true
			if not avoid then
				avoid = AvoidContext(context)
			end
			(avoid :: any)[Vector3.new(snap(mp.X, 2), floor_y, snap(mp.Z, 2))] = radius

			const dx = rp.X - mp.X
			const dz = rp.Z - mp.Z
			const dist = math.sqrt(dx * dx + dz * dz)
			const trigger = radius + 8
			if dist < trigger and dist > 0.05 then
				const weight = (trigger - dist) / trigger
				repel_x += (dx / dist) * weight
				repel_z += (dz / dist) * weight
				need_escape = true
			elseif dist <= 0.05 then
				repel_x += 1
				need_escape = true
			end
		end
	end

	-- Also scan Remotes.FlyingEntitiesByID directly in case an RBC mob spawned before rbc_mobs listener hooked.
	const flying = Remotes and Remotes.FlyingEntitiesByID
	if type(flying) == "table" then
		for _, entity in flying do
			if seen_entities[entity] then
				continue
			end
			const tname = if type(entity) == "table" or typeof(entity) == "Instance" then (entity :: any).TypeName else nil
			if type(tname) ~= "string" then
				continue
			end
			const radius, need_target = get_mob_radius(tname)
			if not radius or need_target then
				continue
			end
			const mp = get_rbc_entity_pos(entity)
			if not mp then
				continue
			end
			if
				math.abs(mp.X - field_pos.X) > half_x
				or math.abs(mp.Z - field_pos.Z) > half_z
				or math.abs(mp.Y - floor_y) > 24
			then
				continue
			end
			found_any = true
			if not avoid then
				avoid = AvoidContext(context)
			end
			(avoid :: any)[Vector3.new(snap(mp.X, 2), floor_y, snap(mp.Z, 2))] = radius

			const dx = rp.X - mp.X
			const dz = rp.Z - mp.Z
			const dist = math.sqrt(dx * dx + dz * dz)
			const trigger = radius + 8
			if dist < trigger and dist > 0.05 then
				const weight = (trigger - dist) / trigger
				repel_x += (dx / dist) * weight
				repel_z += (dz / dist) * weight
				need_escape = true
			elseif dist <= 0.05 then
				repel_x += 1
				need_escape = true
			end
		end
	end

	if not found_any then
		Manager.EnabledTasks.avoidmobs = nil
		return true
	end

	-- Actively step clear when already inside a mob's threat radius so 35.flower/GetPath/tokens don't walk back into it
	if need_escape then
		const mag = math.sqrt(repel_x * repel_x + repel_z * repel_z)
		if mag > 0.05 then
			local dir_x = repel_x / mag
			local dir_z = repel_z / mag
			const hx = math.max(field_size.X * 0.5 - 4, 4)
			const hz = math.max(field_size.Z * 0.5 - 4, 4)
			const clamped_x = math.clamp(rp.X + dir_x * 8, field_pos.X - hx, field_pos.X + hx) - rp.X
			const clamped_z = math.clamp(rp.Z + dir_z * 8, field_pos.Z - hz, field_pos.Z + hz) - rp.Z
			const cmag = math.sqrt(clamped_x * clamped_x + clamped_z * clamped_z)
			if cmag > 0.1 then
				dir_x = clamped_x / cmag
				dir_z = clamped_z / cmag
			else
				-- Near a corner/edge: sidestep perpendicular to the mob vector instead of standing still
				dir_x, dir_z = -dir_z, dir_x
			end

			const esc_end = os.clock() + 0.3
			while os.clock() < esc_end and State.Humanoid.Health > 0 and StateConfig.autofarm and not context.Cancelled do
				State.Humanoid:Move(Vector3.new(dir_x, 0, dir_z), false)
				RunService.PreRender:Wait()
			end
			context.SkipFlower = true
			return false
		end
	end

	context.SkipSprinklers = skip_sprinklers
	return true
end, true, { "NoField", "SkipAvoidMobs" })

return nil
