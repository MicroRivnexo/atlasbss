const Manager = require("@s/core/manager")
const State = require("@s/state")

const FarmParticle = require("@s/movement").FarmParticle
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")
const GetBuffTile = require("@s/remotes").GetBuffTile

const Items = require("@s/listeners/state").Items
const Bucket = Items.Field
const TokensIdMap = Items.TokensIdMap

Manager.Add("prioritytoken", function(context)
	const field_name = State.FieldName
	const field = if field_name then Bucket[field_name] else nil

	if not field then
		return false
	end

	const root = State.Root
	const start_pos = root.Position

	const speed = State.Humanoid.WalkSpeed
	const now = os.clock()

	local id_bucket
	local id, nearest, nearestd

	if not context.IgnorePrio then
		const bucket_sticker = field.Sticker
		for i, pos in bucket_sticker do
			if not context.IgnoreHeight and math.abs(pos.Y - start_pos.Y) > 6 then
				continue
			end

			const dx = pos.X - start_pos.X
			const dz = pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			if
				nearestd and distance >= nearestd
				or not CheckRange(pos, context.Origin, context.Range)
				or context.Avoid and Hit(context.Avoid, start_pos, pos)
			then
				continue
			end

			const token = TokensIdMap[i]
			if token then
				if token.End <= now then
					TokensIdMap[i] = nil
					token.Bucket1[i] = nil
					if token.Bucket2 then token.Bucket2[i] = nil end
					continue
				end
				const dist = math.sqrt(distance)
				if speed <= 0 or (dist > 4 and token.End - now - 0.35 < (dist - 4) / speed) then
					continue
				end
			end

			id_bucket = bucket_sticker
			id = i
			nearest = pos
			nearestd = distance
		end

		const loot_only = context.LootOnly
		const bucket_prio = field.PriorityToken
		const bucket_items = field.ItemToken

		for i, pos in bucket_prio do
			if loot_only and not bucket_items[i] then
				continue
			end

			if not context.IgnoreHeight and math.abs(pos.Y - start_pos.Y) > 6 then
				continue
			end

			const dx = pos.X - start_pos.X
			const dz = pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			if
				nearestd and distance >= nearestd
				or not CheckRange(pos, context.Origin, context.Range)
				or context.Avoid and Hit(context.Avoid, start_pos, pos)
			then
				continue
			end

			const token = TokensIdMap[i]
			if token then
				if token.End <= now then
					TokensIdMap[i] = nil
					token.Bucket1[i] = nil
					if token.Bucket2 then token.Bucket2[i] = nil end
					continue
				end
				const dist = math.sqrt(distance)
				if speed <= 0 or (dist > 4 and token.End - now - 0.35 < (dist - 4) / speed) then
					continue
				end
			end

			id_bucket = bucket_prio
			id = i
			nearest = pos
			nearestd = distance
		end
	end

	if not context.IgnorePrio and not context.IgnorePrioBuff then
		const bucket_buff = field.BuffToken
		local nearest_time, buff_dist

		const server_time = workspace:GetServerTimeNow()
		const prio_dist = nearestd

		for i, data in bucket_buff do
			const pos = data.Pos
			if not context.IgnoreHeight and math.abs(pos.Y - start_pos.Y) > 6 then
				continue
			end

			const dx = pos.X - start_pos.X
			const dz = pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			if prio_dist and distance >= prio_dist then
				continue
			end

			const tile = GetBuffTile(data.Name)
			local time_left = 0
			local time_left_p = 0
			if tile and type(tile.TimerDur) == "number" and tile.TimerDur > 0 and type(tile.TimerStart) == "number" then
				time_left = tile.TimerDur - (server_time - tile.TimerStart)
				time_left_p = time_left / tile.TimerDur
			end

			if
				time_left > 4
				or nearest_time and time_left_p > nearest_time
				or nearest_time and time_left_p == nearest_time and buff_dist and distance >= buff_dist
				or not CheckRange(pos, context.Origin, context.Range)
				or context.Avoid and Hit(context.Avoid, start_pos, pos)
			then
				continue
			end

			const token = TokensIdMap[i]
			if token then
				if token.End <= now then
					TokensIdMap[i] = nil
					token.Bucket1[i] = nil
					if token.Bucket2 then token.Bucket2[i] = nil end
					continue
				end
				const dist = math.sqrt(distance)
				if speed <= 0 or (dist > 4 and token.End - now - 0.35 < (dist - 4) / speed) then
					continue
				end
			end

			nearest_time = time_left_p
			buff_dist = distance

			id_bucket = bucket_buff
			id = i
			nearest = pos
			nearestd = distance
		end
	end

	if nearest and id then
		if not FarmParticle(nearest, 4, id_bucket, id, true) then
			return false
		end
		context.SkipFlower = true
	end

	return true
end, true)

Manager.EnabledTasks.prioritytoken = true
return nil
