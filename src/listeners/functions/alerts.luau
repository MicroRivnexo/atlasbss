const State = require("@s/state")
const Events = require("@s/remotes").Events

const StateHooks = require("@s/listeners/state")
const Hooks = StateHooks.List
const Items = StateHooks.Items

const func = getconnections(Events.ReceiveAlert.OnClientEvent)[1].Function
local original: (...unknown) -> ...unknown

const FieldNames = require("@s/movement/field").FieldNames
const Cancel = require("@s/core/manager").Cancel

const function find_field_in_text(text: string): string?
	for field_name in FieldNames do
		if string.find(text, field_name, 1, true) then
			return field_name
		end
	end
	return nil
end

const function on_event(text: string, ...: unknown): ...unknown
	if text == "The Gummy Bee wants Gumdrops" then
		Items.GummyBee = os.clock()

		task.spawn(function()
			const root = State.Root
			const claimer = workspace.Toys:FindFirstChild("Gummy Bee Claimer")
			const platform = if claimer then claimer:FindFirstChild("Platform") else nil

			if platform and platform:IsA("BasePart") then
				while (root.Position - platform.Position).Magnitude < 50 do
					task.wait(1)
				end
			end

			Items.GummyBee = nil
		end)
	elseif type(text) == "string" then
		const lower = string.lower(text)
		if
			(string.find(lower, "gummy", 1, true) or string.find(lower, "goo", 1, true))
			and (string.find(lower, "beacon", 1, true) or string.find(lower, "invasion", 1, true))
		then
			const field = find_field_in_text(text)
			if field then
				Items.GummyBeaconField = field
				Items.GummyBeaconUntil = os.clock() + 180
				Cancel("gummy_beacon", require("@s/core/config").State.gummy_beacon, State.Task1, "Cancelled", true)
			end
		end
	end

	return original(text, ...)
end

if func then
	original = hookfunction(func, newcclosure(on_event))
	Hooks[func] = true
end
return true
