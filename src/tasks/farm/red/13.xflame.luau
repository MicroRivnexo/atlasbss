const Manager = require("@s/core/manager")
const State = require("@s/state")

const Items = require("@s/listeners/state").Items
const Bucket = Items.Flame

const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const StateConfig = require("@s/core/config").State
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const FarmParticle = require("@s/movement").FarmParticle
const CoreStats = require("@s/services").LocalPlayer.CoreStats

Manager.Add("xflame", function(context)
	const field = State.FieldName
	if not field or not State.FieldPosition or not State.FieldSize then return false end

	const _, scorching = GetBuffInfo("Scorching Star Aura")
	if not scorching or StateConfig.scorching_score ~= 0 and scorching > StateConfig.scorching_score then
		return true
	end
	if StateConfig.xflame and Items.XFlame and Items.XFlame >= 18
		and not context.Avoid and not context.Range and not context.Origin then
		-- Let lineup establish its center and range before selecting a disk.
		return true
	end

	const speed, start = State.Humanoid.WalkSpeed, State.Root.Position
	if speed <= 0 then return true end
	const now = os.clock()
	const started, combo = GetBuffInfo("Precision")
	const maintain = StateConfig.precise and (not started or not combo or combo < 10 or workspace:GetServerTimeNow() - started >= 25)

	-- Never walk through a potential mark wave on the way to a flame.
	-- The normal planner handles healthy Precision and the mark exclusions.
	if Manager.EnabledTasks.precise and (StateConfig.precise or StateConfig.convert_precise_stand) then
		const stand = StateConfig.convert_precise_stand and CoreStats.Capacity.Value > 0
			and CoreStats.Pollen.Value / CoreStats.Capacity.Value * 100 >= StateConfig.convert_precise_stand_at
		local id, nearest, nearestd
		for i, disk in Items.Precise do
			if disk.Touched or Items.PreciseCollected[i] or disk.Field ~= field or disk.End <= now then continue end
			if not maintain or stand then return true end
			if disk.RetryAt and now < disk.RetryAt then continue end
			const pos = disk.Position
			const dx, dz = pos.X - start.X, pos.Z - start.Z
			const dist = dx * dx + dz * dz
			const height = start.Y - pos.Y
			if height < -5 or height > 20 or disk.End - now < math.max(0, math.sqrt(dist) - 2.6) / speed + 0.14
				or (nearestd and dist >= nearestd) or not CheckRange(pos, context.Origin, context.Range)
				or (context.Avoid and Hit(context.Avoid, start, pos)) then continue end
			id, nearest, nearestd = i, pos, dist
		end
		if nearest then
			FarmParticle(nearest, 2.6, Items.Precise, id, nil, true, nil, nil, function()
				return StateConfig.precise and State.Humanoid.WalkSpeed > 0
			end)
			return false
		end
	end

	-- Target Practice can also be explicitly listed in Priority Tokens.
	const tokens = Items.Field[field]
	if maintain and tokens and not context.IgnorePrio and not context.IgnorePrioBuff and not context.LootOnly then
		local id, nearest, nearestd, bucket
		for _, list in { tokens.BuffToken, tokens.PriorityToken } do
			for i, value in list do
				const token = Items.TokensIdMap[i]
				if not token or token.Buff ~= "Precision" or token.End <= now
					or (token.RetryAt and now < token.RetryAt) then continue end
				const pos = if typeof(value) == "Vector3" then value else value.Pos
				const dx, dz = pos.X - start.X, pos.Z - start.Z
				const dist = dx * dx + dz * dz
				const score = dist + (token.RetryCost or 0)
				if (nearestd and score >= nearestd) or (not context.IgnoreHeight and math.abs(pos.Y - start.Y) > 6)
					or token.End - now < math.max(0, math.sqrt(dist) - 2.25) / speed + 0.25
					or not CheckRange(pos, context.Origin, context.Range)
					or (context.Avoid and Hit(context.Avoid, start, pos)) then continue end
				id, nearest, nearestd, bucket = i, pos, score, list
			end
		end

		if nearest then
			FarmParticle(nearest, 2.25, bucket, id, true)
			return false
		end
	end

	if not next(Bucket) then return true end
	return require("@s/tasks/farm/red/flame_spot")(context)
end, true, { "NoFarm" })
return nil
