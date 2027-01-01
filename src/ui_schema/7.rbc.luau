const UI = require("@s/ui_schema/builder")
const Field = require("@s/movement/field")

const RBC_UPGRADES = {
	"APM",
	"Autocomplete",
	"Bandwidth",
	"Base-15",
	"beeBay",
	"Blue Screen",
	"Bluetooth",
	"Botnet",
	"Bruteforce",
	"Client-Side",
	"Codec",
	"Commit",
	"Corrupt",
	"Credit",
	"Crypto",
	"DDoS",
	"Defragment",
	"Demarcate",
	"Dynamo",
	"Equalize",
	"Expansion",
	"F5",
	"Fission",
	"Fluid Simulation",
	"FOV",
	"Furnace",
	"GPU",
	"HDD",
	"Homepage",
	"Inject",
	"Invert",
	"Iterate",
	"Malware",
	"Monetize",
	"Multi-Core",
	"Multithread",
	"Network",
	"NFT",
	"Normalize",
	"Nullify",
	"Optimize",
	"Outsource",
	"Overclock",
	"Overfit: Blue",
	"Overfit: Red",
	"Overfit: White",
	"Pop-Up",
	"Proxy",
	"Pseudo-RNG",
	"RAM",
	"Reboot",
	"Refactor",
	"Respec: Blue",
	"Respec: Red",
	"Respec: White",
	"RGB",
	"Router",
	"Saturate",
	"Sharpen",
	"SSD: Blue",
	"SSD: Red",
	"SSD: White",
	"Stack Overflow",
	"Subscribe",
	"Synchronize",
	"The Cloud",
	"Torrent",
	"Trojan",
	"Virtual Pet",
	"Virus",
	"VPN",
	"White Noise",
	"Wifi",
}

