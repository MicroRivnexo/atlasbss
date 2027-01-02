const Manager = require("@s/core/manager")
const State = require("@s/state")

const Bucket = require("@s/listeners/state").Items.Lob
const LobTracker = require("@s/features/lobs")

const WaitWhile = require("@s/services").WaitWhile
const FarmParticle = require("@s/movement").FarmParticle
const StateConfig = require("@s/core/config").Values

const GetField = require("@s/tasks/farm/get_field")
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

Manager.Add("lobs", function(context)
	if not StateConfig.lobs then table.clear(Bucket) end
	if not next(Bucket) then
		Manager.EnabledTasks.lobs = nil
		return true
	end

	-- stylua: ignore start
	const field = State.FieldName
	if not field then return false end
	-- stylua: ignore end

	const root = State.Root
	const start_pos = root.Position

	local id
	local nearest, nearestd
	local best_prio = -1
	const now = os.clock()

	for i, data in Bucket do
		if data.End <= now or StateConfig[data.Key] ~= true then
			Bucket[i] = nil
			continue
		end

		const pos = data.Pos

		if GetField(pos, data, Bucket, i) ~= field then
			continue
		end

		const raw_prio = StateConfig[data.Key .. "_prio"]
		const prio = if type(raw_prio) == "number" then raw_prio else 0

		const dx = pos.X - start_pos.X
		const dz = pos.Z - start_pos.Z
		const distance = dx * dx + dz * dz

		if
			prio < best_prio
			or (prio == best_prio and nearestd and distance >= nearestd)
			or not LobTracker.Reachable(pos, start_pos, data.End - now)
			or not CheckRange(pos, context.Origin, context.Range)
			or context.Avoid and Hit(context.Avoid, start_pos, pos)
		then
			continue
		end

		id = i
		nearest = pos
		best_prio = prio
		nearestd = distance
	end

	if nearest and id then
		const selected = Bucket[id]
		if not selected then return true end
		const function active(): boolean
			return not context.Cancelled and not context.Cancelled2 and State.Root == root and State.FieldName == field
				and Bucket[id] == selected and StateConfig.lobs == true and StateConfig[selected.Key] == true
				and os.clock() < selected.End
		end
		const arrived = FarmParticle(nearest, 4, Bucket, id, nil, nil, nil, nil, active)
		if arrived and active() then
			context.SkipFlower = true
			WaitWhile(active, math.min(4, selected.End - os.clock()))
		end
		if Bucket[id] == selected and os.clock() >= selected.End then Bucket[id] = nil end
		if not arrived and active() then return false end
	end

	return not context.Cancelled and not context.Cancelled2
end, true, { "NoFarm" })
return nil
