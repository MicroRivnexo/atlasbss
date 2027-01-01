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
	const load_id = `amulet_{id}_load_preset`

	const function update_preview()
		const ev = Config.GetEvents(preview_id)
		if not ev or not ev.Update then
			return
		end
		const preset = tostring(Config.Values[preset_id] or "Custom")
		const quality = tostring(Config.Values[quality_id] or "Good")
		ev.Update(Amulets.FormatPreset(def, preset, quality))
	end

	const function load_preset_into_custom()
		const preset = tostring(Config.Values[preset_id] or "Custom")
		const rules = def.PresetRules[preset]
		if not rules then
			return
		end

		const quality = tostring(Config.Values[quality_id] or "Good")

		if id == "kb" then
			-- Reset KB slots before loading preset
			Config.Set("amulet_kb_stat_convert_rate", false)
			Config.Set("amulet_kb_slot_attack", "Any")
			Config.Set("amulet_kb_slot_attack_req", true)
			Config.Set("amulet_kb_slot_field1", "Any")
			Config.Set("amulet_kb_slot_field2", "Any")

			const key_to_attack: { [string]: string } = {
				bee_attack = "Bee Attack",
				blue_bee_attack = "Blue Bee Attack",
				red_bee_attack = "Red Bee Attack",
			}
			const key_to_field: { [string]: string } = {
				mushroom = "Mushroom Field",
				blue_flower = "Blue Flower Field",
				clover = "Clover Field",
				strawberry = "Strawberry Field",
				bamboo = "Bamboo Field",
			}

			local field_slot = 1
			for _, rule in rules do
				const key = if rule.AnyOf then rule.AnyOf[1] else rule.Key
				const s = if key then def.ByKey[key] else nil
				if not s then
					continue
				end
				const min_val = Amulets.Threshold(s, quality)
				if key == "convert_rate" then
					Config.Set("amulet_kb_stat_convert_rate", true)
					Config.Set("amulet_kb_stat_convert_rate_min", min_val)
					Config.Set("amulet_kb_stat_convert_rate_max", s.Max)
				elseif key_to_attack[key] then
					Config.Set("amulet_kb_slot_attack", key_to_attack[key])
					Config.Set("amulet_kb_slot_attack_req", min_val >= 1)
				elseif key_to_field[key] and field_slot <= 2 then
					Config.Set(`amulet_kb_slot_field{field_slot}`, key_to_field[key])
					Config.Set(`amulet_kb_slot_field{field_slot}_min`, min_val)
					field_slot += 1
				end
			end
		else
			const prefix = `amulet_{id}_stat_`
			Config.Set(`amulet_{id}_mode`, "All Selected")
			for _, s in def.Stats do
				Config.Set(prefix .. s.Key, false)
			end
			for _, rule in rules do
				const key = if rule.AnyOf then rule.AnyOf[1] else rule.Key
				const s = if key then def.ByKey[key] else nil
				if not s then
					continue
				end
				Config.Set(prefix .. s.Key, true)
				if (s.Max - s.Min) > 1 then
					Config.Set(prefix .. s.Key .. "_min", Amulets.Threshold(s, quality))
					Config.Set(prefix .. s.Key .. "_max", s.Max)
				end
			end
		end

		Config.Set(preset_id, "Custom")
		update_preview()
	end

	Config.OnChange(preset_id, update_preview)
	Config.OnChange(quality_id, update_preview)
	Config.OnChange(load_id, load_preset_into_custom)
	return update_preview
end

return {
	--no ui schema
	Changelogs = require("@s/ui_modals/changelogs"),

	DupedTokens = require("@s/ui_modals/duped_tokens"),
	PriorityTokens = require("@s/ui_modals/priority_tokens"),

	Materials = require("@s/ui_modals/materials"),
	MemoryMatch = require("@s/ui_modals/memory_match"),
	RBCUpgrades = require("@s/ui_modals/rbc_upgrades"),
	Stickers = require("@s/ui_modals/stickers"),

	Blooms = CreateSettings(require("@s/ui_modals/schema/blooms")),
	BearPriority = CreateSettings(
		require("@s/ui_modals/schema/bear_priority"),
		"Higher number = higher quest priority."
	),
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
		require("@s/ui_modals/schema/bear_priority"),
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
