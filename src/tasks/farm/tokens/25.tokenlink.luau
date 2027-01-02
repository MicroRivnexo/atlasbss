const Manager = require("@s/core/manager")
const State = require("@s/state")

const FarmParticle = require("@s/movement").FarmParticle
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const Items = require("@s/listeners/state").Items
const Bucket = Items.Field
const TokensIdMap = Items.TokensIdMap

Manager.Add("tokenlink", function(context)
	const field_name = State.FieldName
	const field = if field_name then Bucket[field_name] else nil
	const bucket = if field then field.TokenLink else nil

	if not bucket then
		return false
	end

	const root = State.Root
	const start_pos = root.Position

	const speed = State.Humanoid.WalkSpeed
	const now = os.clock()

	local id, nearest
	local nearestd

	for i, pos in bucket do
		if not context.IgnoreHeight and math.abs(pos.Y - start_pos.Y) > 6 then
			continue
		end

		const dx = pos.X - start_pos.X
		const dz = pos.Z - start_pos.Z
		const distance = dx * dx + dz * dz
		const token = TokensIdMap[i]
		const score = distance + (token and token.RetryCost or 0)

		if
			nearestd and score >= nearestd
			or not CheckRange(pos, context.Origin, context.Range)
			or context.Avoid and Hit(context.Avoid, start_pos, pos, context.PreciseDisks)
		then
			continue
		end

		if token then
			if token.End <= now then
				TokensIdMap[i] = nil
				token.Bucket1[i] = nil
				if token.Bucket2 then token.Bucket2[i] = nil end
				continue
			end
			const dist = math.sqrt(distance)
			if speed <= 0 or (token.RetryAt and now < token.RetryAt)
				or (dist > 2.25 and token.End - now - 0.25 < (dist - 2.25) / speed) then
				continue
			end
		end

		id = i
		nearest = pos
		nearestd = score
	end

	if nearest and id then
		if not FarmParticle(nearest, 2.25, bucket, id, true) then
			return false
		end
		context.SkipFlower = true
	end

	return true
end, true, { "IgnoreTokenLink" })

Manager.EnabledTasks.tokenlink = true
return nil
