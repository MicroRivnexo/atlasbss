const Config = require("@s/core/config")
const State = require("@s/state")
const Manager = require("@s/core/manager")
const Remotes = require("@s/remotes")
const Session = require("@s/features/party_cake_session")

const function revoke(reason: string)
	if Session.IsActive() then
		Session.Stop(reason)
	end
	Manager.Cancel("party_cake", false, State.Task1, "Cancelled", true)
end

Config.OnChange("rbc_cake_start", function(_, _, loaded)
	-- Never authorize a spending session from profile load, import, or automated replay.
	if loaded then
		return
	end
	const cfg = Config.State
	if not State.Active or not cfg.autofarm or not cfg.rbc_enabled then
		Session.Stop("Enable Autofarm and RBC Recommendations before starting Party Cake")
		Manager.EnabledTasks.party_cake = nil
		return
	end
	const cacheData = if Remotes.Cache then Remotes.Cache() else nil
	if Session.Start(cfg, State.ActiveConfig, if Config.GetProfileVersion then Config.GetProfileVersion() else 0, cacheData) then
		Manager.Cancel("party_cake", true, State.Task1, "Cancelled", true)
	end
end)

Config.OnChange("rbc_cake_stop", function(_, _, loaded)
	if loaded then
		return
	end
	revoke("Stopped by user")
end)

Config.OnChange("rbc_cake_pass_limit", function(value, _, loaded)
	if loaded or not Session.IsActive() then
		return
	end
	if not Session.UpdateLimit("pass", value) then
		const console = State.Console
		if console then
			console.Warn("[Party Cake] Raising Robo Pass limit mid-session requires Stop and a new Start confirmation.")
		end
	end
end)

Config.OnChange("rbc_cake_cog_limit", function(value, _, loaded)
	if loaded or not Session.IsActive() then
		return
	end
	if not Session.UpdateLimit("cog", value) then
		const console = State.Console
		if console then
			console.Warn("[Party Cake] Raising Cog limit mid-session requires Stop and a new Start confirmation.")
		end
	end
end)

Config.OnChange("rbc_cake_gumdrops_limit", function(value, _, loaded)
	if loaded or not Session.IsActive() then
		return
	end
	if not Session.UpdateLimit("gumdrops", value) then
		const console = State.Console
		if console then
			console.Warn("[Party Cake] Raising Gumdrops limit mid-session requires Stop and a new Start confirmation.")
		end
	end
end)

Config.OnChange("rbc_cake_gumdrops", function(value, _, loaded)
	if loaded or not Session.IsActive() then
		return
	end
	if value == false then
		Session.RevokeGumdrops()
		Session.SetStatus("Active (Gumdrops disabled)")
	else
		const console = State.Console
		if console then
			console.Warn("[Party Cake] Enabling Gumdrops mid-session requires Stop and a new Start confirmation.")
		end
	end
end)

Config.OnChange("autofarm", function(value)
	if not value then
		revoke("Paused: Autofarm turned off")
	end
end)

Config.OnChange("rbc_enabled", function(value)
	if not value then
		revoke("Paused: RBC Recommendations turned off")
	end
end)

if Config.OnProfileChange then
	Config.OnProfileChange(function()
		revoke("Paused: profile changed")
	end)
end

const function update_upgrade_summary()
	const update = Config.GetUpdateEvent("rbc_upgrade_summary")
	if not update then
		return
	end
	const val = Config.State.rbc_upgrade_selected
	const caps = if type(Config.State.rbc_upgrade_max_stacks) == "table" then Config.State.rbc_upgrade_max_stacks else nil
	const names: { string } = {}
	if type(val) == "table" then
		for name, on in val do
			if on == true and type(name) == "string" then
				const cap = caps and caps[name]
				const tag = if type(cap) == "number" and cap >= 1 and cap % 1 == 0 then ` (<= {cap})` else ""
				table.insert(names, name .. tag)
			end
		end
	end
	table.sort(names)
	const label = if #names == 0
		then "Selected upgrades: 0"
		elseif #names <= 3 then `Selected ({#names}): {table.concat(names, ", ")}`
		else `Selected ({#names}): {names[1]}, {names[2]}, {names[3]} +{tostring(#names - 3)}`
	pcall(update, label)
end

Config.OnChange("rbc_upgrade_selected", update_upgrade_summary)
Config.OnChange("rbc_upgrade_max_stacks", update_upgrade_summary)
update_upgrade_summary()

return true
