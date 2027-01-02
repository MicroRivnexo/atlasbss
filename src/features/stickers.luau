const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Config = require("@s/core/config")

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const SecureCall = require("@s/remotes/secure_call")
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")

const STACK_COOLDOWN = 60
const DISCARD_COOLDOWN = 10

local next_stack = 0
local next_discard = 0
local discard_revision = 0
local stack_revision = 0

const function bump_discard_revision()
	discard_revision += 1
end

const function bump_stack_revision()
	stack_revision += 1
end

Config.OnChange("autofarm", function()
	bump_discard_revision()
	bump_stack_revision()
end)
Config.OnChange("stacker_discard", bump_discard_revision)
Config.OnChange("discard_stickers", bump_discard_revision)
Config.OnChange("stacker", bump_stack_revision)
Config.OnChange("stacker_tickets", bump_stack_revision)
Config.OnChange("stacker_stickers", bump_stack_revision)

const function ResetTimers()
	next_stack = 0
	next_discard = 0
	bump_discard_revision()
	bump_stack_revision()
end

const function is_protected(name: string): boolean
	return string.find(name, "Star Sign", 1, true) ~= nil or string.find(name, "Cub Skin", 1, true) ~= nil
end

const function has_any_selected(map: { [string]: boolean? }): boolean
	for _, enabled in map do
		if enabled then
			return true
		end
	end
	return false
end

const function get_sticker_stack_module(): any
	return require(ReplicatedStorage.StickerStack) :: any
end

const function move_to_stacker(): boolean
	const toy = workspace.Toys:FindFirstChild("Sticker Stack")
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	if not toy or not platform or not platform:IsA("BasePart") then
		return false
	end

	return Movement.Move(platform.Position, "Sticker Stack")
end

const function is_sticker_stack_active(data: any, stack_mod: any?): (boolean, string?)
	const tile = if Remotes.GetBuffTile then Remotes.GetBuffTile("Sticker Stack") else nil
	if tile ~= nil then
		const now = workspace:GetServerTimeNow()
		const start = tile.TimerStart
		const dur = tile.TimerDur
		if
			type(start) == "number"
			and start == start
			and type(dur) == "number"
			and dur == dur
			and dur > 0
			and now >= start
			and now - start >= dur
		then
			-- Buff tile has expired; still fall through to IsOffCooldown below.
		else
			return true, "Sticker Stack buff already active"
		end
	elseif Remotes.GetBuffInfo and Remotes.GetBuffInfo("Sticker Stack") ~= nil then
		return true, "Sticker Stack buff already active"
	end

	if stack_mod and type(stack_mod.IsOffCooldown) == "function" then
		const cd_ok, off_cd = pcall(SecureCall, stack_mod.IsOffCooldown, ReplicatedStorage.StickerStack, data)
		if not cd_ok or type(off_cd) ~= "boolean" then
			return true, "failed to verify Sticker Stack cooldown"
		end
		if not off_cd then
			return true, "Sticker Stack is on cooldown"
		end
	end

	return false, nil
end

const function can_continue_stack(
	rev: number,
	profile: string,
	ctx: any,
	is_tickets: boolean,
	sticker_map_ref: { [string]: boolean? }?,
	sticker_name: string?,
	stack_mod: any?
): boolean
	if
		not State.Active
		or not StateConfig.autofarm
		or not StateConfig.stacker
		or ctx.Cancelled
		or stack_revision ~= rev
		or State.ActiveConfig ~= profile
		or State.Humanoid.Health <= 0
		or State.Bees < 15
	then
		return false
	end

	const fresh_data = Remotes.Cache() :: any
	const stack_active = is_sticker_stack_active(fresh_data, stack_mod)
	if stack_active then
		return false
	end
	if is_tickets then
		return StateConfig.stacker_tickets == true
			and type(fresh_data.Eggs) == "table"
			and (fresh_data.Eggs.Ticket or 0) >= 25
	end

	return sticker_map_ref ~= nil
		and StateConfig.stacker_stickers == sticker_map_ref
		and sticker_name ~= nil
		and sticker_map_ref[sticker_name] == true
		and not is_protected(sticker_name)
end

