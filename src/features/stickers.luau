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

const STACK_READY_TEXT = "Add a Sticker to the Sticker Stack"

const function get_local_player(): any
	const ok, player = pcall(function()
		return game:GetService("Players").LocalPlayer
	end)
	return if ok then player else nil
end

const function is_sticker_stack_animating(): (boolean, string?)
	const ss_inst = ReplicatedStorage.StickerStack
	if type(ss_inst) ~= "userdata" and (type(ss_inst) ~= "table" or type(ss_inst.FindFirstChild) ~= "function") then
		return false, nil
	end
	const machine_inst = ss_inst:FindFirstChild("StickerStackMachine")
	if not machine_inst then
		return false, nil
	end
	const mod_ok, machine_mod = pcall(require, machine_inst)
	if not mod_ok or type(machine_mod) ~= "table" or type(machine_mod.IsAnimating) ~= "function" then
		return true, "failed to check Sticker Stack animation state"
	end
	const anim_ok, animating = pcall(SecureCall, machine_mod.IsAnimating, machine_inst)
	if not anim_ok or (animating ~= nil and type(animating) ~= "boolean") then
		return true, `failed to verify Sticker Stack animation: {tostring(animating)}`
	end
	if animating then
		return true, "Sticker Stack is charging up"
	end
	return false, nil
end

const function is_sticker_stack_button_ready(): (boolean, string?)
	if type(Remotes.Button) ~= "function" then
		return true, nil
	end
	const player = get_local_player()
	const toy = workspace.Toys:FindFirstChild("Sticker Stack")
	if not player or not toy then
		return false, "Sticker Stack button unavailable"
	end
	const btn_ok, msg, color, disabled = pcall(Remotes.Button, "Toys", true, player, toy)
	if not btn_ok then
		return false, `failed to read Sticker Stack button: {tostring(msg)}`
	end
	if disabled == true or color == "Red" or msg ~= STACK_READY_TEXT then
		return false, `Sticker Stack button not ready: {tostring(msg)}`
	end
	return true, nil
end

const function is_normal_wait_reason(reason: string?): boolean
	return reason == "Sticker Stack buff already active"
		or reason == "Sticker Stack is on cooldown"
		or reason == "Sticker Stack is charging up"
		or (type(reason) == "string" and string.find(reason, "Sticker Stack button not ready: Your ", 1, true) ~= nil)
end

local last_skip_warn = 0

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
			-- Buff tile has expired; still verify cooldown, animation, and donate button below.
		else
			return true, "Sticker Stack buff already active"
		end
	elseif Remotes.GetBuffInfo and Remotes.GetBuffInfo("Sticker Stack") ~= nil then
		return true, "Sticker Stack buff already active"
	end

	if not stack_mod or type(stack_mod.IsOffCooldown) ~= "function" then
		return true, "StickerStack cooldown check unavailable"
	end

	const cd_ok, off_cd = pcall(SecureCall, stack_mod.IsOffCooldown, ReplicatedStorage.StickerStack, data)
	if not cd_ok or type(off_cd) ~= "boolean" then
		return true, `failed to verify Sticker Stack cooldown: {tostring(off_cd)}`
	end
	if not off_cd then
		return true, "Sticker Stack is on cooldown"
	end

	const animating, anim_reason = is_sticker_stack_animating()
	if animating then
		return true, anim_reason
	end

	const btn_ready, btn_reason = is_sticker_stack_button_ready()
	if not btn_ready then
		return true, btn_reason
	end

	return false, nil
end

const function sticker_identity(sticker: any): string?
	if (type(sticker) ~= "table" and type(sticker) ~= "userdata") or type(sticker.GetIDString) ~= "function" then
		return nil
	end
	const ok, id = pcall(SecureCall, sticker.GetIDString, ReplicatedStorage.StickerStack, sticker)
	if not ok or type(id) ~= "string" or id == "" then
		return nil
	end
	const creation = if type(sticker.CreationID) == "number" then tostring(sticker.CreationID) else ""
	const random = if type(sticker.RandomID) == "number" then tostring(sticker.RandomID) else ""
	return `{id}:{creation}:{random}`
end

const function find_matching_sticker(files: { any }, target: any): any?
	if table.find(files, target) then
		return target
	end
	const target_id = sticker_identity(target)
	if not target_id then
		return nil
	end
	for _, candidate in files do
		if sticker_identity(candidate) == target_id then
			return candidate
		end
	end
	return nil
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
		if stack_reason and not is_normal_wait_reason(stack_reason) then
			const now = os.clock()
			if now - last_skip_warn >= 30 then
				last_skip_warn = now
				console.Warn("Sticker Stacker skipped:", stack_reason)
			end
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
						console.Warn("Sticker Stacker skipped: failed to move to Sticker Stack")
						return false
					end
					if not can_continue_stack(rev, profile, ctx, false, sticker_map_ref, type_name, safe_mod) then
						console.Warn("Sticker Stacker aborted after move:", type_name)
						return false
					end
					const re_name_ok, fresh_name = pcall(SecureCall, file.GetTypeName, ReplicatedStorage.StickerStack, file)
					if not re_name_ok or fresh_name ~= type_name then
						console.Warn("Sticker Stacker aborted: sticker type changed after move")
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
					const fresh_file = if re_files_ok and type(fresh_files) == "table"
						then find_matching_sticker(fresh_files, file)
						else nil
					if not fresh_file then
						console.Warn("Sticker Stacker aborted: sticker no longer found in donatable list:", type_name)
						return false
					end
					if fresh_file ~= file then
						const match_name_ok, match_name = pcall(SecureCall, fresh_file.GetTypeName, ReplicatedStorage.StickerStack, fresh_file)
						const match_ok, match_reason = is_sticker_discardable(fresh_file)
						if not match_name_ok or match_name ~= type_name or not match_ok then
							console.Warn("Sticker Stacker aborted: matched sticker invalid:", type_name, tostring(match_reason))
							return false
						end
					end
					console.Status(nil, `Activating Sticker Stacker ({type_name})`)
					console.Log(`Activating Sticker Stacker ({type_name})`)
					const act_ok, act_res = pcall(Remotes.Event.StickerStackActivate, fresh_file)
					if not act_ok or act_res == false then
						console.Warn("Sticker Stacker activate failed:", type_name, tostring(act_res))
						return false
					end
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
			console.Warn("Sticker Stacker skipped: failed to move to Sticker Stack")
			return false
		end
		if not can_continue_stack(rev, profile, ctx, true, nil, nil, safe_mod) then
			console.Warn("Sticker Stacker aborted after move: Tickets")
			return false
		end
		console.Status(nil, "Activating Sticker Stacker (Tickets)")
		console.Log("Activating Sticker Stacker (Tickets)")
		const act_ok, act_res = pcall(Remotes.Event.StickerStackActivate, "Tickets")
		if not act_ok or act_res == false then
			console.Warn("Sticker Stacker activate failed: Tickets", tostring(act_res))
			return false
		end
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
