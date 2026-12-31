const Types = require("@s/types")
const UI = require("@s/ui_schema/builder")
const Amulets = require("@s/utils/constants/amulets")

const function build_kb_custom_folders(preset_id: string): { Types.SchemaFolder }
	const show_custom = { Id = preset_id, Value = "Custom" }

	return {
		UI.Folder("Slot 1: Convert Rate (Guaranteed)", {
			UI.Label("— Slot 1: Convert Rate (Guaranteed) —"),
			UI.Switch("Check Convert Rate %", "amulet_kb_stat_convert_rate", false),
			UI.Slider("Min %", "amulet_kb_stat_convert_rate_min", 25, 100, 75, {
				Scale = true,
				Indent = true,
				ShowIf = { Id = "amulet_kb_stat_convert_rate" },
			}),
			UI.Slider("Max %", "amulet_kb_stat_convert_rate_max", 25, 100, 100, {
				Scale = true,
				Indent = true,
				ShowIf = { Id = "amulet_kb_stat_convert_rate" },
			}),
		}, { ShowIf = show_custom }),

		UI.Folder("Slot 2: Attack (pick 1)", {
			UI.Label("— Slot 2: Attack (pick 1) —"),
			UI.Dropdown("Attack Stat", "amulet_kb_slot_attack", Amulets.KBAttacks, "Any"),
			UI.Switch("Require +1 Attack (if stat selected)", "amulet_kb_slot_attack_req", true, {
				Indent = true,
			}),
		}, { ShowIf = show_custom }),

		UI.Folder("Slot 3: Field 1 (pick 1)", {
			UI.Label("— Slot 3: Field 1 (pick 1) —"),
			UI.Dropdown("Field", "amulet_kb_slot_field1", Amulets.KBFields, "Any"),
			UI.Slider("Min %", "amulet_kb_slot_field1_min", 20, 100, 75, {
				Scale = true,
				Indent = true,
			}),
		}, { ShowIf = show_custom }),

		UI.Folder("Slot 4: Field 2 (pick 1)", {
			UI.Label("— Slot 4: Field 2 (pick 1) —"),
			UI.Dropdown("Field", "amulet_kb_slot_field2", Amulets.KBFields, "Any"),
			UI.Slider("Min %", "amulet_kb_slot_field2_min", 20, 100, 75, {
				Scale = true,
				Indent = true,
			}),
		}, { ShowIf = show_custom }),
	}
end

const function build_grouped_custom_folders(def: Amulets.AmuletDef, preset_id: string): { Types.SchemaFolder }
	const show_custom = { Id = preset_id, Value = "Custom" }
	const prefix = `amulet_{def.Id}_stat_`

	const folders: { Types.SchemaFolder } = {
		UI.Folder("Custom Mode", {
			UI.Dropdown("Match Mode", `amulet_{def.Id}_mode`, { "All Selected", "Any Selected" }, "All Selected"),
		}, { ShowIf = show_custom }),
	}

	const group_order: { string } = {}
	const groups: { [string]: { Types.SchemaItem? } } = {}

	for _, stat in def.Stats do
		if not groups[stat.Group] then
			groups[stat.Group] = {}
			table.insert(group_order, stat.Group)
		end

		const switch_id = prefix .. stat.Key
		const items = groups[stat.Group]
		const is_binary = (stat.Max - stat.Min) <= 1
		const range_text = if is_binary then "[+1]" else `[{stat.Min}-{stat.Max}]`
		table.insert(items, UI.Switch(`{stat.Label} {range_text}`, switch_id, false))
		if not is_binary then
			table.insert(
				items,
				UI.Slider("Min", switch_id .. "_min", stat.Min, stat.Max, stat.DefaultMin, {
					Scale = true,
					Indent = true,
					ShowIf = { Id = switch_id },
				})
			)
			table.insert(
				items,
				UI.Slider("Max", switch_id .. "_max", stat.Min, stat.Max, stat.DefaultMax, {
					Scale = true,
					Indent = true,
					ShowIf = { Id = switch_id },
				})
			)
		end
	end

	for _, group_name in group_order do
		const items = groups[group_name]
		table.insert(items, 1, UI.Label(`— {group_name} —`))
		table.insert(folders, UI.Folder(group_name, items, { ShowIf = show_custom }))
	end

	return folders
end

const function build_schema(def: Amulets.AmuletDef): Types.SchemaTab
	const preset_id = `amulet_{def.Id}_preset`
	const quality_id = `amulet_{def.Id}_quality`
	const preview_id = `amulet_{def.Id}_preset_preview`
	const load_id = `amulet_{def.Id}_load_preset`

	const folders: { Types.SchemaFolder } = {
		UI.Folder("Preset", {
			UI.Dropdown("Profile", preset_id, def.Presets, "Custom"),
			UI.Dropdown("Quality (for presets)", quality_id, { "Any", "Good", "Godroll" }, "Good", {
				Tooltip = "Any = minimum possible, Good = ~70% of max, Godroll = ~90% of max",
			}),
			UI.Button("Load Preset into Custom", load_id, {
				Tooltip = "Copies the selected preset & quality into Custom so you can edit individual stats",
			}),
			UI.Label("Mode: Custom — edit slots/stats below (wiki ranges shown in [min-max]).", preview_id),
		}),
	}

	const custom_folders = if def.Id == "kb"
		then build_kb_custom_folders(preset_id)
		else build_grouped_custom_folders(def, preset_id)

	for _, folder in custom_folders do
		table.insert(folders, folder)
	end

	return UI.Tab(`{def.Title} Filter`, "", folders)
end

const schemas: { [string]: Types.SchemaTab } = {}
for _, def in Amulets.List do
	schemas[def.Id] = build_schema(def)
end

return schemas
