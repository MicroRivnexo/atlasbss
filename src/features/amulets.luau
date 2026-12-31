const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State
const ConfigValues = Config.Values
const Player = require("@s/services").LocalPlayer
const SecureCall = require("@s/remotes/secure_call")
const Amulets = require("@s/utils/constants/amulets")

const function click_button(button: Instance?, mask: Instance)
	if not button or not button:IsA("GuiButton") then
		return
	end

	const conns = getconnections(button.MouseButton1Click)
	for _, conn in conns do
		const fn = conn.Function
		if fn then
			SecureCall(fn, mask)
		end
	end
end

const function is_enabled(id: string): boolean
	if id == "kb" then
		return StateConfig.amulet_kb
	elseif id == "snail" then
		return StateConfig.amulet_snail
	elseif id == "ant" then
		return StateConfig.amulet_ant
	elseif id == "cog" then
		return StateConfig.amulet_cog
	end
	return false
end

const function keep_old(id: string): boolean
	if id == "kb" then
		return StateConfig.amulet_kb_old
	elseif id == "snail" then
		return StateConfig.amulet_snail_old
	elseif id == "ant" then
		return StateConfig.amulet_ant_old
	elseif id == "cog" then
		return StateConfig.amulet_cog_old
	end
	return false
end

const function match_def(title: string): Amulets.AmuletDef?
	for _, def in Amulets.List do
		if is_enabled(def.Id) and string.find(title, def.Title, 1, true) then
			return def
		end
	end
	return nil
end

const function collect_stat_lines(frame: Instance): { string }
	const lines: { string } = {}
	for _, child in frame:GetDescendants() do
		if child:IsA("TextLabel") and child.Text ~= "" then
			table.insert(lines, string.lower(child.Text))
		end
	end
	return lines
end

const function extract_number(line: string): number?
	const clean = string.gsub(line, ",", "")
	const num_str = string.match(clean, "[+-]?%d+%.?%d*")
	if not num_str then
		return nil
	end
	return math.abs(tonumber(num_str) or 0)
end

const function find_stat_value(lines: { string }, needle: string, expect_percent: boolean?): number?
	for _, line in lines do
		if string.find(line, needle, 1, true) then
			-- Distinguish generic "pollen" from specific colored/field/tool/ability/specialty pollen
			if
				needle == "pollen"
				and (
					string.find(line, "blue pollen", 1, true)
					or string.find(line, "red pollen", 1, true)
					or string.find(line, "white pollen", 1, true)
					or string.find(line, "field pollen", 1, true)
					or string.find(line, "patch pollen", 1, true)
					or string.find(line, "from tools", 1, true)
					or string.find(line, "ability pollen", 1, true)
					or string.find(line, "bubble pollen", 1, true)
					or string.find(line, "flame pollen", 1, true)
					or string.find(line, "bomb pollen", 1, true)
					or string.find(line, "mark ability", 1, true)
					or string.find(line, "event bee ability", 1, true)
				)
			then
				continue
			end

			-- Distinguish generic "bee ability pollen" from "event bee ability pollen"
			if needle == "bee ability pollen" and string.find(line, "event bee ability", 1, true) then
				continue
			end

			-- Distinguish generic "bee attack" from colored bee attack
			if
				needle == "bee attack"
				and (
					string.find(line, "blue bee attack", 1, true)
					or string.find(line, "red bee attack", 1, true)
					or string.find(line, "colorless bee attack", 1, true)
				)
			then
				continue
			end

			-- Distinguish generic "goo" from "instant goo conversion"
			if needle == "goo" and string.find(line, "instant goo", 1, true) then
				continue
			end

			-- Distinguish "% Bee Attack" vs flat "+1 Bee Attack" on Cog Amulet
			if expect_percent ~= nil then
				const has_pct = string.find(line, "%", 1, true) ~= nil
				if has_pct ~= expect_percent then
					continue
				end
			end

			const val = extract_number(line)
			if val ~= nil then
				return val
			end
		end
	end
	return nil
end

const function check_stat(lines: { string }, stat: Amulets.AmuletStat, min_val: number, max_val: number): boolean
	const expect_pct = if stat.Key == "bee_attack_pct"
		then true
		elseif stat.Key == "bee_attack" then false
		else nil

	const found = find_stat_value(lines, stat.Needle, expect_pct)
	return found ~= nil and found >= min_val and found <= max_val
end

const function evaluate_preset(def: Amulets.AmuletDef, preset: string, frame: Instance): boolean
	const rules = def.PresetRules[preset]
	if not rules then
		return not keep_old(def.Id)
	end

	const quality = tostring(ConfigValues[`amulet_{def.Id}_quality`] or "Good")
	const lines = collect_stat_lines(frame)

	for _, rule in rules do
		if rule.AnyOf then
			local matched_any = false
			for _, key in rule.AnyOf do
				const s = def.ByKey[key]
				if s and check_stat(lines, s, Amulets.Threshold(s, quality), s.Max) then
					matched_any = true
					break
				end
			end
			if not matched_any then
				return false
			end
		else
			const s = def.ByKey[rule.Key]
			if s and not check_stat(lines, s, Amulets.Threshold(s, quality), s.Max) then
				return false
			end
		end
	end

	return true
end

