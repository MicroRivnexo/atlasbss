const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const StateFollow = require("@s/features/follow")

const Walk = require("@s/movement/walk")
const FarmParticle = require("@s/movement").FarmParticle
const Hit = require("@s/utils/hit")

const Remotes = require("@s/remotes")
const Event = Remotes.Event
const Cache = Remotes.Cache

const SPRINKLER_POSITIONS: { [string]: { Vector3 }? } = {
	["Silver Soakers"] = {
		Vector3.new(-12, 0, -12),
		Vector3.new(12, 0, 12),
	},
	["Golden Gushers"] = {
		Vector3.new(12, 0, -12),
		Vector3.new(-16, 0, -12),
		Vector3.new(0, 0, 12),
	},
	["Diamond Drenchers"] = {
		Vector3.new(-16, 0, 0),
		Vector3.new(16, 0, 0),
		Vector3.new(0, 0, 16),
		Vector3.new(0, 0, -16),
	},
}

const SPRINKLER_RETRY_COOLDOWN = 5
const UNCONFIRMED_RETRY_COOLDOWN = 60
local last_sprinkler_type: string? = nil
local last_sprinkler_char: any = nil
local last_sprinkler_field: string? = nil
local sprinkler_retry_at = 0
local sent: { [number]: boolean } = {}
local partial_until = 0
local unconfirmed = false
local last_single: Vector3? = nil

const function clear_pattern()
	table.clear(sent)
	partial_until = 0
	unconfirmed = false
end

Manager.Add("sprinklers", function(context)
	const field = State.FieldName
	const field_pos = State.FieldPosition

	if not field or not field_pos then
		return true
	end

	const sprinkler = Cache().EquippedSprinkler
	const character = State.Character
	const root, humanoid = State.Root, State.Humanoid
	const single = if context.OneSprinkler then context.Origin else nil
	if sprinkler ~= last_sprinkler_type or character ~= last_sprinkler_char or field ~= last_sprinkler_field or single ~= last_single then
		last_sprinkler_type = sprinkler
		last_sprinkler_char = character
		last_sprinkler_field = field
		last_single = single
		State.SprinklersField = nil
		sprinkler_retry_at = 0
		clear_pattern()
	elseif partial_until > 0 and os.clock() >= partial_until then
		clear_pattern()
	end

	if os.clock() < sprinkler_retry_at then
		return true
	end

	const follow_only = StateConfig.follow ~= "None" and StateConfig.follow_sprinkler_only
	if State.SprinklersField == field or follow_only and StateFollow.Field ~= field then
		return true
	end
	local positions: { Vector3 }

	if context.OneSprinkler and context.Origin then
		positions = { context.Origin }
	elseif sprinkler == "The Supreme Saturator" or sprinkler == "Basic Sprinkler" then
		positions = { field_pos }
	else
		-- stylua: ignore start
		const offsets = if sprinkler then SPRINKLER_POSITIONS[sprinkler] else nil
		if not offsets then return true end
		-- stylua: ignore end

		positions = {}
		for i, offset in offsets do
			positions[i] = field_pos + offset
		end
	end

	const function current(): boolean
		return not context.Cancelled and not context.Cancelled2 and State.Character == character
			and State.Root == root and State.Humanoid == humanoid
			and State.FieldName == field and StateConfig.autofarm ~= false and Cache().EquippedSprinkler == sprinkler
	end

	const count = #positions
	local skipped = false
	for i, pos in positions do
		if sent[i] then continue end
		if context.Avoid and Hit(context.Avoid, root.Position, pos) then
			skipped = true
			continue
		end
		if not current() or not FarmParticle(pos, 4) then
			return false
		end

		task.wait(0.1)
		if not current() then return false end
		if i > 1 then
			Walk.Jump()
			task.wait(0.2)
			if not current() then return false end
		end

		if Walk.WaitUntilLanded(character, humanoid) == false or not current() then
			return false
		end

		const ok, res = pcall(Event.PlayerActivesCommand, {
			Name = "Sprinkler Builder",
		})
		if not ok or res == false then
			sprinkler_retry_at = os.clock() + SPRINKLER_RETRY_COOLDOWN
			return false
		end
		sent[i] = true
		partial_until = os.clock() + UNCONFIRMED_RETRY_COOLDOWN
		if res == nil then unconfirmed = true end

		if i < count then
			task.wait(0.8)
		end
	end

	if skipped then return true end
	if unconfirmed then
		sprinkler_retry_at = os.clock() + UNCONFIRMED_RETRY_COOLDOWN
		clear_pattern()
		return true
	end

	clear_pattern()
	State.SprinklersField = field
	return true
end, true, { "ComboField", "NoFarm", "SkipSprinklers" })
return nil
