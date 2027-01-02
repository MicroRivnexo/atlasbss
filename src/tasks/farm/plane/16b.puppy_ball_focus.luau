const Manager = require("@s/core/manager")
const RunPuppyBall = require("@s/tasks/farm/plane/puppy_ball_core")

Manager.Add("puppy_ball_focus", function(context)
	return RunPuppyBall(context, true)
end, true, { "NoFarm" })
return nil
