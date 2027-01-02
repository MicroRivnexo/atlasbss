const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const GetField = require("@s/tasks/farm/get_field")
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const FarmParticle = require("@s/movement").FarmParticle
const Hit = require("@s/utils/hit")
const Items = require("@s/listeners/state").Items
const Marks = Items.Mark

-- Stay in a live, owned Precise Mark while building Scorching. This runs
-- after priority pickups, before ordinary loot and random flower steps.
return function(context: Types.Context, field: string): boolean
	if not StateConfig.precise or not StateConfig.precise_mark_stand or context.SkipFlower
		or context.LootOnly or context.XFlame or not next(Items.PreciseMark)
		or GetBuffInfo("Scorching Star Aura") or State.Humanoid.WalkSpeed <= 0 then return true end

	const start, now = State.Root.Position, os.clock()
	local id, chosen, limit, best
	for i in Items.PreciseMark do
		const mark = Marks[i]
		if not mark or (mark.Model and not mark.Model.Parent) then
			Marks[i], Items.PreciseMark[i] = nil, nil
			continue
		end
		const pos = mark.Position
		if (mark.RetryAt and now < mark.RetryAt) or GetField(pos, mark, Marks, i) ~= field
			or (context.Avoid and Hit(context.Avoid, start, pos, context.PreciseDisks)) then continue end
		local radius = mark.Radius - 1
		if context.Range and context.Origin then
			const dx, dz = pos.X - context.Origin.X, pos.Z - context.Origin.Z
			radius = math.min(radius, context.Range - math.sqrt(dx * dx + dz * dz))
		end
		if radius <= 0 then continue end
		const dx, dz = pos.X - start.X, pos.Z - start.Z
		const travel = math.sqrt(dx * dx + dz * dz) - radius
		if not best or travel < best then
			id, chosen, limit, best = i, mark, radius, travel
		end
	end
	if not chosen or not id or not limit then return true end

	const mark, key = chosen, id
	const function active(): boolean
		return State.FieldName == field and StateConfig.precise and StateConfig.precise_mark_stand
			and Marks[key] == mark and Items.PreciseMark[key] == true and (not mark.Model or mark.Model.Parent ~= nil)
			and not GetBuffInfo("Scorching Star Aura")
	end
	if best and best > 0 then
		if not FarmParticle(mark.Position, math.max(0.25, limit - 1), Marks, key, nil, nil, nil, nil, active) then
			if not context.Cancelled and not context.Cancelled2 and active() then mark.RetryAt = os.clock() + 1 end
			return false
		end
	end
	context.Origin, context.Range = mark.Position, limit
	context.SkipFlower = true
	return true
end
