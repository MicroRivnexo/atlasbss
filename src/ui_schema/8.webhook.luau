const UI = require("@s/ui_schema/builder")

return UI.Tab("Webhook", "rbxassetid://10723426722", {
	UI.Folder("Webhook", {
		UI.Switch("Enable Webhook", "webhook", false),
		UI.TextBox("Webhook URL", "webhook_url", ""), --todo add guide with images on how to get webhook url
		UI.Slider("Webhook Interval (minutes)", "webhook_interval", 1, 60, 5),
		UI.Button("Send Test", "webhook_test"),
	}, { Enabled = true }),

	UI.Folder("Webhook Settings", {
		UI.Switch("Send Balloon Pollen", "webhook_balloon", true),
		UI.Switch("Send Nectars", "webhook_nectars", true),
		UI.Switch("Send Planters", "webhook_planters", true),
		UI.Switch("Send Items", "webhook_items", true),
		UI.Switch("Send Console", "webhook_console", false),
		UI.Switch("Send Quest Done", "webhook_quest_done", false),
		UI.Switch("Send Stickers", "webhook_stickers", false),
		UI.Switch("Send Beequips", "webhook_beequips", false),
		UI.Switch("Send Digital Bee Drives", "webhook_drives", true),
		UI.Switch("Send Dapper Bear Shop", "webhook_dappershop", true),
		UI.Switch("Send Disconnect", "webhook_disconnect", false),
		UI.TextBox("Disconnect Ping ID", "webhook_disconnect_id", ""),
	}, { Right = true, Enabled_D = true }),

	UI.Folder("Graph Settings", {
		UI.Switch("Enabled", "webhook_graph", false, {
			Tooltip = "Independent from the main Enable Webhook switch.",
		}),
		UI.TextBox("Webhook URL", "webhook_graph_url", ""),
		UI.Button("Send Test (Graph)", "webhook_graph_test"),
	}),

	UI.Folder("Dashboard", {
		UI.Label("Gumtune - updates every 4 minutes"),
		UI.Label("Status: Off", "dashboard_status"),
		UI.TextBox("API Key", "dashboard_key", ""),
		UI.Switch("Enable Dashboard", "dashboard", false, {
			ConfirmOn = "Enable",
			Confirm = "Register your Roblox account if needed, and share ID, name, stats, badges, quests, inventory, hive, sticker index and disconnect status with gumtune.net for this session? Press again to allow.",
			Tooltip = "Off on profile load. Your key is saved in the local profile. Anonymous Mode does not hide your account from Gumtune.",
		}),
		UI.Button("Sync Now", "dashboard_sync"),
		UI.Button("Copy Link", "dashboard_copy"),
	}),
})
