const Config = require("@s/core/config")
const State = require("@s/state")
const Dashboard = require("@s/integrations/dashboard")
const GetUrl = require("@s/integrations").GetUrl

Config.OnChange("dashboard_copy", function(_, _, loaded)
	if loaded then return end
	const ok = pcall(setclipboard, GetUrl("", "dashboard"))
	if State.Notify then
		State.Notify("Dashboard", if ok then "Copied gumtune.net" else "Open https://gumtune.net/", {
			Type = if ok then "success" else "warning",
		})
	end
end)

Config.OnProfileChange(function()
	Dashboard.Stop("Off - enable for this profile")
end)

Config.OnChange("dashboard_key", function(_, _, loaded)
	if not loaded and Config.State.dashboard then Dashboard.Stop("Key changed - enable again") end
end)

Config.OnChange("dashboard", function(value, _, loaded)
	if value == true and not loaded then
		Dashboard.Enable()
	else
		Dashboard.Stop("Off")
	end
end)

Config.OnChange("dashboard_sync", function(_, _, loaded)
	if not loaded then Dashboard.SyncNow() end
end)

return true
