const Manager = require("@s/core/manager")
const State = require("@s/state")

const StateConfig = require("@s/core/config").State
const GetBuffInfo = require("@s/remotes").GetBuffInfo

const Items = require("@s/listeners/state").Items
const Collected = Items.PreciseCollected
const Group = Items.PreciseGroup
const Bucket = Items.Precise

const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const Services = require("@s/services")
const CoreStats = Services.LocalPlayer.CoreStats
const Capacity = CoreStats.Capacity
const Pollen = CoreStats.Pollen

const GetField = require("@s/tasks/farm/get_field")

const function mark_count(field: string): number
	local count = 0
	for id in Items.PreciseMark do
		const mark = Items.Mark[id]
		if not mark or (mark.Model and mark.Model.Parent == nil) then
			Items.PreciseMark[id] = nil
			Items.Mark[id] = nil
		elseif GetField(mark.Position, mark, Items.Mark, id) == field then
			count += 1
		end
	end
	return count
end

Manager.Add("preciseavoid", function(context)
	context.Precise = nil
	if not next(Bucket) then
		Manager.EnabledTasks.preciseavoid = nil
		Manager.EnabledTasks.precisemaintain = nil
		Manager.EnabledTasks.precise = nil
		return true
	end

	const field = State.FieldName
	if not field then return false end

	const convert = StateConfig.convert_precise_stand
		and Capacity.Value > 0
		and Pollen.Value / Capacity.Value * 100 >= StateConfig.convert_precise_stand_at
	if not StateConfig.precise and not convert then return true end

	const now = os.clock()
	const started, combo = GetBuffInfo("Precision")
	const collectmark = StateConfig.precise and StateConfig.precise_mark
		and started and combo and combo >= 10 and workspace:GetServerTimeNow() - started < 25
		and not (StateConfig.scorching and GetBuffInfo("Scorching Star Aura") and mark_count(field) >= 3)

	const speed = State.Humanoid.WalkSpeed
	if speed <= 0 then return true end
	const start_pos = State.Root.Position
	const function travel_time(pos: Vector3, deadline: number): number?
		const dx, dz = pos.X - start_pos.X, pos.Z - start_pos.Z
		const travel = math.max(0, math.sqrt(dx * dx + dz * dz) - 2.6) / speed
		const height = start_pos.Y - pos.Y
		if height < -5 or height > 20 or deadline - now < travel + 0.14
			or not CheckRange(pos, context.Origin, context.Range) then return nil end
		return travel
	end

	local awaiting_mark = false
	-- Decide per wave, before scoring paths. A normal-only wave must still
	-- be collected, and a touched normal invalidates only its own mark.
	const waves: { [number]: { Count: number, Touched: boolean, Mark: Vector3?, Unreachable: boolean? } } = {}
	if collectmark then
		for i, target in Bucket do
			if target.Field ~= field or target.End <= now then continue end
			const key = Group[i] or i
			local wave = waves[key]
			if not wave then
				wave = { Count = 0, Touched = false }
				waves[key] = wave
			end
			wave.Count += 1
			if target.Mark then
				if travel_time(target.Position, target.End) then
					wave.Mark = target.Position
				else
					wave.Unreachable = true
				end
			elseif target.Touched or Collected[i] then
				wave.Touched = true
			end
		end
		for i, target in Bucket do
			if target.Field ~= field or target.End <= now or target.Mark or target.Touched or Collected[i] then continue end
			const wave = waves[Group[i] or i]
			if not wave or wave.Touched or wave.Unreachable then continue end
			-- The disks arrive as separate packets. Reserve the first two
			-- briefly, then release them if the third isn't a mark.
			if not wave.Mark and (wave.Count >= 3 or not target.Created or now - target.Created >= 0.35) then continue end
			const pos = target.Position
			if not wave.Mark and CheckRange(pos, context.Origin, context.Range) then awaiting_mark = true end
			local radius = 5.25
			if wave.Mark then
				const dx, dz = pos.X - wave.Mark.X, pos.Z - wave.Mark.Z
				radius = math.clamp(math.sqrt(dx * dx + dz * dz) - 1.5, 4.25, 5.25)
			end
			const avoid = context.Avoid or {}
			context.Avoid = avoid
			const disks = context.PreciseDisks or {}
			context.PreciseDisks = disks
			const center, size = State.FieldPosition, State.FieldSize
			const plane = if center and size then math.floor(center.Y - size.Y * 0.5 + 1) else pos.Y
			const disk = if pos.Y == plane then pos else Vector3.new(pos.X, plane, pos.Z)
			disks[disk] = radius
			avoid[disk] = math.max(avoid[disk] or 0, radius)
		end
	end

	local best, best_score
	for i, target in Bucket do
		if target.Field ~= field or target.End <= now
			or (target.RetryAt and now < target.RetryAt) then continue end
		const wave = waves[Group[i] or i]
		const purple = wave and wave.Mark and not wave.Touched and target.Mark
		if wave and not wave.Touched and not wave.Unreachable and not target.Mark and (wave.Mark
			or (wave.Count < 3 and target.Created and now - target.Created < 0.35)) then continue end

		const pos = target.Position
		if target.Touched or Collected[i] then
			-- A mark can activate under the player before the scheduler runs.
			-- Stay in that one; never chase a disk already left behind.
			const dx, dz = pos.X - start_pos.X, pos.Z - start_pos.Z
			if not purple or not target.Touched or dx * dx + dz * dz > 4.25 * 4.25 then continue end
		end
		const travel = travel_time(pos, target.End)
		if not travel or (not purple and context.Avoid and Hit(context.Avoid, start_pos, pos, context.PreciseDisks)) then continue end

		-- Prefer a valid mark, then nearby targets with less time to spare.
		const score = (if target.Touched then -1 elseif purple then 0 else 10) + travel + math.min(3, target.End - now) * 0.2
		if not best_score or score < best_score or (score == best_score and best and i < best.ID) then
			best_score = score
			best = { ID = i, Target = target, Action = if purple then "Purple" else "Collect", Pos = pos }
		end
	end
	context.Precise = best
	if not best and awaiting_mark then
		State.Humanoid:Move(Vector3.zero, false)
		return false
	end
	return true
end, true, { "NoFarm" })
return nil
