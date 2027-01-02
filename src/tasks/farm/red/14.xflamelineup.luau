const Manager = require("@s/core/manager")
const State = require("@s/state")

const Items = require("@s/listeners/state").Items
const Bucket = Items.Precise

const StateConfig = require("@s/core/config").State
const Hit = require("@s/utils/hit")

const FarmParticle = require("@s/movement").FarmParticle
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const CoreStats = require("@s/services").LocalPlayer.CoreStats

Manager.Add("xflamelineup", function(context)
	const field = State.FieldName
	const field_pos = State.FieldPosition

	if not field or not field_pos then
		return false
	end

	const xflame = Items.XFlame
	const scorching = Items.Scorching

	-- stylua: ignore
	if
		not xflame or xflame < 18
		or not GetBuffInfo("Scorching Star Aura") and (not scorching or scorching < StateConfig.xflame_tokens)
	then
		return true
	end

	const range = if xflame >= 22 then 30 else 40
	context.Range = range

	context.Origin = field_pos
	context.XFlame = true

	if not StateConfig.precise or not Manager.EnabledTasks.precise then
		return true
	end

	if not next(Bucket) then
		Manager.EnabledTasks.preciseavoid = nil
		Manager.EnabledTasks.precisemaintain = nil
		Manager.EnabledTasks.precise = nil
		return true
	end

	-- Let preciseavoid reserve the normal disks of a potential mark wave.
	if StateConfig.convert_precise_stand and CoreStats.Capacity.Value > 0
		and CoreStats.Pollen.Value / CoreStats.Capacity.Value * 100 >= StateConfig.convert_precise_stand_at then
		return true
	end
	const started, combo = GetBuffInfo("Precision")
	if StateConfig.precise_mark and started and combo and combo >= 10 and workspace:GetServerTimeNow() - started < 25 then
		return true
	end

	-- Farm nearest target crosshair to the center for token link
	const speed = State.Humanoid.WalkSpeed
	const start_pos = State.Root.Position
	const now = os.clock()

	local id
	local nearest, nearestd

	for i, instance in Bucket do
		if instance.Touched or instance.Field ~= field or Items.PreciseCollected[i]
			or (instance.RetryAt and now < instance.RetryAt) then
			continue
		end

		const pos = instance.Position
		const dx = pos.X - field_pos.X
		const dz = pos.Z - field_pos.Z
		const distance = dx * dx + dz * dz

		const travel = Vector3.new(pos.X - start_pos.X, 0, pos.Z - start_pos.Z).Magnitude

		const height = start_pos.Y - pos.Y
		if speed <= 0 or height < -5 or height > 20 or instance.End - now < math.max(0, travel - 2.6) / speed + 0.14 then
			continue
		end

		if
			nearestd and distance >= nearestd
			or distance > range * range
			or context.Avoid and Hit(context.Avoid, start_pos, pos)
		then
			continue
		end

		id = i
		nearest = pos
		nearestd = distance
	end

	if nearest then
		if not FarmParticle(nearest, 2.6, Bucket, id, nil, true, nil, nil, function()
			return StateConfig.xflame and StateConfig.precise and State.Humanoid.WalkSpeed > 0
		end) then return false end
		context.SkipFlower = true
	end

	return true
end, true, { "Avoid", "NoFarm", "Range", "Origin" })
return nil
