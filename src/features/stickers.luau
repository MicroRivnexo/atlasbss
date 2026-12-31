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

const function ResetTimers()
	next_stack = 0
	next_discard = 0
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

const function Stack(): boolean
	if not StateConfig.stacker or State.Bees < 15 or os.clock() < next_stack then
		return false
	end

	if Remotes.GetBuffInfo("Sticker Stacker") then
		return false
	end

	next_stack = os.clock() + STACK_COOLDOWN
	const data = Remotes.Cache() :: any
	const console = assert(State.Console)

	if has_any_selected(StateConfig.stacker_stickers) then
		const stack_mod = get_sticker_stack_module()
		const files = SecureCall(stack_mod.GetDonatableStickerFiles, ReplicatedStorage.StickerStack, data)
		if files then
			for _, file in files do
				const type_name = SecureCall(file.GetTypeName, ReplicatedStorage.StickerStack, file)
				if
					type(type_name) == "string"
					and not is_protected(type_name)
					and StateConfig.stacker_stickers[type_name]
				then
					if not move_to_stacker() then
						return false
					end
					console.Status(nil, `Activating Sticker Stacker ({type_name})`)
					Remotes.Event.StickerStackActivate(file)
					return true
				end
			end
		end
	end

	if StateConfig.stacker_tickets and (data.Eggs.Ticket or 0) >= 25 then
		if not move_to_stacker() then
			return false
		end
		console.Status(nil, "Activating Sticker Stacker (Tickets)")
		Remotes.Event.StickerStackActivate("Tickets")
		return true
	end

	return false
end

const function Discard(): boolean
	if not StateConfig.stacker_discard or os.clock() < next_discard then
		return false
	end

	if not has_any_selected(StateConfig.discard_stickers) then
		const notify = State.Notify
		if notify then
			notify("Auto Delete Stickers", "No stickers selected")
		end
		Config.Set("stacker_discard", false)
		return false
	end

	next_discard = os.clock() + DISCARD_COOLDOWN
	const stickers = (Remotes.Cache() :: any).Stickers
	const book = if stickers then stickers.Book else nil
	if not book then
		return false
	end

	const console = assert(State.Console)
	local discarded = false
	for _, sticker in book do
		const name = SecureCall(sticker.GetTypeName, ReplicatedStorage.StickerStack, sticker)
		if type(name) == "string" and not is_protected(name) and StateConfig.discard_stickers[name] then
			console.Log("Discarding sticker:", name)
			Remotes.Event.StickerDiscard(sticker)
			discarded = true
			task.wait(0.25)
		end
	end

	const inbox = if stickers then stickers.Inbox else nil
	if inbox then
		for _, sticker in inbox do
			const name = SecureCall(sticker.GetTypeName, ReplicatedStorage.StickerStack, sticker)
			if type(name) == "string" and not is_protected(name) and StateConfig.discard_stickers[name] then
				console.Log("Discarding inbox sticker:", name)
				Remotes.Event.StickerDiscard(sticker)
				discarded = true
				task.wait(0.25)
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
