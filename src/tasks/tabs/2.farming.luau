const Types = require("@s/types")
const Tasks = require("@s/core/tasks")
const Manager = require("@s/core/manager")

const Config = require("@s/core/config")
const StateConfig = Config.State

const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const SecureCall = Remotes.SecureCall

const LocalCollect = Remotes.LocalCollect
const Mask = require("@s/services").ReplicatedStorage.ClickManager

const function autofarm(value: Types.ConfigValue?)
	Context.Cancelled = true

	if type(value) == "boolean" then
		Manager.Cancel("sprinklers", value, State.Task2, "Cancelled2", true)
	end

	if value and not Tasks.Get("autodig") then
		Tasks.Add("autodig", function()
			while StateConfig.autofarm do
				if State.StopDig or not State.Character or not State.Humanoid or State.Humanoid.Health <= 0 then
					task.wait(0.1)
					continue
				end

				pcall(SecureCall, LocalCollect.Run, Mask)
				const ok, t = pcall(SecureCall, LocalCollect.GetCollectorCooldown, Mask)
				const wait_t = if ok and type(t) == "number" then math.max(t, 0.1) else 0.35
				task.wait(wait_t)
			end
		end)
	elseif not value then
		Tasks.Cancel("autodig")
		pcall(function()
			State.Humanoid:Move(Vector3.zero, false)
			State.Humanoid:MoveTo(State.Root.Position)
		end)
	end
end

Config.OnChange("autofarm", autofarm)
autofarm(StateConfig.autofarm)

return true
