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
const Walk = require("@s/movement/walk")
const Field = require("@s/movement/field")

const RUNE_RETRY_COOLDOWN = 30
const EVENT_LOG_THROTTLE = 5
const BAMBOO_JUMP_COOLDOWN = 0.65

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

const ANOMALY_FIELDS = { "Bamboo Field", "Sunflower Field", "Rose Field" }

const function nearest_anomaly_field(pos: Vector3): string?
	const zones = workspace:FindFirstChild("FlowerZones")
	if not zones then
		return nil
	end

	local best: string?
	local best_dsq = math.huge
	for _, field_name in ANOMALY_FIELDS do
		const zone = zones:FindFirstChild(field_name)
		if zone and zone:IsA("BasePart") then
			const zp = zone.Position
			const dx = pos.X - zp.X
			const dz = pos.Z - zp.Z
			const dsq = dx * dx + dz * dz
			if dsq < best_dsq then
				best_dsq = dsq
				best = field_name
			end
		end
	end

	return best
end

const function rune_field_enabled(field_name: string?): boolean
	if field_name == "Bamboo Field" then
		return StateConfig.runes_bamboo
	elseif field_name == "Sunflower Field" then
		return StateConfig.runes_sunflower
	elseif field_name == "Rose Field" then
		return StateConfig.runes_rose
	end
	return false
end

const function sync_event_loggers()
	const events = ReplicatedStorage:FindFirstChild("Events")
	if not events then
		return
	end

	const want_sunflower = StateConfig.anomalies_farm and StateConfig.anomalies_sunflower
	if want_sunflower then
		if not sunflower_conn then
			const ev = events:FindFirstChild("SunflowerBeamsAnomalyEvent")
			if ev and ev:IsA("RemoteEvent") then
				sunflower_conn = ev.OnClientEvent:Connect(function(...)
					log_anomaly_event("SunflowerBeams", ...)
				end)
			end
		end
	elseif sunflower_conn then
		sunflower_conn:Disconnect()
		sunflower_conn = nil
	end

	const want_rose = StateConfig.anomalies_farm and StateConfig.anomalies_rose
	if want_rose then
		if not bramble_conn then
			const ev = events:FindFirstChild("BrambleAnomalyEvent")
			if ev and ev:IsA("RemoteEvent") then
				bramble_conn = ev.OnClientEvent:Connect(function(...)
					log_anomaly_event("Bramble", ...)
				end)
			end
		end
	elseif bramble_conn then
		bramble_conn:Disconnect()
		bramble_conn = nil
	end
end

const function get_bamboo_minigame(): Instance?
	const happenings = workspace:FindFirstChild("Happenings")
	return if happenings then happenings:FindFirstChild("BambooMinigame") else nil
end

type BambooShootInfo = {
	Model: Model,
	Top: Vector3,
	Column: number,
	Solid: boolean,
	Locked: boolean,
	IsToken: boolean,
	HasLoot: boolean,
}

const function has_loot_above(top: Vector3, collectibles: Instance?): boolean
	if not collectibles then
		return false
	end
	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end
		const p = item.Position
		if
			math.abs(p.X - top.X) <= 3.5
			and math.abs(p.Z - top.Z) <= 3.5
			and math.abs(p.Y - (top.Y + 3)) <= 3.5
		then
			return true
		end
	end
	return false
end

const function scan_bamboo_shoots(minigame: Instance): ({ BambooShootInfo }, boolean)
	const collectibles = workspace:FindFirstChild("Collectibles")
	const shoots: { BambooShootInfo } = {}
	local has_growing = false

	for _, child in minigame:GetChildren() do
		if not child:IsA("Model") or not string.find(child.Name, "BambooShoot", 1, true) then
			continue
		end

		const top = child:FindFirstChild("Top")
		const pos = if top and top:IsA("BasePart") then top.Position else child:GetPivot().Position
		const solid = child:GetAttribute("Solid") == true
		const locked = child:GetAttribute("Locked") == true
		const col_raw = child:GetAttribute("Column")
		const col = if type(col_raw) == "number" then col_raw else 0
		const is_token = child:GetAttribute("TokenShoot") == true

		if not solid and not locked then
			has_growing = true
		end

		table.insert(shoots, {
			Model = child,
			Top = pos,
			Column = col,
			Solid = solid,
			Locked = locked,
			IsToken = is_token,
			HasLoot = solid and has_loot_above(pos, collectibles),
		})
	end

	table.sort(shoots, function(a, b)
		if a.Column ~= b.Column then
			return a.Column < b.Column
		end
		return a.Top.Z < b.Top.Z
	end)

	return shoots, has_growing
