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

Manager.Add("preciseavoid", function(context)
	if not next(Bucket) then
		Manager.EnabledTasks.preciseavoid = nil
		Manager.EnabledTasks.precisemaintain = nil
		Manager.EnabledTasks.precise = nil
		return false
	end

	-- stylua: ignore start
	const field = State.FieldName
	if not field then return false end
	-- stylua: ignore end

	const convert = StateConfig.convert_precise_stand
		and Capacity.Value > 0
		and Pollen.Value / Capacity.Value * 100 >= StateConfig.convert_precise_stand_at

	if not StateConfig.precise and not convert then
		return true
	end

	const started, combo = GetBuffInfo("Precision")

	-- Collect all 3 targets during scorching
	local scorching_collect_all = if StateConfig.scorching then GetBuffInfo("Scorching Star Aura") else nil

	-- Collect mark if <3 during scorching
	if scorching_collect_all then
		local count = 0
		for id in Items.PreciseMark do
			const mark = Items.Mark[id]
			if not mark or (mark.Model and mark.Model.Parent == nil) then
				Items.PreciseMark[id] = nil
				if mark and mark.Model and mark.Model.Parent == nil then
					Items.Mark[id] = nil
				end
				continue
			end
			count += 1
		end

		if count < 3 then
			scorching_collect_all = false
		end
	end

	-- Collect mark when Precision is already 10x with >35s remaining (matches precisemaintain).
	const collectmark = started
		and not scorching_collect_all
		and StateConfig.precise_mark
		and combo ~= nil
		and combo >= 10
		and workspace:GetServerTimeNow() - started < 25

	const speed = State.Humanoid.WalkSpeed
	const start_pos = State.Root.Position
	const mark_positions: { Vector3 } = {}

	if collectmark then
		for _, target in Bucket do
			if target and target.Field == field and (target.Mark or target.Purple) and target.End > os.clock() then
				table.insert(mark_positions, target.Position)
			end
		end
	end

	local id, nearest_action
	local nearest, nearestd

	for i, instance in Bucket do
		if instance.Touched or instance.Field ~= field or Collected[i] then
			continue
		end

		local action = "Collect"
		if collectmark then
			action = nil
			const group = Group[i]
			local touched_normal = false

			if group ~= nil then
				for instance2, group2 in Group do
					if group == group2 then
						const target = Bucket[instance2]
						if target and not target.Mark and target.Touched then
							touched_normal = true
							break
						end
					end
				end
			end

			if touched_normal then
				action = "Collect"
			elseif instance.Mark or instance.Purple then
				action = "Purple"
			else
				-- Clamp avoid radius so a nearby normal target (6-7 studs away in real BSS waves)
				-- never swallows the Mark=true target itself inside GetMesh.
				local radius = 6
				for _, mark_pos in mark_positions do
					const mdx = instance.Position.X - mark_pos.X
					const mdz = instance.Position.Z - mark_pos.Z
					const clearance = math.sqrt(mdx * mdx + mdz * mdz) - 2.5
					if clearance < radius then
						radius = math.max(0, clearance)
					end
				end
				if radius >= 2 then
					const avoid = context.Avoid or {}
					context.Avoid = avoid
					avoid[instance.Position] = math.max(avoid[instance.Position] or 0, radius)
				end
			end
		end

		if action then
			const pos = instance.Position
			const dx = pos.X - start_pos.X
			const dz = pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			const dist = math.sqrt(distance)
			if speed <= 0 or instance.End <= os.clock() or (dist > 6 and instance.End - os.clock() - 0.35 < (dist - 6) / speed) then
				continue
			end

			const is_purple = action == "Purple"
			const had_purple = nearest_action == "Purple"
			if
				(had_purple and not is_purple)
				or (is_purple == had_purple and nearestd and distance >= nearestd)
				or context.XFlame and not CheckRange(pos, context.Origin, context.Range)
				or not is_purple and context.Avoid and Hit(context.Avoid, start_pos, pos)
			then
				continue
			end

			id = i
			nearest = pos
			nearestd = distance
			nearest_action = action
		end
	end

	if id and nearest_action and nearest then
		context.Precise = {
			ID = id,
			Action = nearest_action,
			Pos = nearest,
		}
	end

	return true
end, true, { "NoFarm" })
return nil
