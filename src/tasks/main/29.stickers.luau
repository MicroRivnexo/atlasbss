const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State
const Stickers = require("@s/features/stickers")

Manager.Add("stickers", function()
	if not StateConfig.stacker and not StateConfig.stacker_discard then
		Manager.EnabledTasks.stickers = nil
		return true
	end

	Stickers.Stack()
	Stickers.Discard()
	return true
end, nil, { "Passive" })

const function refresh()
	Stickers.ResetTimers()
	const enabled = StateConfig.stacker or StateConfig.stacker_discard
	Manager.Cancel("stickers", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("stacker", refresh)
Config.OnChange("stacker_discard", refresh)
Config.OnChange("discard_stickers", refresh)
Config.OnChange("stacker_stickers", refresh)
return nil