end

const function pick_growing_shoot(shoots: { BambooShootInfo }): BambooShootInfo?
	const root_pos = State.Root.Position
	local best: BambooShootInfo?
	local best_dist_sq = math.huge

	for _, s in shoots do
		if s.Solid or s.Locked then
			continue
		end
		const dx = s.Top.X - root_pos.X
		const dz = s.Top.Z - root_pos.Z
		const dist_sq = dx * dx + dz * dz
		const better = if not best
			then true
			elseif s.IsToken and not best.IsToken then true
			elseif s.IsToken == best.IsToken and dist_sq < best_dist_sq then true
			else false
		if better then
			best = s
			best_dist_sq = dist_sq
		end
	end

	return best
end

-- Phase 2 staircase climb: pick the next Solid shoot to jump to in order to collect all loot tops.
const function pick_next_climb_shoot(
	shoots: { BambooShootInfo },
	visited: { [Instance]: boolean }
): (BambooShootInfo?, boolean)
	local any_loot_remaining = false
	for _, s in shoots do
		if s.HasLoot and not visited[s.Model] then
			any_loot_remaining = true
			break
		end
	end
	if not any_loot_remaining then
		return nil, false
	end

	const root_pos = State.Root.Position
	-- Estimate current column by finding the closest Solid shoot at/below player height
	local cur_col = 0
	local cur_dist_sq = math.huge
	for _, s in shoots do
		if not s.Solid then
			continue
		end
		if root_pos.Y >= s.Top.Y - 3 then
			const dx = s.Top.X - root_pos.X
			const dz = s.Top.Z - root_pos.Z
			const dsq = dx * dx + dz * dz
			if dsq < cur_dist_sq then
				cur_dist_sq = dsq
				cur_col = s.Column
			end
		end
	end

	-- 1. If we're already on a column that has an uncollected loot shoot, hop sideways to it first.
	if cur_dist_sq <= 16 * 16 then
		local side_best: BambooShootInfo?
		local side_dsq = math.huge
		for _, s in shoots do
			if s.Solid and s.Column == cur_col and s.HasLoot and not visited[s.Model] then
				const dx = s.Top.X - root_pos.X
				const dz = s.Top.Z - root_pos.Z
				const dsq = dx * dx + dz * dz
				if dsq < side_dsq then
					side_dsq = dsq
					side_best = s
				end
			end
		end
		if side_best then
			return side_best, true
		end
	end

	-- 2. Otherwise step one column higher (cur_col + 1) toward the remaining loot.
	-- If we fell to the field floor, cur_col is 0 so this cleanly starts at Column 1.
	local target_col = math.huge
	for _, s in shoots do
		if s.Solid and s.Column > cur_col and s.Column < target_col then
			target_col = s.Column
		end
	end

	if target_col == math.huge then
		-- Already at top column; pick nearest remaining loot shoot (will drop down if needed).
		local fallback: BambooShootInfo?
		local fb_dsq = math.huge
		for _, s in shoots do
			if s.Solid and s.HasLoot and not visited[s.Model] then
				const dx = s.Top.X - root_pos.X
				const dz = s.Top.Z - root_pos.Z
				const dsq = dx * dx + dz * dz
				if dsq < fb_dsq then
					fb_dsq = dsq
					fallback = s
				end
			end
		end
		return fallback, true
	end

	-- Prefer an unvisited loot shoot in target_col; else the closest bridge shoot in target_col.
	local best: BambooShootInfo?
	local best_has_loot = false
	local best_dsq = math.huge
	for _, s in shoots do
		if not s.Solid or s.Column ~= target_col then
			continue
		end
		const has_loot = s.HasLoot and not visited[s.Model]
		const dx = s.Top.X - root_pos.X
		const dz = s.Top.Z - root_pos.Z
		const dsq = dx * dx + dz * dz
		const better = if not best
			then true
			elseif has_loot and not best_has_loot then true
			elseif has_loot == best_has_loot and dsq < best_dsq then true
			else false
		if better then
			best = s
			best_has_loot = has_loot
			best_dsq = dsq
		end
	end

	return best, true
end