const function evaluate_kb_custom(def: Amulets.AmuletDef, frame: Instance): (boolean, boolean)
	const lines = collect_stat_lines(frame)
	local any_enabled = false

	-- Slot 1: Convert Rate % (Guaranteed)
	if ConfigValues.amulet_kb_stat_convert_rate == true then
		any_enabled = true
		const s = def.ByKey.convert_rate
		const min_val = tonumber(ConfigValues.amulet_kb_stat_convert_rate_min) or s.Min
		const max_val = tonumber(ConfigValues.amulet_kb_stat_convert_rate_max) or s.Max
		if not check_stat(lines, s, min_val, max_val) then
			return false, true
		end
	end

	-- Slot 2: Attack (pick 1)
	const attack_choice = ConfigValues.amulet_kb_slot_attack
	if type(attack_choice) == "string" and attack_choice ~= "Any" then
		any_enabled = true
		const min_val = if ConfigValues.amulet_kb_slot_attack_req == false then 0 else 1
		const key = if attack_choice == "Blue Bee Attack"
			then "blue_bee_attack"
			elseif attack_choice == "Red Bee Attack" then "red_bee_attack"
			else "bee_attack"
		const s = def.ByKey[key]
		if not check_stat(lines, s, min_val, s.Max) then
			return false, true
		end
	end

	-- Slots 3 & 4: Fields (pick up to 2 distinct fields)
	const field1 = ConfigValues.amulet_kb_slot_field1
	const field2 = ConfigValues.amulet_kb_slot_field2
	const field_min1 = tonumber(ConfigValues.amulet_kb_slot_field1_min) or 20
	const field_min2 = tonumber(ConfigValues.amulet_kb_slot_field2_min) or 20

	const field_map: { [string]: string } = {
		["Mushroom Field"] = "mushroom",
		["Blue Flower Field"] = "blue_flower",
		["Clover Field"] = "clover",
		["Strawberry Field"] = "strawberry",
		["Bamboo Field"] = "bamboo",
	}

	if type(field1) == "string" and field1 ~= "Any" then
		any_enabled = true
		const key = field_map[field1]
		const s = if key then def.ByKey[key] else nil
		if not s or not check_stat(lines, s, field_min1, s.Max) then
			return false, true
		end
	end

	if type(field2) == "string" and field2 ~= "Any" and field2 ~= field1 then
		any_enabled = true
		const key = field_map[field2]
		const s = if key then def.ByKey[key] else nil
		if not s or not check_stat(lines, s, field_min2, s.Max) then
			return false, true
		end
	end

	if not any_enabled then
		return not keep_old("kb"), false
	end

	return true, true
end

-- Returns (should_accept, used_filter)
const function evaluate_amulet(def: Amulets.AmuletDef, frame: Instance): (boolean, boolean)
	const preset = ConfigValues[`amulet_{def.Id}_preset`]
	if type(preset) == "string" and preset ~= "Custom" then
		return evaluate_preset(def, preset, frame), true
	end

	if def.Id == "kb" then
		return evaluate_kb_custom(def, frame)
	end

	const prefix = `amulet_{def.Id}_stat_`
	const mode = ConfigValues[`amulet_{def.Id}_mode`]
	const match_any = mode == "Any Selected"

	local any_enabled = false
	local any_matched = false
	local all_matched = true
	local lines: { string }?

	for _, stat in def.Stats do
		const switch_id = prefix .. stat.Key
		if ConfigValues[switch_id] ~= true then
			continue
		end

		any_enabled = true
		if not lines then
			lines = collect_stat_lines(frame)
		end

		const is_binary = (stat.Max - stat.Min) <= 1
		const min_val = if is_binary then stat.Max else (tonumber(ConfigValues[switch_id .. "_min"]) or stat.Min)
		const max_val = if is_binary then stat.Max else (tonumber(ConfigValues[switch_id .. "_max"]) or stat.Max)
		const ok = check_stat(assert(lines), stat, min_val, max_val)

		if ok then
			any_matched = true
		else
			all_matched = false
		end
	end

	if not any_enabled then
		return not keep_old(def.Id), false
	end

	return if match_any then any_matched else all_matched, true
end

const function HandlePopup(): boolean
	const screen = Player.PlayerGui:FindFirstChild("ScreenGui")
	const popup = if screen then screen:FindFirstChild("RewardsPopUp") else nil
	if not popup or not popup:IsA("GuiObject") or not popup.Visible then
		return false
	end

	const frame = popup:FindFirstChild("AmuletFrame")
	const title_obj = if frame then frame:FindFirstChild("Title") else nil
	if not frame or not title_obj or not title_obj:IsA("TextLabel") then
		return false
	end

	const def = match_def(title_obj.Text)
	if not def then
		return false
	end

	const console = assert(State.Console)
	const accept, filtered = evaluate_amulet(def, frame)

	if not accept then
		console.Log(if filtered then `Rejecting {def.Title} (did not match filter)` else `Keeping old {def.Title}`)
		const no_btn = popup:FindFirstChild("NoButton")
		const deadline = os.clock() + 2
		while popup.Visible and os.clock() < deadline do
			click_button(no_btn, popup)
			task.wait(0.15)
		end
		return true
	end

	console.Log(if filtered then `Accepting {def.Title} (matched filter)` else `Equipping new {def.Title}`)
	const yes_btn = popup:FindFirstChild("YesButton")
	const qbox = if screen then screen:FindFirstChild("QuestionBox") else nil
	const deadline = os.clock() + 2

	while
		popup.Visible
		and (not qbox or not (qbox:IsA("GuiObject") and qbox.Visible))
		and os.clock() < deadline
	do
		click_button(yes_btn, popup)
		task.wait(0.15)
	end

	if qbox and qbox:IsA("GuiObject") and qbox.Visible then
		const box = qbox:FindFirstChild("Box")
		const confirm = if box then box:FindFirstChild("YesButton") else nil
		const q_deadline = os.clock() + 2
		while qbox.Visible and os.clock() < q_deadline do
			click_button(confirm, qbox)
			task.wait(0.15)
		end
	end

	return true
end

return {
	HandlePopup = HandlePopup,
}
