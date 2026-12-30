const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State
const Tasks = require("@s/core/tasks")
const Webhook = require("@s/integrations/webhook")

local next_send = 0

const function loop()
	while StateConfig.webhook do
		const now = os.clock()
		if now >= next_send and StateConfig.webhook_url ~= "" then
			Webhook.SendStatus()
			next_send = now + math.max(StateConfig.webhook_interval, 1) * 60
		end
		task.wait(5)
	end
end

const function refresh()
	next_send = os.clock() + math.max(StateConfig.webhook_interval, 1) * 60
	if StateConfig.webhook and not Tasks.Get("webhook") then
		Tasks.Add("webhook", loop)
	elseif not StateConfig.webhook then
		Tasks.Cancel("webhook")
	end
end

refresh()
Config.OnChange("webhook", refresh)
Config.OnChange("webhook_interval", function()
	next_send = os.clock() + math.max(StateConfig.webhook_interval, 1) * 60
end)

Config.OnChange("webhook_test", function()
	const notify = State.Notify
	if StateConfig.webhook_url == "" then
		if notify then
			notify("Webhook", "Set a Webhook URL first", { Type = "error" })
		end
		return
	end

	task.spawn(function()
		const ok = Webhook.SendTest()
		if notify then
			notify("Webhook", if ok then "Test webhook sent" else "Failed to send test webhook", {
				Type = if ok then "success" else "error",
			})
		end
	end)
end)

return nil
