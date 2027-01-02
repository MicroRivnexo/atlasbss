const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Flames = require("@s/listeners/state").Items.Flame
const GetField = require("@s/tasks/farm/get_field")
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")
const FarmParticle = require("@s/movement").FarmParticle

const STEP = 3
const RANGE = 15
const STOP = 2
const INNER = RANGE - STOP

return function(context: Types.Context): boolean
	if context.FiresChecked or context.SkipFlower then return true end
	context.FiresChecked = true

	const field, center, size = State.FieldName, State.FieldPosition, State.FieldSize
	const speed = State.Humanoid.WalkSpeed
	if not field or not center or not size or speed <= 0 then return true end

	const origin = State.Root.Position
	const now = os.clock()
	const left, back = center.X - size.X / 2, center.Z - size.Z / 2
	const nx, nz = math.floor(size.X / STEP), math.floor(size.Z / STEP)
	local covered = 0
	const fires = {}
	for pos, data in Flames do
		if not data.Active or data.End <= now or GetField(pos, data, Flames, pos) ~= field
			or not CheckRange(pos, context.Origin, context.Range) then continue end
		const dx, dz = pos.X - origin.X, pos.Z - origin.Z
		const distance = math.sqrt(dx * dx + dz * dz)
		if distance <= RANGE then
			covered += 1
		elseif data.End - now < (distance - RANGE) / speed + 0.1 then
			continue
		end
		table.insert(fires, data)
	end
	if #fires == covered then return true end

	-- Add only the cells within reach of each live flame. No full-field
	-- scan per flame. Leave enough margin to stop inside the coverage.
	local counts: { [number]: number } = {}
	for _, data in fires do
		const pos = data.Position
		const x0, z0 = pos.X - left, pos.Z - back
		for i = math.max(0, math.ceil((x0 - INNER) / STEP)), math.min(nx, math.floor((x0 + INNER) / STEP)) do
			const dx = i * STEP - x0
			const width = math.sqrt(math.max(0, INNER * INNER - dx * dx))
			for j = math.max(0, math.ceil((z0 - width) / STEP)), math.min(nz, math.floor((z0 + width) / STEP)) do
				const index = i * (nz + 1) + j
				counts[index] = (counts[index] or 0) + 1
			end
		end
	end

	local best, best_count, best_dist = nil, covered, math.huge
	for index, count in counts do
		if count <= covered or count < best_count then continue end
		const x = left + math.floor(index / (nz + 1)) * STEP
		const z = back + index % (nz + 1) * STEP
		const dx, dz = x - origin.X, z - origin.Z
		const distance = dx * dx + dz * dz
		if count == best_count and distance >= best_dist then continue end
		const pos = Vector3.new(x, origin.Y, z)
		if not CheckRange(pos, context.Origin, context.Range)
			or (context.Avoid and Hit(context.Avoid, origin, pos, context.PreciseDisks)) then continue end
		best, best_count, best_dist = pos, count, distance
	end
	if not best then return true end

	const target = best
	const function active(): boolean
		if State.FieldName ~= field or not (StateConfig.flames or StateConfig.scorching) then return false end
		const clock = os.clock()
		for _, data in fires do
			const pos = data.Position
			const dx, dz = target.X - pos.X, target.Z - pos.Z
			if dx * dx + dz * dz <= INNER * INNER and Flames[pos] == data
				and data.Active and data.End > clock then return true end
		end
		return false
	end

	if not FarmParticle(target, STOP, nil, nil, nil, nil, nil, nil, active) then return false end
	context.SkipFlower = true
	return true
end
