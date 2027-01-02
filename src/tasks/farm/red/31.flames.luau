const Manager = require("@s/core/manager")
const State = require("@s/state")

const Bucket = require("@s/listeners/state").Items.Flame
const StateConfig = require("@s/core/config").State

const FarmFires = require("@s/tasks/farm/red/flame_spot")
const StandInMark = require("@s/tasks/farm/red/mark_spot")
const GetBuffInfo = require("@s/remotes").GetBuffInfo

Manager.Add("flames", function(context)
	if not next(Bucket) then
		Manager.EnabledTasks.flames = nil
		return true
	end

	if context.FiresChecked or context.SkipFlower then return true end
	const flame = if StateConfig.flames then GetBuffInfo("Flame Heat") else nil
	const need_heat = StateConfig.flames and (not flame or workspace:GetServerTimeNow() - flame > 4)
	const scorching = if StateConfig.scorching then select(2, GetBuffInfo("Scorching Star Aura")) else nil
	if not need_heat and (not scorching or StateConfig.scorching_score ~= 0 and scorching >= StateConfig.scorching_score) then
		return true
	end

	-- Once a mark is chosen, do not switch back to a distant heat patch
	-- on the very next farm pass.
	if need_heat and State.FieldName and not StandInMark(context, State.FieldName) then return false end
	return FarmFires(context)
end, true, { "NoFarm" })
return nil
