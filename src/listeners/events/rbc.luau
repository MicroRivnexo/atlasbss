const Listeners = require("@s/core/listeners")
const Events = require("@s/remotes").Events
const names = { "BeeSelect", "QuestSelect", "UpgradeSelect", "RoundStart", "RoundEnd", "ChallengeEnd" }
local generation = 0

const function disconnect()
	generation += 1
	for _, kind in names do
		Listeners.Disconnect("RoboBear" .. kind)
	end
end

-- ClientListen does not return the connection. Keep ownership of each signal here.
return function(enabled: boolean, receive: (string, any, any, any) -> ()): boolean
	disconnect()
	if not enabled then return false end
	const revision = generation
	const ok = pcall(function()
		for _, kind in names do
			const name = "RoboBear" .. kind
			const event = (Events :: any)[name]
			Listeners.Add(name, event.OnClientEvent:Connect(function(first: any, second: any, third: any)
				if generation == revision then
					receive(kind, first, second, third)
				end
			end))
		end
	end)
	if not ok then disconnect() end
	return ok
end
