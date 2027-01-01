const Manager = require("@s/core/manager")
const Materials = require("@s/features/materials").Run

const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State

Manager.Add("materials", function(context)
	if not StateConfig.materials and not context.Gumdrops then
		Manager.EnabledTasks.materials = nil
		return true
	end

	const ctx = context :: any
	const allow_gumdrops = context.Gumdrops and (not ctx.GumdropsCheck or ctx.GumdropsCheck())
	if ctx.GumdropsOnly and not allow_gumdrops then
		return true
	end

	return Materials(context, {
		Gumdrops = allow_gumdrops,
		Skip = ctx.GumdropsOnly,
	})
end, true, { "SkipMats" })

const function refresh()
	Manager.Cancel("materials", StateConfig.materials, State.Task2, "Cancelled2", true)
end

refresh()
Config.OnChange("materials", refresh)
return nil