const function is_sticker_discardable(sticker: any): (boolean, string?)
	if type(sticker) ~= "table" and type(sticker) ~= "userdata" then
		return false, "invalid sticker object"
	end

	if type(sticker.GetCosmeticType) == "function" then
		const ok, cosmetic = pcall(SecureCall, sticker.GetCosmeticType, ReplicatedStorage.StickerStack, sticker)
		if not ok then
			return false, `failed to read cosmetic type: {tostring(cosmetic)}`
		end
		if type(cosmetic) ~= "string" or cosmetic == "" then
			return false, "invalid cosmetic type"
		end
		if is_protected(cosmetic) then
			return false, "protected cosmetic"
		end
	end

	if type(sticker.IsPlaced) == "function" then
		const ok, placed = pcall(SecureCall, sticker.IsPlaced, ReplicatedStorage.StickerStack, sticker)
		if not ok or type(placed) ~= "boolean" then
			return false, "could not verify placement state"
		end
		if placed then
			return false, "placed"
		end
		if sticker.CanvasID ~= nil and sticker.CanvasID ~= 0 then
			return false, "conflicting placement data"
		end
		return true, nil
	elseif sticker.CanvasID ~= nil then
		if sticker.CanvasID ~= 0 then
			return false, "placed or invalid CanvasID"
		end
		return true, nil
	end

	-- Neither IsPlaced nor CanvasID is present; cannot prove sticker is unplaced
	return false, "unknown placement state"
end

const function Stack(): boolean
	if
		not State.Active
		or not StateConfig.autofarm
		or not StateConfig.stacker
		or State.Context.Cancelled
		or State.Humanoid.Health <= 0
		or State.Bees < 15
		or os.clock() < next_stack
	then
		return false
	end

	const data = Remotes.Cache() :: any
	const console = assert(State.Console)
	const mod_ok, stack_mod = pcall(get_sticker_stack_module)
	const safe_mod = if mod_ok and stack_mod then stack_mod else nil

	const stack_active, stack_reason = is_sticker_stack_active(data, safe_mod)
	if stack_active then
		if stack_reason and stack_reason ~= "Sticker Stack buff already active" then
			console.Warn("Sticker Stacker skipped:", stack_reason)
		end
		return false
	end

	next_stack = os.clock() + STACK_COOLDOWN
	const rev = stack_revision
	const profile = State.ActiveConfig
	const ctx = State.Context
	const sticker_map_ref = StateConfig.stacker_stickers

	if type(sticker_map_ref) == "table" and has_any_selected(sticker_map_ref) then
		local files_ok = false
		local files: any = nil
		if safe_mod then
			files_ok, files = pcall(SecureCall, safe_mod.GetDonatableStickerFiles, ReplicatedStorage.StickerStack, data)
		end
		if not safe_mod or not files_ok or type(files) ~= "table" then
			console.Warn("Sticker Stacker skipped: failed to read donatable sticker list")
			return false
		end

		local had_uncertain = false
		for _, file in files do
			if
				not State.Active
				or not StateConfig.autofarm
				or not StateConfig.stacker
				or ctx.Cancelled
				or stack_revision ~= rev
				or State.ActiveConfig ~= profile
			then
				return false
			end
			if type(file) ~= "table" and type(file) ~= "userdata" then
				had_uncertain = true
				continue
			end
			if type(file.GetTypeName) ~= "function" then
				had_uncertain = true
				continue
			end
			const name_ok, type_name = pcall(SecureCall, file.GetTypeName, ReplicatedStorage.StickerStack, file)
			if not name_ok or type(type_name) ~= "string" then
				had_uncertain = true
				continue
			end
			if not is_protected(type_name) and sticker_map_ref[type_name] then
				const discardable, skip_reason = is_sticker_discardable(file)
				if discardable then
					if not move_to_stacker() then
						return false
					end
					if not can_continue_stack(rev, profile, ctx, false, sticker_map_ref, type_name, safe_mod) then
						return false
					end
					const re_name_ok, fresh_name = pcall(SecureCall, file.GetTypeName, ReplicatedStorage.StickerStack, file)
					if not re_name_ok or fresh_name ~= type_name then
						return false
					end
					const re_ok, re_reason = is_sticker_discardable(file)
					if not re_ok then
						console.Warn("Sticker Stacker aborted before activate:", type_name, tostring(re_reason))
						return false
					end
					const re_files_ok, fresh_files = pcall(
						SecureCall,
						safe_mod.GetDonatableStickerFiles,
						ReplicatedStorage.StickerStack,
						Remotes.Cache() :: any
					)
					if not re_files_ok or type(fresh_files) ~= "table" or not table.find(fresh_files, file) then
						return false
					end
					console.Status(nil, `Activating Sticker Stacker ({type_name})`)
					Remotes.Event.StickerStackActivate(file)
					return true
				elseif skip_reason ~= "placed" and skip_reason ~= "protected cosmetic" then
					had_uncertain = true
				end
			end
		end

		if had_uncertain then
			console.Warn("Sticker Stacker skipped: uncertain sticker state (refusing Ticket fallback)")
			return false
		end
	end

	if can_continue_stack(rev, profile, ctx, true, nil, nil, safe_mod) then
		if not move_to_stacker() then
			return false
		end
		if not can_continue_stack(rev, profile, ctx, true, nil, nil, safe_mod) then
			return false
		end
		console.Status(nil, "Activating Sticker Stacker (Tickets)")
		Remotes.Event.StickerStackActivate("Tickets")
		return true
	end

	return false
