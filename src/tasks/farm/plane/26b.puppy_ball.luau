const Manager = require("@s/core/manager")
const RunPuppyBall = require("@s/tasks/farm/plane/puppy_ball_core")

Manager.Add("puppy_ball", function(context)
	return RunPuppyBall(context, false)
end, true, { "NoFarm" })
return nil