const function is_shape_button(text: unknown): boolean
	const lower = string.lower(tostring(text or ""))
	return string.find(lower, "change", 1, true) ~= nil and string.find(lower, "shape", 1, true) ~= nil
end

const function try_activate_runes(): boolean
	if not StateConfig.runes_activate and not StateConfig.runes_change_shape then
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

		const rune_field = nearest_anomaly_field(base.Position)
		if not rune_field_enabled(rune_field) then
			continue
		end

		const ok, text, color, disabled = pcall(Remotes.Button, "Runes", true, Player, rune)
		if not ok or not text or color == "Red" or disabled then
			continue
		end

		const shape_btn = is_shape_button(text)
		if shape_btn and not StateConfig.runes_change_shape then
			continue
		elseif not shape_btn and not StateConfig.runes_activate then
			continue
		end

		const rp = State.Root.Position
		const bp = base.Position
		const dist_3d = (rp - bp).Magnitude
		const horiz_dist = math.sqrt((rp.X - bp.X) ^ 2 + (rp.Z - bp.Z) ^ 2)
		const already_near = dist_3d <= 15 or (horiz_dist <= 12 and math.abs(rp.Y - bp.Y) <= 12)

		console.Status(nil, if shape_btn then `Changing Rune shape ({rune.Name})` else `Activating Rune {rune.Name}`)
		if not already_near then
			const walk_target = Vector3.new(bp.X, math.max(bp.Y - 6, 4), bp.Z)
			if not Movement.Move(walk_target, rune.Name) then
				console.Log(`[Runes] Could not reach {rune.Name} near {rune_field or "?"} — skipping 30s`)
				rune_retry_at[rune] = now + RUNE_RETRY_COOLDOWN
				return false
			end
			task.wait(0.3)
		end

		const ok2, text2, color2, disabled2 = pcall(Remotes.Button, "Runes", true, Player, rune)
		if not ok2 or not text2 or color2 == "Red" or disabled2 then
			console.Log(`[Runes] {rune.Name} not ready after arriving (ok={tostring(ok2)}, col={tostring(color2)}, dis={tostring(disabled2)})`)
			rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
			continue
		end

		const shape_btn2 = is_shape_button(text2)
		if shape_btn2 and not StateConfig.runes_change_shape then
			continue
		elseif not shape_btn2 and not StateConfig.runes_activate then
			continue
		end

		const shape = tostring(rune:GetAttribute("Shape") or "?")
		const action_label = if shape_btn2 then "Changing shape of" else "Activating"
		console.Log(`[Runes] {action_label} {rune.Name} near {rune_field or "?"} (Shape={shape}) | {tostring(text2)}`)
		const press_ok, press_res = pcall(Remotes.Button, "Runes", false, Player, rune)
		if not press_ok then
			console.Log(`[Runes] Press failed on {rune.Name}: {tostring(press_res)}`)
			rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
			task.wait(1)
			return true
		end

		if shape_btn2 then
			const old_text = tostring(text2)
			const poll_deadline = os.clock() + 3
			local new_shape = shape
			local new_ok = false
			local new_text: unknown = nil
			local new_col: unknown = nil
			local new_dis: unknown = nil

			task.wait(0.5)
			while os.clock() < poll_deadline do
				new_shape = tostring(rune:GetAttribute("Shape") or "?")
				new_ok, new_text, new_col, new_dis = pcall(Remotes.Button, "Runes", true, Player, rune)
				if new_shape ~= shape or (new_ok and tostring(new_text or "") ~= old_text) then
					break
				end
				task.wait(0.3)
			end

			console.Log(
				`[Runes] After shape change {rune.Name}: Shape={new_shape} | text={tostring(new_text)} | col={tostring(new_col)} | dis={tostring(new_dis)}`
			)

			if
				StateConfig.runes_activate
				and new_ok
				and new_text
				and new_col ~= "Red"
				and not new_dis
				and not is_shape_button(new_text)
			then
				console.Status(nil, `Activating Rune {rune.Name}`)
				console.Log(
					`[Runes] Activating {rune.Name} near {rune_field or "?"} (Shape={new_shape}) | {tostring(new_text)}`
				)
				const act_ok, act_res = pcall(Remotes.Button, "Runes", false, Player, rune)
				if not act_ok then
					console.Log(`[Runes] Activate failed on {rune.Name}: {tostring(act_res)}`)
				end
				rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
				task.wait(1.5)
				return true
			end
		end

		rune_retry_at[rune] = os.clock() + RUNE_RETRY_COOLDOWN
		task.wait(if shape_btn2 then 0.5 else 1.5)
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
	const visited_loot: { [Instance]: boolean } = {}
	local next_jump = 0
	local phase2_logged = false
	local loot_wait_until: number? = nil

	while
		minigame.Parent
		and StateConfig.autofarm
		and StateConfig.anomalies_farm
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		State.StopDig = nil
		const now = os.clock()
		const shoots, has_growing = scan_bamboo_shoots(minigame)

		if has_growing then
			loot_wait_until = nil
			const shoot = pick_growing_shoot(shoots)
			if shoot then
				const root_pos = State.Root.Position
				const dx = shoot.Top.X - root_pos.X
				const dz = shoot.Top.Z - root_pos.Z
				const dist = math.sqrt(dx * dx + dz * dz)

				if dist > 6 then
					State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
				else
					State.Humanoid:Move(Vector3.zero, false)
				end
			else
				State.Humanoid:Move(Vector3.zero, false)
			end
		else
			-- Phase 2: all shoots are grown (Solid); climb column by column with cooldown jumps
			if not phase2_logged then
				phase2_logged = true
				console.Log(`[Anomaly] Bamboo Phase 2: climbing {#shoots} shoots for loot`)
			end

			const target, has_loot = pick_next_climb_shoot(shoots, visited_loot)
			if target and has_loot then
				loot_wait_until = nil
				const root_pos = State.Root.Position
				const dx = target.Top.X - root_pos.X
				const dz = target.Top.Z - root_pos.Z
				const horiz = math.sqrt(dx * dx + dz * dz)
				const dy = target.Top.Y - root_pos.Y

				if horiz <= 3.5 and math.abs(dy) <= 4.5 then
					State.Humanoid:Move(Vector3.zero, false)
					if target.HasLoot then
						task.wait(0.2)
						visited_loot[target.Model] = true
						console.Log(`[Anomaly] Bamboo collected loot on {target.Model.Name} (Col {target.Column})`)
					end
				else
					if horiz > 0.5 then
						State.Humanoid:Move(Vector3.new(dx / horiz, 0, dz / horiz), false)
					end
					if
						now >= next_jump
						and State.Humanoid.FloorMaterial ~= Enum.Material.Air
						and (dy > 2 or horiz > 6)
					then
						Walk.Jump()
						next_jump = now + BAMBOO_JUMP_COOLDOWN
					end
				end
			else
				State.Humanoid:Move(Vector3.zero, false)
				if not loot_wait_until then
					loot_wait_until = now + 4
				elseif now >= loot_wait_until then
					console.Log("[Anomaly] Bamboo Phase 2: no loot remaining on shoots")
					break
				end
			end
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
	if
		not StateConfig.autofarm
		or (not StateConfig.runes_activate and not StateConfig.runes_change_shape and not StateConfig.anomalies_farm)
	then
		Manager.EnabledTasks.anomalies = nil
		return true
	end

	if StateConfig.anomalies_farm and StateConfig.anomalies_bamboo then
		const bamboo = get_bamboo_minigame()
		if bamboo then
			return farm_bamboo_anomaly(bamboo)
		end
	end

	if StateConfig.runes_activate or StateConfig.runes_change_shape then
		if try_activate_runes() and StateConfig.anomalies_farm and StateConfig.anomalies_bamboo then
			const bamboo = get_bamboo_minigame()
			if bamboo then
				return farm_bamboo_anomaly(bamboo)
			end
		end
	end

	return true
end)

const function refresh()
	sync_event_loggers()
	const enabled = StateConfig.autofarm
		and (StateConfig.runes_activate or StateConfig.runes_change_shape or StateConfig.anomalies_farm)
	Manager.Cancel("anomalies", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("runes_activate", refresh)
Config.OnChange("runes_change_shape", refresh)
Config.OnChange("runes_bamboo", refresh)
Config.OnChange("runes_sunflower", refresh)
Config.OnChange("runes_rose", refresh)
Config.OnChange("anomalies_farm", refresh)
Config.OnChange("anomalies_bamboo", refresh)
Config.OnChange("anomalies_sunflower", refresh)
Config.OnChange("anomalies_rose", refresh)
Config.OnChange("autofarm", refresh)
return nil
