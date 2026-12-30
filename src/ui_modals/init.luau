const CreateSettings = require("@s/ui_modals/settings")
const AmuletSchemas = require("@s/ui_modals/schema/amulets")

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

	AmuletKB = CreateSettings(AmuletSchemas.kb, "Accept amulet only if selected stats fall in Min-Max."),
	AmuletSnail = CreateSettings(AmuletSchemas.snail, "Accept amulet only if selected stats fall in Min-Max."),
	AmuletAnt = CreateSettings(AmuletSchemas.ant, "Accept amulet only if selected stats fall in Min-Max."),
	AmuletCog = CreateSettings(AmuletSchemas.cog, "Accept amulet only if selected stats fall in Min-Max."),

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
