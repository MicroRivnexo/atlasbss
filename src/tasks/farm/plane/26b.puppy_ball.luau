const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const RunService = require("@s/services").RunService

const Bucket = require("@s/listeners/state").Items.PuppyBall
const FindField = require("@s/movement/field").Find
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const FLAT = Vector3.new(1, 0, 1)

const function can_chase(context: Types.Context, data: Types.PuppyBallData): boolean
	const ball = data.Ball
	if not ball.Parent then
		return false
	end
	const pos = ball.Position
	const root = State.Root
	return data.Ready
		and root ~= nil
		and FindField(pos) == State.FieldName
		and CheckRange(pos, context.Origin, context.Range)
		and not (context.Avoid and Hit(context.Avoid, root.Position, pos))
end

Manager.Add("puppy_ball", function(context)
	if not next(Bucket) then
		Manager.EnabledTasks.puppy_ball = nil
		return true
	end

	const root = State.Root
	const humanoid = State.Humanoid
	if not root or not humanoid or humanoid.Health <= 0 then
		return true
	end

	local nearest: Types.PuppyBallData?
	local nearestd = math.huge

	for ball, data in Bucket do
		if not data then
			continue
		end
		if not ball.Parent then
			Bucket[ball] = nil
			continue
		end
		const distance = (ball.Position - root.Position).Magnitude
		if distance < nearestd and can_chase(context, data) then
			nearest = data
			nearestd = distance
		end
	end

	if not nearest then
		return true
	end

	while
		Bucket[nearest.Ball] == nearest
		and not context.Cancelled
		and not context.Cancelled2
		and humanoid.Health > 0
		and can_chase(context, nearest)
	do
		const offset = (nearest.Ball.Position - root.Position) * FLAT
		humanoid:Move(if offset.Magnitude > 0.5 then offset.Unit else Vector3.zero, false)
		RunService.Heartbeat:Wait()
	end

	humanoid:Move(Vector3.zero, false)
	return false
end, true, { "NoFarm" })
return nil
