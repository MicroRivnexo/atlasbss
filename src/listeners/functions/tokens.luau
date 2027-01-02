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
const ReplicatedStorage = require("@s/services").ReplicatedStorage
for _, decal in ReplicatedStorage.EggTypes:GetChildren() do
	if decal:IsA("Decal") then
		const id = asset_id(decal.Texture)
		if id then
			item_icons[id] = true
		end
	end
end

const beequips_folder = ReplicatedStorage:FindFirstChild("Beequips")
const beequip_types_mod = if beequips_folder then beequips_folder:FindFirstChild("BeequipTypes") else nil
if beequip_types_mod then
	const bt_ok, bt_list = pcall(function()
		const mod = require(beequip_types_mod) :: any
		return if type(mod) == "table" and type(mod.GetTypes) == "function"
			then debug.getupvalue(mod.GetTypes, 1)
			else mod
	end)
	if bt_ok and type(bt_list) == "table" then
		for _, beequip in bt_list do
			if type(beequip) == "table" then
				const id = asset_id(beequip.Icon)
				if id then
					item_icons[id] = true
				end
			end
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
const HIVE_GIFT_IDS: { [string]: boolean } = {
	["1874564120"] = true, -- Festive Gift
	["2652424740"] = true, -- Festive Blessing
	["2652364563"] = true, -- Beesmas Cheer
	["6299503651"] = true, -- Festive Nymph Blessing
}
local server_tick: NumberValue? = nil

const function remove_token(id: number, collected: boolean)
	const token = TokensIdMap[id]
	if not token then return end
	if collected then token.Collected = true end
	TokensIdMap[id] = nil
	token.Bucket1[id] = nil
	if token.Bucket2 then token.Bucket2[id] = nil end
end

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

		-- An ID can be reused before its first lifetime has elapsed.
		remove_token(id, false)
		-- Replayed spawns retain their original lifetime, even after joining
		-- a field. Use the same clock as CollectiblesAnimator.
		local remaining = dur
		if data.SpawnTime then
			server_tick = server_tick or workspace:FindFirstChild("ServerTick") :: NumberValue?
			if server_tick then
				remaining -= math.max(0, server_tick.Value - data.SpawnTime)
			end
		end

		const icon_id = asset_id(icon)
		if field_bucket and remaining > 0 then
			if icon_id and token_names[icon_id] == "Fetch" then
				Items.FetchToken = { Pos = pos, Time = os.clock() }
			end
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
				End = os.clock() + remaining,
				Bucket1 = bucket1,
				Bucket2 = bucket2,
				Buff = if icon_id then buff_tokens[icon_id] else nil,
			}
		end

		if
			not StateConfig.hide_tokens
			or (StateConfig.hide_honey_tokens and icon_id ~= HONEY_ID)
			or (StateConfig.convert_festive_gift and icon_id and HIVE_GIFT_IDS[icon_id])
		then
			return original(name, data)
		end
	elseif name == "Collect" then
		const data = t :: Types.TokenCollectData
		remove_token(data.ID, true)
	elseif name == "Destroy" and type(t) == "number" then
		remove_token(t, false)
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
