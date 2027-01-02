const Manager = require("@s/core/manager")
const State = require("@s/state")
const GetBuffInfo = require("@s/remotes").GetBuffInfo

Manager.Add("precisemaintain", function(context)
	if not context.Precise then
		return true
	end

	const started, combo = GetBuffInfo("Precision")
	-- Keep Precision at 10x constantly: refresh whenever <10x or <=35s left (60s buff).
	if context.Precise.Action ~= "Purple" and started and combo and combo >= 10 and workspace:GetServerTimeNow() - started < 25 then
		return true
	end

	for _, entry in Manager.Fallback do
		if entry.Name == "precise" then
			State.Task2 = entry
			return entry.FN(context)
		end
	end

	return true
end, true, { "NoFarm" })
return nil
