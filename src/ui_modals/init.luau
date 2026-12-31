const Config = require("@s/core/config")
const CreateSettings = require("@s/ui_modals/settings")
const AmuletSchemas = require("@s/ui_modals/schema/amulets")
const Amulets = require("@s/utils/constants/amulets")

const function make_amulet_preview(id: string): () -> ()
	local target_def: Amulets.AmuletDef? = nil
	for _, def in Amulets.List do
		if def.Id == id then
			target_def = def
			break
		end
	end
	const def = assert(target_def)
	const preset_id = `amulet_{id}_preset`
	const quality_id = `amulet_{id}_quality`
	const preview_id = `amulet_{id}_preset_preview`

	const function update_preview()
		const ev = Config.GetEvents(preview_id)
		if not ev or not ev.Update then
			return
		end
		const preset = tostring(Config.Values[preset_id] or "Custom")
		const quality = tostring(Config.Values[quality_id] or "Good")
		ev.Update(Amulets.FormatPreset(def, preset, quality))
	end

	Config.OnChange(preset_id, update_preview)
	Config.OnChange(quality_id, update_preview)
	return update_preview
end

return {
	--no ui schema
	Changelogs = require("@s/ui_modals/changelogs"),

	DupedTokens = require("@s/ui_modals/duped_tokens"),
	PriorityTokens = require("@s/ui_modals/priority_tokens"),

	Materials = require("@s/ui_modals/materials"),
	MemoryMatch = require("@s/ui_modals/memory_match"),
	Stickers = require("@s/ui_modals/stickers"),

	Blooms = CreateSettings(require("@s/ui_modals/schema/blooms")),
	Lobs = CreateSettings(require("@s/ui_modals/schema/lobs")),
	Petals = CreateSettings(require("@s/ui_modals/schema/petals")),
	Smiley = CreateSettings(
		require("@s/ui_modals/schema/smiley"),
		"Will always collect if smiley expires in less than 6 seconds"
	),

	AmuletKB = CreateSettings(
		AmuletSchemas.kb,
		"Accept amulet only if selected stats fall in Min-Max.",
		make_amulet_preview("kb")
	),
	AmuletSnail = CreateSettings(
		AmuletSchemas.snail,
		"Accept amulet only if selected stats fall in Min-Max.",
		make_amulet_preview("snail")
	),
	AmuletAnt = CreateSettings(
		AmuletSchemas.ant,
		"Accept amulet only if selected stats fall in Min-Max.",
		make_amulet_preview("ant")
	),
	AmuletCog = CreateSettings(
		AmuletSchemas.cog,
		"Accept amulet only if selected stats fall in Min-Max.",
		make_amulet_preview("cog")
	),

	Schemas = {
		AmuletSchemas.kb,
		AmuletSchemas.snail,
		AmuletSchemas.ant,
		AmuletSchemas.cog,
		require("@s/ui_modals/schema/blooms"),
		require("@s/ui_modals/schema/duped_tokens"),
		require("@s/ui_modals/schema/lobs"),
		require("@s/ui_modals/schema/materials"),
		require("@s/ui_modals/schema/memory_match"),
		require("@s/ui_modals/schema/petals"),
		require("@s/ui_modals/schema/priority_tokens"),
		require("@s/ui_modals/schema/smiley"),
		require("@s/ui_modals/schema/stickers"),
	},
}
