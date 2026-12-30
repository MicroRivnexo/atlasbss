const Types = require("@s/types")
const UI = require("@s/ui_schema/builder")
const Amulets = require("@s/utils/constants/amulets")

const function build_schema(def: Amulets.AmuletDef): Types.SchemaTab
	const prefix = `amulet_{def.Id}_stat_`
	const folders: { Types.SchemaFolder } = {
		UI.Folder("Filter Mode", {
			UI.Dropdown("Match Mode", `amulet_{def.Id}_mode`, { "All Selected", "Any Selected" }, "All Selected"),
		}),
	}

	for _, stat in def.Stats do
		const switch_id = prefix .. stat.Key
		table.insert(
			folders,
			UI.Folder(stat.Label, {
				UI.Switch(stat.Label, switch_id, false),
				UI.Slider("Min", switch_id .. "_min", stat.Min, stat.Max, stat.DefaultMin, {
					Scale = true,
					Indent = true,
					ShowIf = { Id = switch_id },
				}),
				UI.Slider("Max", switch_id .. "_max", stat.Min, stat.Max, stat.DefaultMax, {
					Scale = true,
					Indent = true,
					ShowIf = { Id = switch_id },
				}),
			})
		)
	end

	return UI.Tab(`{def.Title} Filter`, "", folders)
end

const schemas: { [string]: Types.SchemaTab } = {}
for _, def in Amulets do
	schemas[def.Id] = build_schema(def)
end

return schemas
