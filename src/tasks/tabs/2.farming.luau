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
			local last_err_log = 0
			local last_status_log = 0
			while true do
				if
					not StateConfig.autofarm
					or State.StopDig
					or not State.Character
					or not State.Humanoid
					or State.Humanoid.Health <= 0
				then
					if
						StateConfig.autofarm
						and State.StopDig
						and os.clock() - last_status_log >= 15
					then
						last_status_log = os.clock()
						const console = State.Console
						if console then
							console.Log("[AutoDig] Paused by State.StopDig")
						end
					end
					task.wait(0.1)
					continue
				end

				const ok_run, err_run = pcall(SecureCall, LocalCollect.Run, Mask)
				if not ok_run and os.clock() - last_err_log >= 15 then
					last_err_log = os.clock()
					const console = State.Console
					if console then
						console.Log(`[AutoDig] Run error: {tostring(err_run)}`)
					end
				end

				const ok, t = pcall(SecureCall, LocalCollect.GetCollectorCooldown, Mask)
				if not ok and os.clock() - last_err_log >= 15 then
					last_err_log = os.clock()
					const console = State.Console
					if console then
						console.Log(`[AutoDig] Cooldown error: {tostring(t)}`)
					end
				end
				const wait_t = if ok and type(t) == "number" then math.clamp(t, 0.1, 1.0) else 0.35
				State.DigCooldown = if ok and type(t) == "number" then wait_t else nil
				task.wait(wait_t)
			end
		end)
	elseif not value then
		Tasks.Cancel("autodig")
		State.DigCooldown = nil
		pcall(function()
			State.Humanoid:Move(Vector3.zero, false)
			State.Humanoid:MoveTo(State.Root.Position)
		end)
	end
end

Config.OnChange("autofarm", autofarm)
autofarm(StateConfig.autofarm)

return true
