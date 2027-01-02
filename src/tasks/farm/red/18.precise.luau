const Manager = require("@s/core/manager")
const State = require("@s/state")

const StateConfig = require("@s/core/config").State
const FarmParticle = require("@s/movement").FarmParticle
const Hit = require("@s/utils/hit")

const Items = require("@s/listeners/state").Items
const Bucket = Items.Precise
const Collected = Items.PreciseCollected

const GetMesh = require("@s/movement/pathfinding/mesh_cache")
const GetPath = require("@s/movement/pathfinding").GetPath
const CheckRange = require("@s/tasks/farm/check_range")

const Services = require("@s/services")
const RunService = Services.RunService

const CoreStats = Services.LocalPlayer.CoreStats
const Capacity = CoreStats.Capacity
const Pollen = CoreStats.Pollen

const function converting(): boolean
	return StateConfig.convert_precise_stand and Capacity.Value > 0
		and Pollen.Value / Capacity.Value * 100 >= StateConfig.convert_precise_stand_at
end

Manager.Add("precise", function(context)
	const data = context.Precise
	if not data then return true end
	-- precisemaintain can invoke us early. Do not redispatch in the same pass.
	context.Precise = nil

	const id, pos = data.ID, data.Pos
	const target = Bucket[id]
	const root, field, humanoid = State.Root, State.FieldName, State.Humanoid
	if not target or (data.Target and target ~= data.Target) or target.Position ~= pos then return true end
	const purple = data.Action == "Purple"
	if target.Touched or Collected[id] then
		const delta = pos - root.Position
		if not purple or not target.Touched or delta.X * delta.X + delta.Z * delta.Z > 4.25 * 4.25 then return true end
	end
	const group = Items.PreciseGroup and Items.PreciseGroup[id]
	const planned = os.clock()
	local revision = Items.PreciseRevision
	local segment = pos
	const function active(): boolean
		if context.Cancelled or context.Cancelled2 or State.Root ~= root or State.Humanoid ~= humanoid or State.FieldName ~= field
			or target.Field ~= field or humanoid.WalkSpeed <= 0 or Bucket[id] ~= target or os.clock() >= target.End
			or not (StateConfig.precise or converting()) or (purple and not StateConfig.precise_mark) then return false end
		if purple and revision ~= Items.PreciseRevision then
			revision = Items.PreciseRevision
			-- A packet received mid-step only requires a new route when it
			-- invalidates this mark or places a fresh disk in the path.
			for i, other in Bucket do
				if i == id or other.Mark or other.Field ~= field or other.End <= os.clock() then continue end
				if other.Touched then
					if group and Items.PreciseGroup[i] == group then return false end
				elseif other.Created and other.Created > planned then
					const disk = { [other.Position] = 4.5 }
					if Hit(disk, root.Position, segment, disk)
						or (segment ~= pos and Hit(disk, segment, pos, disk)) then return false end
				end
			end
		end
		return true
	end
	if not active() then return true end

	if purple and not target.Touched and context.Avoid and Hit(context.Avoid, root.Position, pos, context.PreciseDisks) then
		const field_pos, field_size = State.FieldPosition, State.FieldSize
		if not field_pos or not field_size then return true end
		-- Never clear mob / crosshair exclusions to force a path.
		-- A diagonal grid edge can cut through a circle even when both
		-- endpoints are clear. Pad only the mesh, never shrink a hazard.
		const obstacles = table.clone(context.Avoid)
		if context.PreciseDisks then
			for disk, radius in context.PreciseDisks do
				obstacles[disk] = math.max(obstacles[disk] or 0, radius + 0.75)
			end
		end
		const mesh = GetMesh(field_pos, field_size, obstacles)
		const path = GetPath(root.Position, pos, nil, nil, mesh.Waypoints, mesh.Connections)
		if not active() then return false end
		if not path then
			target.RetryAt = os.clock() + 0.18
			return true
		end
		-- Take the farthest visible bend. Recheck from the player's actual
		-- position before making the next turn or approaching the disk.
		local index = 0
		while Hit(context.Avoid, root.Position, pos, context.PreciseDisks) do
			local next_index
			for j = #path - 1, index + 1, -1 do
				const bend = path[j].Position
				if CheckRange(bend, context.Origin, context.Range)
					and not Hit(context.Avoid, root.Position, bend, context.PreciseDisks) then
					next_index = j
					break
				end
			end
			if not next_index then
				target.RetryAt = os.clock() + 0.18
				return true
			end
			index = next_index
			segment = path[index].Position
			if not FarmParticle(segment, 0.5, Bucket, id, nil, nil, nil, nil, active) then return false end
			segment = pos
		end
	end

	if not active() or not CheckRange(pos, context.Origin, context.Range)
		or (context.Avoid and Hit(context.Avoid, root.Position, pos, context.PreciseDisks)) then return true end
	if not FarmParticle(pos, 2.6, Bucket, id, nil, true, nil, nil, active) then return false end
	context.SkipFlower = true

	if not purple then
		-- Re-evaluate the wave rather than running to a token in the opposite
		-- direction. Conversion may hold the last disk of this wave only.
		local count = 0
		for i, other in Bucket do
			if other.Field ~= field or other.End <= os.clock() then continue end
			if group and Items.PreciseGroup[i] == group and other.Touched then count += 1 end
			if i ~= id and not other.Touched and not Collected[i]
				and (not other.RetryAt or os.clock() >= other.RetryAt)
				and CheckRange(other.Position, context.Origin, context.Range) then
				return false
			end
		end
		if count < 3 then return true end
		-- Let a completed wave update the buff and token list before walking on.
		if not converting() then return false end
	end

	context.Priority = Manager.Priorities.preciseavoid
	while active() and (purple or converting()) do
		const delta = pos - root.Position
		const distance = delta.X * delta.X + delta.Z * delta.Z
		if distance > 5.25 * 5.25 then break end
		if distance > 3.25 * 3.25 then
			if context.Avoid and Hit(context.Avoid, root.Position, pos, context.PreciseDisks) then break end
			if not FarmParticle(pos, 2, Bucket, id, nil, nil, nil, nil, active) then return false end
		end
		humanoid:Move(Vector3.zero, false)
		RunService.Heartbeat:Wait()
	end
	return false
end, true, { "NoFarm" })
return nil
