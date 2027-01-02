const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer

const StateHooks = require("@s/listeners/state")
const Hooks = StateHooks.List

const Marks = StateHooks.Items.Mark
const PreciseMarks = StateHooks.Items.PreciseMark
const pending: { [number]: Types.MarkSpawnData? } = {}

const PRECISE_MARK_ID = "8173559749"
const Events = require("@s/remotes").Events

const func = getconnections(Events.StationEvent.OnClientEvent)[1].Function
local original: (...unknown) -> ...unknown

const function on_event(t: unknown, name: string, ...: unknown): ...unknown
	if name == "Spawn" then
		const data = t :: Types.MarkSpawnData
		const model = data.Model
		const id = data.Id
		pending[id] = data
		Marks[id], PreciseMarks[id] = nil, nil
		if not StateConfig.hide_marks then
			original(t, name, ...)
		end
		if pending[id] ~= data then return end

		if data.Targets then
			local mine = false
			for _, target in data.Targets do
				if target == Player then
					mine = true
					break
				end
			end

			if not mine then
				pending[id] = nil
				if StateConfig.hide_marks then
					model:Destroy()
				end
				return
			end
		end

		const base = model:WaitForChild("Base", 1)
		if pending[id] ~= data then return end
		pending[id] = nil
		if not base or not base:IsA("Part") or not State.Active or not (data.Radius > 0) then
			if StateConfig.hide_marks then
				model:Destroy()
			end
			return
		end

		const mark: Types.MarkData = {
			Position = base.Position,
			Radius = data.Radius,
			Model = if StateConfig.hide_marks then nil else model,
		}
		Marks[id] = mark

		const function check_decal(timeout: number)
			const sign = model:WaitForChild("Sign", timeout)
			const decal = if sign then sign:WaitForChild("FrontDecal", timeout) else nil
			if
				decal
				and decal:IsA("Decal")
				and State.Active
				and Marks[id] == mark
				and type(decal.Texture) == "string"
				and (string.match(decal.Texture, "[?&]id=(%d+)") or string.match(decal.Texture, "%d+")) == PRECISE_MARK_ID
			then
				PreciseMarks[id] = true
			end
		end

		if StateConfig.hide_marks then
			check_decal(1)
			model:Destroy()
		else
			if model.Destroying then
				model.Destroying:Once(function()
					if Marks[id] == mark and mark.Model == model then
						Marks[id], PreciseMarks[id] = nil, nil
					end
				end)
			end
			check_decal(0.1)
			if Marks[id] == mark and not PreciseMarks[id] then
				task.spawn(check_decal, 3)
			end
		end
	else
		if name == "AnimDestroy" or name == "Destroy" then
			const data = t :: Types.MarkCollectData
			const id = data.Id

			pending[id] = nil
			Marks[id] = nil
			PreciseMarks[id] = nil
		end

		if name == "AnimDestroy" or name == "Destroy" or not StateConfig.hide_marks then
			return original(t, name, ...)
		end
	end
end

return function()
	if func then
		if StateConfig.hide_marks then
			for _, data in Marks do
				if data then
					const model = data.Model
					if model then
						data.Model = nil
						model:Destroy()
					end
				end
			end
		end

		const hooked = isfunctionhooked(func)

		if
			not StateConfig.marks
			and not StateConfig.hide_marks
			and not StateConfig.smiley_marks
			and not StateConfig.scorching
			and not (StateConfig.precise and (StateConfig.precise_mark or StateConfig.precise_mark_stand))
		then
			if isfunctionhooked(func) then
				pcall(restorefunction, func)
			end
			Hooks[func] = nil

			table.clear(pending)
			table.clear(Marks)
			table.clear(PreciseMarks)
		elseif not hooked then
			original = hookfunction(func, newcclosure(on_event))
			Hooks[func] = true
		end
	end
end