end

const function can_continue_discard(
	rev: number,
	profile: string,
	ctx: any,
	map_ref: { [string]: boolean? },
	snapshot: { [string]: boolean? },
	name: string?
): boolean
	if
		not State.Active
		or not StateConfig.autofarm
		or not StateConfig.stacker_discard
		or State.Humanoid.Health <= 0
		or State.Context ~= ctx
		or ctx.Cancelled
		or discard_revision ~= rev
		or State.ActiveConfig ~= profile
		or StateConfig.discard_stickers ~= map_ref
	then
		return false
	end
	if name ~= nil then
		return not is_protected(name) and snapshot[name] == true and map_ref[name] == true
	end
	return true
end

const function Discard(): boolean
	if not State.Active or not StateConfig.autofarm or not StateConfig.stacker_discard or State.Context.Cancelled or os.clock() < next_discard then
		return false
	end

	const map_ref = StateConfig.discard_stickers
	if type(map_ref) ~= "table" or not has_any_selected(map_ref) then
		const notify = State.Notify
		if notify then
			notify("Auto Delete Stickers", "No stickers selected")
		end
		Config.Set("stacker_discard", false)
		return false
	end

	next_discard = os.clock() + DISCARD_COOLDOWN
	const stickers = (Remotes.Cache() :: any).Stickers
	if not stickers then
		return false
	end

	const rev = discard_revision
	const profile = State.ActiveConfig
	const ctx = State.Context
	const snapshot = table.clone(map_ref)
	const console = assert(State.Console)
	local discarded = false

	const sources = {
		{ Label = "sticker", Key = "Book", List = stickers.Book },
		{ Label = "inbox sticker", Key = "Inbox", List = stickers.Inbox },
	}
	const visited: { [any]: boolean? } = {}

	for _, source in sources do
		if type(source.List) ~= "table" then
			continue
		end
		const list_snapshot = table.clone(source.List)
		for _, sticker in list_snapshot do
			if visited[sticker] then
				continue
			end
			visited[sticker] = true

			if not can_continue_discard(rev, profile, ctx, map_ref, snapshot) then
				return discarded
			end

			if type(sticker) ~= "table" and type(sticker) ~= "userdata" then
				continue
			end
			if type(sticker.GetTypeName) ~= "function" then
				continue
			end

			const ok, name = pcall(SecureCall, sticker.GetTypeName, ReplicatedStorage.StickerStack, sticker)
			if not ok then
				console.Warn("Sticker discard aborted: failed to read sticker type:", name)
				return discarded
			end

			if type(name) ~= "string" then
				continue
			end

			if not can_continue_discard(rev, profile, ctx, map_ref, snapshot, name) then
				if not can_continue_discard(rev, profile, ctx, map_ref, snapshot) then
					return discarded
				end
				continue
			end

			const discardable, skip_reason = is_sticker_discardable(sticker)
			if not discardable then
				if skip_reason and skip_reason ~= "placed" and skip_reason ~= "protected cosmetic" then
					console.Warn("Sticker discard skipped:", name, skip_reason)
				end
				continue
			end

			if not can_continue_discard(rev, profile, ctx, map_ref, snapshot, name) then
				if not can_continue_discard(rev, profile, ctx, map_ref, snapshot) then
					return discarded
				end
				continue
			end

			const fresh = (Remotes.Cache() :: any).Stickers
			const list = fresh and fresh[source.Key]
			if type(list) ~= "table" or not table.find(list, sticker) then
				continue
			end
			console.Log(`Discarding {source.Label}:`, name)
			Remotes.Event.StickerDiscard(sticker)
			discarded = true
			task.wait(0.25)

			if not can_continue_discard(rev, profile, ctx, map_ref, snapshot) then
				return discarded
			end
		end
	end

	return discarded
end

return {
	Stack = Stack,
	Discard = Discard,
	ResetTimers = ResetTimers,
}
