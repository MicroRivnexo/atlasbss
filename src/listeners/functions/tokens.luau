const Types = require("@s/types")
const StateConfig = require("@s/core/config").State

const FindField = require("@s/movement/field").Find
const BearMorphIcons = require("@s/utils/constants/bear_morph")

const AbilityTokens = require("@s/utils/constants/priority/duped")
const PriorityTokens = require("@s/utils/constants/priority/tokens")

const StateHooks = require("@s/listeners/state")
const Hooks = StateHooks.List
const Items = StateHooks.Items

const Fields = Items.Field
const TokensIdMap = Items.TokensIdMap
const TaskPrioTokens = Items.TaskPrioTokens
const TokenGoals = require("@s/features/quests").State.TokenGoals

const function asset_id(icon: unknown): string?
	if type(icon) ~= "string" then
		return nil
	end
	return string.match(icon, "%d+")
end

const token_names: { [string]: string? } = {}
for _, list in { AbilityTokens, PriorityTokens.Ability, PriorityTokens.Loot, PriorityTokens.Treats } do
	for _, token in list do
		const id = asset_id(token.Icon)
		if id then
			token_names[id] = token.Name
		end
	end
end

const icon_to_morph: { [string]: boolean? } = {}
for _, icon in BearMorphIcons do
	const id = asset_id(icon)
	if id then
		icon_to_morph[id] = true
	end
end

const item_icons: { [string]: boolean? } = {}
for _, decal in require("@s/services").ReplicatedStorage.EggTypes:GetChildren() do
	if decal:IsA("Decal") then
		const id = asset_id(decal.Texture)
		if id then
			item_icons[id] = true
		end
	end
end

const buff_tokens: { read [string]: string? } = {
	["1629649299"] = "Focus",
	["1472256444"] = "Baby Love",
	["4097473201"] = "Dark Heat",
	["253828517"] = "Melody",
	["4528208186"] = "Flame Fuel",
	["8173559749"] = "Precision",
	["1442859163"] = "Red Boost",
	["1442863423"] = "Blue Boost",
}

const HONEY_ID = "1472135114"
const TREAT_ID = "2028574353"
const TOKEN_LINK_ID = "1629547638"

const Events = require("@s/remotes").Events
const func = getconnections(Events.CollectibleEvent.OnClientEvent)[1].Function
local original: (...unknown) -> ...unknown

const function on_event(name: string, t: unknown): ...unknown
	if name == "Spawn" then
		const data = t :: Types.TokenSpawnData
		const dur, pos, id, icon = data.Dur, data.Pos, data.ID, data.Icon
		const rainbow = data.Rainbow

		if not dur or not pos or not id or not icon then
			return original(name, data)
		end

		const field = FindField(pos) or "None"
		const field_bucket = Fields[field]

		if field_bucket then
			const icon_id = asset_id(icon)
			local bucket1: { [number]: any } = field_bucket.Token
			local bucket2: { [number]: any }?
			local value: any = pos

			if icon_id == HONEY_ID or icon_id == TREAT_ID then
				const goal = if icon_id == HONEY_ID then "Honey" else "Treat"
				bucket1 = if StateConfig.quest_enabled and StateConfig.quest_pollen and TokenGoals[goal]
					then field_bucket.PriorityToken else field_bucket.TreatToken
			elseif icon_id == TOKEN_LINK_ID then
				bucket1 = field_bucket.TokenLink
			elseif rainbow then
				bucket1 = field_bucket.PriorityToken
				bucket2 = field_bucket.Sticker
			elseif icon_id and icon_to_morph[icon_id] then
				bucket1 = field_bucket.PriorityToken
			else
				const buff_name = if icon_id then buff_tokens[icon_id] else nil
				local token_name = if icon_id then token_names[icon_id] else nil

				if token_name and (StateConfig.priority_tokens[token_name] or TaskPrioTokens[token_name]) then
					bucket1 = field_bucket.PriorityToken
				elseif buff_name then
					bucket1 = field_bucket.BuffToken
					value = { Pos = pos, Name = buff_name }
				end

				if icon_id and item_icons[icon_id] then
					bucket2 = field_bucket.ItemToken
				end
			end

			bucket1[id] = value
			if bucket2 then
				bucket2[id] = pos
			end

			TokensIdMap[id] = {
				End = os.clock() + dur,
				Bucket1 = bucket1,
				Bucket2 = bucket2,
			}
		end

		if not StateConfig.hide_tokens or StateConfig.hide_honey_tokens and asset_id(icon) ~= HONEY_ID then
			return original(name, data)
		end
	elseif name == "Collect" then
		const data = t :: Types.TokenCollectData
		const id = data.ID
		const token = TokensIdMap[id]

		if token then
			TokensIdMap[id] = nil
			token.Bucket1[id] = nil

			const bucket2 = token.Bucket2
			if bucket2 then
				bucket2[id] = nil
			end
		end
	end

	if name ~= "Spawn" then
		return original(name, t)
	end
end

if func then
	original = hookfunction(func, newcclosure(on_event))
	Hooks[func] = true
end
return true
