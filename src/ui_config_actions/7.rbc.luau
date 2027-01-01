const Config = require("@s/core/config")
const RBCMobsToggle = require("@s/listeners/functions/rbc_mobs")

const function refresh()
	RBCMobsToggle(Config.State.hide_bees == true or Config.State.rbc_enabled == true)
end

Config.OnChange("hide_bees", refresh)
Config.OnChange("rbc_enabled", refresh)
return true