return UI.Tab("RBC", "rbxassetid://113324128574355", {
	UI.Folder("Robo Bear Challenge", {
		UI.Switch("RBC Recommendations", "rbc_enabled", false, {
			Tooltip = "Show suggestions in the console while Autofarm is on. Party Cake has a separate Start button.",
		}),
		UI.Label("Advice only until you start a Party Cake session."),
		UI.Dropdown("Preset", "rbc_preset", {
			"Blue",
			"Red",
			"White",
		}, "Red"),
		UI.Dropdown("Drives To Buy (Inactive)", "rbc_buy_drives", {
			"Blue",
			"Red",
			"White",
			"Glitched",
		}, nil, { Drives = true, Multiple = true, Tooltip = "Not executed in observe-only mode." }),
		UI.Switch("Suggest Quit At Round (Advice only)", "rbc_quit_at_round", false, {
			Tooltip = "Logs a manual quit suggestion only; does not quit automatically.",
		}),
		UI.Switch(
			"Suggest Pause At Round (Advice only)",
			"rbc_disable_at_round",
			false,
			{ Tooltip = "Logs a manual pause suggestion only; leaves RBC Recommendations enabled." }
		),
		UI.Slider("Minimum Round", "rbc_disable_at_round_min", 4, 25, 15),
		UI.Switch("Suggest Robo Pass Check (Advice only)", "rbc_buy_pass", false, {
			Tooltip = "No automatic purchases are made.",
		}),
		UI.Slider("Purchase Cooldown (mins)", "rbc_pass_cooldown", 0, 120, 0),
		UI.Switch("Suggest 10x Precision (Advice only)", "rbc_precise", false, { Remote = true }),
		UI.Slider("Minimum Round (Precision)", "rbc_precise_min", 1, 15, 5),
		UI.Switch("Suggest Bee Reroll For Digital (Advice only)", "rbc_reroll_bees", false),
		UI.Slider("Maximum Rerolls (Bees)", "rbc_reroll_bees_max", 0, 5, 2),
		UI.Switch("Prioritize Gold Cogmowers (Advice only)", "rbc_gold_cog", true),
		UI.Slider("Maximum Round (Gold Cog)", "rbc_gold_cog_max", 1, 22, 6),
		UI.Switch("Auto Use Materials (Inactive)", "rbc_materials", false),
		UI.Button("Configure Materials (RBC)", "rbc_materials_open"),
		UI.Button("Configure Bee Priority", "rbc_beepriority_open"),
	}, { Enabled = true }),

	UI.Folder("Toys", {
		UI.Switch("Auto Boosters (Inactive)", "rbc_boosters", false),
		UI.Switch("Only Use Boosters During RBC (Inactive)", "rbc_booster_srbc", false, { Indent = true }), --todo check what this was
		UI.Slider("Minimum Round (Boosters)", "rbc_boosters_round", 1, 25, 20),
		UI.Switch("Auto Sticker Stacker (Inactive)", "rbc_stacker", false),
		UI.Switch("Only Use Stacker During RBC (Inactive)", "rbc_stacker_rbc", false, { Indent = true }), --todo check what this was
		UI.Slider("Minimum Round (Stacker)", "rbc_stacker_round", 1, 25, 20),
	}, { Enabled_D = true }),

	UI.Folder("Quest Settings", {
		UI.Dropdown(
			"Best Blue Field",
			"rbc_best_blue_field",
			nil,
			"None",
			{ Field = true, Start = "None", Width = 250, Values = Field.ListBlue }
		),
		UI.Dropdown(
			"Best Red Field",
			"rbc_best_red_field",
			nil,
			"None",
			{ Field = true, Start = "None", Width = 250, Values = Field.ListRed }
		),
		UI.Dropdown(
			"Best White Field",
			"rbc_best_white_field",
			nil,
			"None",
			{ Field = true, Start = "None", Width = 250, Values = Field.ListWhite }
		),
		UI.Dropdown("Goo Method (Inactive)", "rbc_goo_method", { "Passive", "Gumdrops" }, "Gumdrops"),
		UI.Switch("Prefer Homepage (Advice only)", "rbc_homepage", false),
		UI.Slider("Minimum Level (Homepage)", "rbc_homepage_min", 1, 10, 1),
		UI.Switch("Choose Highest Cog Quest (Advice only)", "rbc_highest_cog", false),
		UI.Switch("Allow Convert Quests (Advice only)", "rbc_cog_convert", false, { Indent = true }),
		UI.Slider("Maximum Round For Cog Quest", "rbc_cog_max_round", 1, 15, 9),

		UI.Switch("Suggest Reroll If Hive Color Not Met (Advice only)", "rbc_reroll_quests", false),
		UI.Slider("Minimum Round For Reroll", "rbc_reroll_quests_min", 4, 25, 10),
	}, { Right = true, Enabled_D = true }),

	UI.Folder("Upgrade Settings", {
		UI.Switch("Buy Extra Upgrades (Party Cake)", "rbc_cog_upgrades", false, {
			Tooltip = "Buy extra upgrades within your Cog budget and Max caps. Enable Only Listed Upgrades to restrict extras to your list.",
		}),
		UI.Switch("Suggest Upgrade Reroll (Advice only)", "rbc_reroll_upgrades", false),
		UI.Slider("Maximum Rerolls (Upgrades)", "rbc_reroll_upgrades_max", 0, 5, 2),
		UI.Switch("Only Listed Upgrades", "rbc_upgrades", false, {
			Tooltip = "Restrict extra purchases to your list. Quest purchases of Autocomplete and DDoS still take priority within the Cog budget.",
		}),
		UI.Button("Configure Upgrades (Stats & Filter)", "rbc_upgrades_open"),
		UI.Label("Selected upgrades: 0", "rbc_upgrade_summary"),
		UI.Dropdown("Quick Filter (All 73)", "rbc_upgrade_selected", RBC_UPGRADES, nil, { Multiple = true, Width = 250 }),
		UI.TextBox("Extra Upgrade Names (optional)", "rbc_upgrade_list", ""),
	}, { Right = true }),

	UI.Folder("Equipment Settings", {
		UI.Switch("Suggest Mask (Advice only)", "rbc_mask", false),
		UI.Slider("Minimum Round (Mask)", "rbc_mask_min_round", 4, 25, 5),
		UI.Dropdown(
			"Best Blue Mask",
			"rbc_blue_mask",
			{ "Diamond Mask", "Bubble Mask", "Demon Mask", "Fire Mask", "Gummy Mask", "Honey Mask" },
			"Diamond Mask",
			{ Width = 250 }
		),
		UI.Dropdown(
			"Best Red Mask",
			"rbc_red_mask",
			{ "Diamond Mask", "Bubble Mask", "Demon Mask", "Fire Mask", "Gummy Mask", "Honey Mask" },
			"Demon Mask",
			{ Width = 250 }
		),
		UI.Dropdown(
			"Best White Mask",
			"rbc_white_mask",
			{ "Diamond Mask", "Bubble Mask", "Demon Mask", "Fire Mask", "Gummy Mask", "Honey Mask" },
			"Gummy Mask",
			{ Width = 250 }
		),
		UI.Switch("Suggest Tool (Advice only)", "rbc_tool", false),
		UI.Slider("Minimum Round (Tool)", "rbc_tool_min_round", 4, 25, 4),
		UI.Dropdown(
			"Best Blue Tool",
			"rbc_blue_tool",
			{ "Dark Scythe", "Gummyballer", "Tide Popper", "Petal Wand" },
			"Tide Popper",
			{ Width = 250 }
		),
		UI.Dropdown(
			"Best Red Tool",
			"rbc_red_tool",
			{ "Dark Scythe", "Gummyballer", "Tide Popper", "Petal Wand" },
			"Dark Scythe",
			{ Width = 250 }
		),
		UI.Dropdown(
			"Best White Tool",
			"rbc_white_tool",
			{ "Dark Scythe", "Gummyballer", "Tide Popper", "Petal Wand" },
			"Gummyballer",
			{ Width = 250 }
		),
	}, { Right = true }),

	UI.Folder("Party Cake (Beesmas 2026)", {
		UI.Label("Status: Stopped", "rbc_cake_status"),
		UI.Label("Progress: Waiting for quest data", "rbc_cake_progress"),
		UI.Label("", "rbc_cake_rounds"),
		UI.Label("", "rbc_cake_quests"),
		UI.Label("", "rbc_cake_items"),
		UI.Label("", "rbc_cake_spent"),
		UI.Slider("Session Robo Pass Limit", "rbc_cake_pass_limit", 0, 50, 0),
		UI.Slider("Session Cog Spend Limit", "rbc_cake_cog_limit", 0, 5000, 0),
		UI.Switch("Allow Gumdrops For Goo", "rbc_cake_gumdrops", false),
		UI.Slider("Session Gumdrops Limit", "rbc_cake_gumdrops_limit", 0, 500, 0, { Indent = true }),
		UI.Button("Start Party Cake Session", "rbc_cake_start", {
			Confirm = function()
				const cfg = require("@s/core/config").State
				const gumdrops = if cfg.rbc_cake_gumdrops then cfg.rbc_cake_gumdrops_limit else 0
				return `Press again to allow up to {cfg.rbc_cake_pass_limit} Robo Passes, {cfg.rbc_cake_cog_limit} Cogs and {gumdrops} Gumdrops this session.`
			end,
		}),
		UI.Button("Stop Party Cake Session", "rbc_cake_stop"),
	}, { Enabled = true }),

	UI.Folder("Amulet Settings", {
		UI.Switch("Auto Cog Amulet (Inactive)", "amulet_cog", false),
		UI.Switch("Auto Keep Old (Inactive)", "amulet_cog_old", false),
		UI.Button("Configure Amulet (Cog)", "amulet_cog_open"),
	}, { Right = true }),
})
