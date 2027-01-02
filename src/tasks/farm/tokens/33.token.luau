const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")

const StateConfig = require("@s/core/config").State
const CheckOverlap = require("@s/tasks/farm/avoid/32.overlap")
const CheckRange = require("@s/tasks/farm/check_range")
const FarmParticle = require("@s/movement").FarmParticle
const Hit = require("@s/utils/hit")

const Items = require("@s/listeners/state").Items
const Bucket = Items.Field
const TokensIdMap = Items.TokensIdMap

const function get_token(
	context: Types.Context,
	field: Types.FieldBucket,
	nearestd: number?,
	start_pos: Vector3,
	speed: number,
	now: number
): (Types.TokenBucket?, number?, Vector3?, number?)
	local id_bucket: Types.TokenBucket?
	local id, nearest

	-- stylua: ignore
	const skip_overlap = context.NoFarm or context.Avoid
		or not StateConfig.balloons and not StateConfig.marks

	const bucket_groups: { { Types.TokenBucket } } = {}
	if not context.LootOnly then
		-- Always prefer buff tokens (Focus, Baby Love, Melody, Precision, Boosts)
		-- over ordinary bomb/ability tokens.
		table.insert(bucket_groups, { field.BuffToken })
	end

	const fallback_buckets: { Types.TokenBucket } = {
		if context.LootOnly then field.ItemToken else field.Token,
	}
	if context.LootTreats or StateConfig.honey_tokens then
		table.insert(fallback_buckets, field.TreatToken)
	end
	table.insert(bucket_groups, fallback_buckets)

	for _, group in bucket_groups do
		for _, bucket in group do
			for i, entry in bucket do
				const pos = if typeof(entry) == "Vector3" then entry else entry.Pos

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

				if skip_overlap or CheckOverlap(pos) then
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

					id_bucket = bucket
					id = i
					nearest = pos
					nearestd = score
				end
			end
		end
		if nearest then
			break
		end
	end

	if not context.LootOnly and (context.IgnorePrio or context.IgnorePrioBuff or context.IgnoreTokenLink) then
		--ignore overlap check
		const buckets2: { Types.TokenBucket } = {}

		if context.IgnorePrio then
			table.insert(buckets2, field.PriorityToken)
			table.insert(buckets2, field.Sticker)
		end

		if context.IgnorePrio or context.IgnorePrioBuff then
			table.insert(buckets2, field.BuffToken)
		end

		if context.IgnorePrio or context.IgnoreTokenLink then
			table.insert(buckets2, field.TokenLink)
		end

		for _, bucket in buckets2 do
			for i, entry in bucket do
				const pos = if typeof(entry) == "Vector3" then entry else entry.Pos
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

				id_bucket = bucket
				id = i
				nearest = pos
				nearestd = score
			end
		end
	end

	return id_bucket, id, nearest, nearestd
end

Manager.Add("token", function(context)
	const root = State.Root
	const start_pos = root.Position

	const speed = State.Humanoid.WalkSpeed
	const now = os.clock()

	local id_bucket
	local id, nearest, nearestd

	if context.NoField then
		for _, field in Bucket do
			const id_bucket2, id2, nearest2, nearestd2 = get_token(context, field, nearestd, start_pos, speed, now)

			if nearest2 then
				id_bucket, id, nearest, nearestd = id_bucket2, id2, nearest2, nearestd2
			end
		end
	else
		const field_name = State.FieldName
		const field = if field_name then Bucket[field_name] else nil

		if not field then
			return false
		end

		id_bucket, id, nearest, nearestd = get_token(context, field, nearestd, start_pos, speed, now)
	end

	if nearest and id then
		if not FarmParticle(nearest, 2.25, id_bucket, id, true) then
			return false
		end
		context.SkipFlower = true
	end

	return true
end, true)

Manager.EnabledTasks.token = true
return nil
