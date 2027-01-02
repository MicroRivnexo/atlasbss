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

const Integrations = require("@s/integrations")
const Websocket = require("@s/integrations/websocket")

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

Config.OnChange("webhook_graph_test", function()
	const notify = State.Notify
	if StateConfig.webhook_graph_url == "" then
		if notify then
			notify("Webhook Graph", "Set a Graph Webhook URL first", { Type = "error" })
		end
		return
	end
	if not StateConfig.enable_websocket then
		if notify then
			notify("Webhook Graph", "Enable Websocket in Settings first", { Type = "error" })
		end
		return
	end
	Websocket.Send({ type = "graph_test" })
	if notify then
		notify("Webhook Graph", "Graph test requested via websocket", { Type = "info" })
	end
end)

Config.OnChange("dashboard_copy", function()
	const notify = State.Notify
	const url = Integrations.GetUrl("", "dashboard")
	const ok, err = pcall(setclipboard, url)
	if notify then
		notify("Dashboard", if ok then "Dashboard link copied" else `Copy failed: {err}`, {
			Type = if ok then "success" else "error",
		})
	end
end)

return nil
