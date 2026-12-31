const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const ReplicatedStorage = Services.ReplicatedStorage

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Field = require("@s/movement/field")

const RUNE_RETRY_COOLDOWN = 30
const EVENT_LOG_THROTTLE = 5

const rune_retry_at: { [Instance]: number } = {}
local last_event_log = 0
local sunflower_conn: RBXScriptConnection?
local bramble_conn: RBXScriptConnection?

const function log_anomaly_event(event_name: string, ...: unknown)
	if not StateConfig.anomalies_farm then
		return
	end
	const now = os.clock()
	if now - last_event_log < EVENT_LOG_THROTTLE then
		return
	end
	last_event_log = now
	const console = State.Console
	if console then
		const parts: { string } = {}
		for i = 1, select("#", ...) do
			const v = select(i, ...)
			parts[i] = tostring(v)
		end
		console.Log(`[Anomaly] {event_name}: {table.concat(parts, ", ")}`)
	end
end

const function sync_event_loggers()
	const events = ReplicatedStorage:FindFirstChild("Events")
	if not events then
		return
	end

	if StateConfig.anomalies_farm then
		if not sunflower_conn then
			const ev = events:FindFirstChild("SunflowerBeamsAnomalyEvent")
			if ev and ev:IsA("RemoteEvent") then
				sunflower_conn = ev.OnClientEvent:Connect(function(...)
					log_anomaly_event("SunflowerBeams", ...)
				end)
			end
		end
		if not bramble_conn then
			const ev = events:FindFirstChild("BrambleAnomalyEvent")
			if ev and ev:IsA("RemoteEvent") then
				bramble_conn = ev.OnClientEvent:Connect(function(...)
					log_anomaly_event("Bramble", ...)
				end)
			end
		end
	else
		if sunflower_conn then
			sunflower_conn:Disconnect()
			sunflower_conn = nil
		end
		if bramble_conn then
			bramble_conn:Disconnect()
			bramble_conn = nil
		end
	end
end

const function get_bamboo_minigame(): Instance?
	const happenings = workspace:FindFirstChild("Happenings")
	return if happenings then happenings:FindFirstChild("BambooMinigame") else nil
end

const function pick_bamboo_shoot(minigame: Instance): (Model?, Vector3?)
	const root_pos = State.Root.Position
	local best_model: Model?
	local best_pos: Vector3?
	local best_is_token = false
	local best_dist_sq = math.huge

	for _, child in minigame:GetChildren() do
		if not child:IsA("Model") or not string.find(child.Name, "BambooShoot", 1, true) then
			continue
		end

		if child:GetAttribute("Solid") == true or child:GetAttribute("Locked") == true then
			continue
		end

		const top = child:FindFirstChild("Top")
		const pos = if top and top:IsA("BasePart") then top.Position else child:GetPivot().Position
		const dx = pos.X - root_pos.X
		const dz = pos.Z - root_pos.Z
		const dist_sq = dx * dx + dz * dz
		const is_token = child:GetAttribute("TokenShoot") == true

		const better = if not best_model
			then true
			elseif is_token and not best_is_token then true
			elseif is_token == best_is_token and dist_sq < best_dist_sq then true
			else false

		if better then
			best_model = child
			best_pos = pos
			best_is_token = is_token
			best_dist_sq = dist_sq
		end
	end

	return best_model, best_pos
end

const function try_activate_runes(): boolean
	if not StateConfig.runes_activate then
		return false
	end

	const folder = workspace:FindFirstChild("PlayerRunes")
	if not folder then
		return false
	end

	const now = os.clock()
	const console = assert(State.Console)

	for _, rune in folder:GetChildren() do
		if not rune:IsA("Model") then
			continue
		end

		const retry = rune_retry_at[rune]
		if retry and now < retry then
			continue
		end

		const base = rune:FindFirstChild("Base")
		if not base or not base:IsA("BasePart") then
			continue
		end

		const ok, text, color, disabled = pcall(Remotes.Button, "Runes", true, Player, rune)
		if not ok or not text or color == "Red" or disabled then
			continue
		end

		console.Status(nil, `Activating Rune {rune.Name}`)
		if not Movement.Move(base.Position, rune.Name) then
			rune_retry_at[rune] = now + RUNE_RETRY_COOLDOWN
			return false
		end

		task.wait(0.3)
		const ok2, text2, color2, disabled2 = pcall(Remotes.Button, "Runes", true, Player, rune)
		if not ok2 or not text2 or color2 == "Red" or disabled2 then
			rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
			continue
		end

		const shape = tostring(rune:GetAttribute("Shape") or "?")
		console.Log(`[Runes] Activating {rune.Name} (Shape={shape}) | {tostring(text2)}`)
		pcall(Remotes.Button, "Runes", false, Player, rune)
		rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
		task.wait(1)
		return true
	end

	return false
end

const function farm_bamboo_anomaly(minigame: Instance): boolean
	const console = assert(State.Console)
	console.Status(true, "Farming Bamboo Anomaly")
	console.Log("[Anomaly] BambooMinigame active — moving to Bamboo Field")

	if Field.Find(State.Root.Position) ~= "Bamboo Field" then
		Field.Set("Bamboo Field", true)
		const field_pos = State.FieldPosition
		if not field_pos or not Movement.Move(field_pos, "Bamboo Field") then
			return false
		end
	end

	const deadline = os.clock() + 180
	while
		minigame.Parent
		and StateConfig.autofarm
		and StateConfig.anomalies_farm
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		State.StopDig = nil
		const shoot, pos = pick_bamboo_shoot(minigame)
		if shoot and pos then
			const root_pos = State.Root.Position
			const dx = pos.X - root_pos.X
			const dz = pos.Z - root_pos.Z
			const dist = math.sqrt(dx * dx + dz * dz)

			if dist > 6 then
				State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
			else
				State.Humanoid:Move(Vector3.zero, false)
			end
		else
			State.Humanoid:Move(Vector3.zero, false)
		end

		RunService.PreRender:Wait()
	end

	pcall(function()
		State.Humanoid:Move(Vector3.zero, false)
	end)
	console.Log("[Anomaly] BambooMinigame ended")
	return true
end

Manager.Add("anomalies", function()
	if not StateConfig.autofarm or (not StateConfig.runes_activate and not StateConfig.anomalies_farm) then
		Manager.EnabledTasks.anomalies = nil
		return true
	end

	if StateConfig.anomalies_farm then
		const bamboo = get_bamboo_minigame()
		if bamboo then
			return farm_bamboo_anomaly(bamboo)
		end
	end

	if StateConfig.runes_activate then
		try_activate_runes()
	end

	return true
end)

const function refresh()
	sync_event_loggers()
	const enabled = StateConfig.autofarm and (StateConfig.runes_activate or StateConfig.anomalies_farm)
	Manager.Cancel("anomalies", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("runes_activate", refresh)
Config.OnChange("anomalies_farm", refresh)
Config.OnChange("autofarm", refresh)
return nil
