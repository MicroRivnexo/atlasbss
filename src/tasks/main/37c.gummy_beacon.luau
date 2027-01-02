const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")
const Remotes = require("@s/remotes")

Manager.Add("gummy_beacon", function()
	if not Remotes.IsBeesmas or not StateConfig.gummy_beacon then
		Manager.EnabledTasks.gummy_beacon = nil
		return true
	end

	const field = Items.GummyBeaconField
	const until_time = Items.GummyBeaconUntil
	if not field or (until_time and os.clock() >= until_time) then
		Items.GummyBeaconField = nil
		Items.GummyBeaconUntil = nil
		Manager.EnabledTasks.gummy_beacon = nil
		return true
	end

	const blacklist = StateConfig.gummy_beacon_fields_bl
	if (blacklist and blacklist[field]) or not FieldAvailable(field) then
		return true
	end

	if field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	const console = assert(State.Console)
	console.Status(true, `Farming Gummy Beacon field: {field}`)
	return "farm"
end)

const function refresh()
	const active = Remotes.IsBeesmas
		and StateConfig.gummy_beacon
		and Items.GummyBeaconField ~= nil
		and (not Items.GummyBeaconUntil or os.clock() < Items.GummyBeaconUntil)
	Manager.Cancel("gummy_beacon", active, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("gummy_beacon", refresh)
Config.OnChange("gummy_beacon_fields_bl", refresh)
return nil
