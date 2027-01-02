const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer

const StateHooks = require("@s/listeners/state")
const Hooks = StateHooks.List

const Marks = StateHooks.Items.Mark
const PreciseMarks = StateHooks.Items.PreciseMark

const PRECISE_MARK_ID = "8173559749"
const Events = require("@s/remotes").Events

const func = getconnections(Events.StationEvent.OnClientEvent)[1].Function
local original: (...unknown) -> ...unknown

const function on_event(t: unknown, name: string, ...: unknown): ...unknown
	if name == "Spawn" then
		if not StateConfig.hide_marks then
			original(t, name, ...)
		end

		const data = t :: Types.MarkSpawnData
		const model = data.Model
		const id = data.Id

		if data.Targets then
			local mine = false
			for _, target in data.Targets do
				if target == Player then
					mine = true
					break
				end
			end

			if not mine then
				if StateConfig.hide_marks then
					model:Destroy()
				end
				return
			end
		end

		const base = model:WaitForChild("Base", 1)
		if not base or not base:IsA("Part") or not State.Active then
			if StateConfig.hide_marks then
				model:Destroy()
			end
			return
		end

		Marks[id] = {
			Position = base.Position,
			Radius = data.Radius,
			Model = if StateConfig.hide_marks then nil else model,
		}

		const function check_decal(timeout: number)
			const sign = model:FindFirstChild("Sign") or model:WaitForChild("Sign", timeout)
			const decal = if sign then (sign:FindFirstChild("FrontDecal") or sign:WaitForChild("FrontDecal", timeout)) else nil
			if
				decal
				and decal:IsA("Decal")
				and State.Active
				and Marks[id]
				and type(decal.Texture) == "string"
				and string.match(decal.Texture, "%d+") == PRECISE_MARK_ID
			then
				PreciseMarks[id] = true
			end
		end

		if StateConfig.hide_marks then
			check_decal(1)
			model:Destroy()
		else
			check_decal(0.1)
			if not PreciseMarks[id] then
				task.spawn(check_decal, 3)
			end
			model.Destroying:Once(function()
				const current = Marks[id]
				if current and current.Model == model then
					Marks[id] = nil
					PreciseMarks[id] = nil
				end
			end)
		end
	else
		if name == "AnimDestroy" then
			const data = t :: Types.MarkCollectData
			const id = data.Id

			Marks[id] = nil
			PreciseMarks[id] = nil
		end

		if name == "AnimDestroy" or not StateConfig.hide_marks then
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
						model:Destroy()
						data.Model = nil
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
		then
			if isfunctionhooked(func) then
				pcall(restorefunction, func)
			end
			Hooks[func] = nil

			table.clear(Marks)
			table.clear(PreciseMarks)
		elseif not hooked then
			original = hookfunction(func, newcclosure(on_event))
			Hooks[func] = true
		end
	end
end
