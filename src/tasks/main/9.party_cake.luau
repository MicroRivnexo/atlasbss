-- Separate opt-in runner for Beesmas 2026 Robo Bear's Party Cake (RoboBearXmas26).
-- Priority 9: runs after 2.menus and above all ordinary farming/quest/boss tasks.
-- Uses ONLY visible standard UI buttons via SecureCall and verified game cache state.
const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context
const Config = require("@s/core/config")
const Listeners = require("@s/core/listeners")
const StateConfig = Config.State

const Services = require("@s/services")
const Player = Services.LocalPlayer
const Storage = Services.ReplicatedStorage
const WaitWhile = Services.WaitWhile

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")
const Farm = require("@s/tasks").Farm

const RBC = require("@s/features/rbc")
const Cake = require("@s/features/party_cake")
const Session = require("@s/features/party_cake_session")
const Items = require("@s/listeners/state").Items

const SPEND_TIMEOUT = 10
const UI_TIMEOUT = 5
const CONVERT_STALL_TIMEOUT = 15
const QUESTION_RBC_TEXT = "End the Robo Bear Challenge?"
const QUESTION_SETTLE = 0.2

const function log_status(text: string)
	Session.SetStatus(text)
	const console = State.Console
	if console then
		console.Status(true, "[Party Cake] " .. text)
	end
end

const function pause(text: string): boolean
	Session.Stop(text)
	Manager.EnabledTasks.party_cake = nil
	const console = State.Console
	if console then
		console.Warn("[Party Cake] " .. text)
	end
	return false
end

const function is_visible(obj: any, stop: any): boolean
	if not obj then
		return false
	end
	if stop then
		const ok, enabled = pcall(function()
			return stop.Enabled
		end)
		if ok and enabled == false then
			return false
		end
	end
	local cur = obj
	while cur and cur ~= stop do
		const okV, vis = pcall(function()
			return cur.Visible
		end)
		if okV and vis == false then
			return false
		end
		const okE, en = pcall(function()
			return cur.Enabled
		end)
		if okE and en == false then
			return false
		end
		cur = cur.Parent
	end
	return true
end

const function is_robo_bear_dialog(npcGui: any): boolean
	if not npcGui then
		return false
	end
	const tag = npcGui:FindFirstChild("NameTag")
	return tag ~= nil and tag.Text == "Robo Bear"
end

const function collect_btn_texts(btn: any, skip_buffs: boolean?): { string }
	const out: { string } = {}
	if not btn then
		return out
	end
	const okT, directText = pcall(function()
		return btn.Text
	end)
	if okT and type(directText) == "string" and directText ~= "" then
		table.insert(out, directText)
	end
	if btn.GetDescendants then
		const buffs = if skip_buffs and btn.FindFirstChild then btn:FindFirstChild("TextBuffs") else nil
		for _, child in btn:GetDescendants() do
			if buffs and (child == buffs or (child.IsDescendantOf and child:IsDescendantOf(buffs))) then
				continue
			end
			if child:IsA("TextLabel") or child:IsA("TextButton") then
				const okC, vis, txt = pcall(function()
					return child.Visible, child.Text
				end)
				if okC and vis ~= false and type(txt) == "string" and txt ~= "" then
					table.insert(out, txt)
				end
			end
		end
	end
	return out
end

const function get_btn_text(btn: any): string
	const texts = collect_btn_texts(btn)
	return texts[1] or ""
end

const function upgrade_btn_matches(btn: any, name: string, expected_price: number): (boolean, string?)
	const fade = btn and btn.FindFirstChild and btn:FindFirstChild("FadeOut")
	if fade and fade.Visible == true then
		return false, "button faded out (unaffordable)"
	end
	const title = btn:FindFirstChild("TextTitle")
	const cost = btn:FindFirstChild("TextCost")
	if title or cost or fade or btn:FindFirstChild("TextBuffs") then
		if not title or not title.Visible or not cost or not cost.Visible then
			return false, "upgrade card incomplete"
		end
		const shown = string.match(title.Text, "%[([^%]]+)%]") or title.Text
		if shown ~= name then
			return false, "name mismatch"
		end
		const displayed_cost = string.match(cost.Text, "^Cost:%s*(%d+)%s+Cogs?$")
		if not displayed_cost or tonumber(displayed_cost) ~= expected_price then
			return false, "cost mismatch"
		end
		return true, nil
	end
	const texts = collect_btn_texts(btn, true)
	if #texts == 0 then
		return true, nil
	end
	const joined = string.lower(table.concat(texts, " | "))
	if not string.find(joined, string.lower(name), 1, true) then
		return false, "name mismatch"
	end
	for _, txt in collect_btn_texts(btn, true) do
		const low = string.lower(txt)
		for num in string.gmatch(low, "cost[^%d]*(%d+)") do
			if tonumber(num) ~= expected_price then
				return false, `cost mismatch ({num} ~= {expected_price})`
			end
		end
		for num in string.gmatch(low, "(%d+)%s*cogs?") do
			if tonumber(num) ~= expected_price then
				return false, `cost mismatch ({num} ~= {expected_price})`
			end
		end
		for num in string.gmatch(low, "price[^%d]*(%d+)") do
			if tonumber(num) ~= expected_price then
				return false, `cost mismatch ({num} ~= {expected_price})`
			end
		end
		for num in string.gmatch(low, "%(%s*(%d+)%s*%)") do
			if tonumber(num) ~= expected_price then
				return false, `cost mismatch ({num} ~= {expected_price})`
			end
		end
	end
	return true, nil
end

const function get_mask(): any
	const pg = Player.PlayerGui
	const cam = pg and pg:FindFirstChild("Camera")
	const controllers = cam and cam:FindFirstChild("Controllers")
	return (controllers and controllers:FindFirstChild("NPC")) or Storage
end

const function click_button(btn: any, screen: any): boolean
	if not btn or not is_visible(btn, screen) then
		return false
	end
	const sig = btn.MouseButton1Click
	if not sig then
		return false
	end
	const conns = getconnections(sig)
	if type(conns) ~= "table" or #conns == 0 then
		return false
	end
	const mask = get_mask()
	for _, conn in conns do
		const fn = conn.Function
		if fn then
			const ok = pcall(Remotes.SecureCall, fn, mask)
			if not ok then
				return false
			end
		end
	end
	return true
end

const function session_valid(): boolean
	const st = Session.Get()
	if not st.active then
		return false
	end
	if not State.Active or not StateConfig.autofarm or not StateConfig.rbc_enabled then
		Session.Stop("Paused: Autofarm or RBC Recommendations disabled")
		Manager.EnabledTasks.party_cake = nil
		return false
	end
	if Context.Cancelled or not State.Humanoid or State.Humanoid.Health <= 0 then
		return false
	end
	const cur_pv = if Config.GetProfileVersion then Config.GetProfileVersion() else 0
	if st.profile ~= State.ActiveConfig or st.profile_version ~= cur_pv then
		Session.Stop("Paused: profile changed")
		Manager.EnabledTasks.party_cake = nil
		return false
	end
	return true
end

const function get_active_quest(data: any): any
	const quests = data and data.Quests
	if type(quests) ~= "table" or type(quests.Active) ~= "table" then
		return nil
	end
	for _, q in quests.Active do
		if type(q) == "table" and q.Name == Cake.id then
			return q
		end
	end
	return nil
end

const function is_quest_completed(data: any): boolean
	const completed = data and data.Quests and data.Quests.Completed
	return type(completed) == "table" and table.find(completed, Cake.id) ~= nil
end

const function has_robo1(data: any): boolean
	const completed = data and data.Quests and data.Quests.Completed
	return type(completed) == "table" and table.find(completed, "Robo1") ~= nil
end

const function get_progress(tasks: any, data: any, start_values: any): any
	if type(tasks) ~= "table" or #tasks == 0 then
		return nil
	end
	const questsMod = require(Storage.Quests)
	const start = if type(start_values) == "table" then table.clone(start_values) else nil
	const ok, res = pcall(Remotes.SecureCall, questsMod.GetProgression, Storage.Quests, questsMod, tasks, data, start)
	if not ok or type(res) ~= "table" then
		return nil
	end
	return res
end

const function get_active_challenge(data: any): any
	const rc = data and data.RoboChallenges
	return if type(rc) == "table" and type(rc.ActiveChallenge) == "table" then rc.ActiveChallenge else nil
end

const function get_upgrade_stacks(active: any, name: string?): number
	if not name or type(active) ~= "table" or type(active.ActiveUpgrades) ~= "table" then
		return 0
	end
	for _, entry in active.ActiveUpgrades do
		if type(entry) == "table" and entry[1] == name then
			const n = entry[2]
			return if type(n) == "number" and n >= 0 and n % 1 == 0 then n else 1
		end
	end
	return 0
end

local cached_upgrade_catalog: any = nil
const function get_upgrade_catalog(): any
	if cached_upgrade_catalog then
		return cached_upgrade_catalog
	end
	const ok, res = pcall(function()
		const upMod = Storage:FindFirstChild("RBCUpgrades")
		if not upMod then
			return nil
		end
		const up = require(upMod)
		return Remotes.SecureCall(up.GetUpgrades, upMod)
	end)
	if ok and type(res) == "table" then
		cached_upgrade_catalog = res
		return res
	end
	return nil
end

const function expand_combos(data: any): { any }
	const saved = data and data.HiveCombos and data.HiveCombos.Active
	if type(saved) ~= "table" then
		return {}
	end
	const mod = Storage:FindFirstChild("HiveCombos")
	if not mod then
		return {}
	end
	const ok, hiveCombos = pcall(require, mod)
	if not ok or type(hiveCombos) ~= "table" or type(hiveCombos.FromSaved) ~= "function" then
		return {}
	end
	const ok2, expanded = pcall(Remotes.SecureCall, hiveCombos.FromSaved, mod, saved)
	if not ok2 or type(expanded) ~= "table" then
		return {}
	end
	return expanded
end

const RBC_MOB_SPECS: { [string]: { Bucket: string, TypeName: string, Gold: boolean, ModelName: string } } = {
	["Golden Cogmower"] = { Bucket = "GoldCog", TypeName = "Cogmower", Gold = true, ModelName = "Gold Cogmower" },
	Cogmower = { Bucket = "Cog", TypeName = "Cogmower", Gold = false, ModelName = "Cogmower" },
	Cogturret = { Bucket = "CogTurret", TypeName = "Cogturret", Gold = false, ModelName = "Cogturret" },
	Mechsquito = { Bucket = "Mech", TypeName = "Mechsquito", Gold = false, ModelName = "Mechsquito" },
	["Mega Mechsquito"] = { Bucket = "MegaMech", TypeName = "Mega Mechsquito", Gold = false, ModelName = "Mega Mechsquito" },
}

const function get_rbc_entity_pos(entity: any): Vector3?
	if type(entity) ~= "table" and typeof(entity) ~= "Instance" then
		return nil
	end
	const ok, pos = pcall(function()
		if entity.Alive == false or entity.Active == false then
			return nil
		end
		const inner = entity.Entity
		if type(inner) == "table" then
			if inner.Alive == false then
				return nil
			end
			if inner.Pos then
				return inner.Pos
			end
			if inner.Part and inner.Part.Position then
				return inner.Part.Position
			end
		end
		const model = entity.Model
		if model then
			if typeof(model) == "Instance" and model.Parent == nil then
				return nil
			end
			const primary = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Body")
			if primary and primary.Position then
				return primary.Position
			end
		end
		if entity.Part and entity.Part.Position then
			return entity.Part.Position
		end
		const root = entity.RootPart
		if root and root.Position then
			return root.Position
		end
		return entity.Position or entity.Pos
	end)
	return if ok then pos else nil
end

const function pick_closest_in_field(candidates: { Vector3 }): (string?, Vector3?)
	local bestField: string? = nil
	local bestPos: Vector3? = nil
	local bestDist = math.huge
	const origin = State.Root and State.Root.Position
	for _, pos in candidates do
		const field = Field.Find(pos)
		if not field or not FieldAvailable(field) then
			continue
		end
		const dist = if origin then (pos - origin).Magnitude else 0
		if dist < bestDist then
			bestDist = dist
			bestField = field
			bestPos = pos
		end
	end
	return bestField, bestPos
end

const function find_rbc_mob_target(wantType: string): (string?, Vector3?)
	const spec = RBC_MOB_SPECS[wantType]
	if not spec then
		return nil, nil
	end
	const positions: { Vector3 } = {}
	const bucket = (Items :: any)[spec.Bucket]
	if type(bucket) == "table" then
		for _, entity in bucket do
			const pos = get_rbc_entity_pos(entity)
			if pos then
				table.insert(positions, pos)
			end
		end
	end
	if #positions > 0 then
		const f, p = pick_closest_in_field(positions)
		if f then
			return f, p
		end
		table.clear(positions)
	end

	const flying = Remotes and Remotes.FlyingEntitiesByID
	if type(flying) == "table" then
		for _, entity in flying do
			if type(entity) ~= "table" and typeof(entity) ~= "Instance" then
				continue
			end
			const okM, matched = pcall(function()
				if (entity :: any).TypeName ~= spec.TypeName then
					return false
				end
				const params = (entity :: any).ClientParams
				const isGold = type(params) == "table" and params.Gold == true
				const isParty = type(params) == "table" and params.Party == true
				if spec.Gold then
					return isGold
				end
				return not isGold and not isParty
			end)
			if not okM or not matched then
				continue
			end
			const pos = get_rbc_entity_pos(entity)
			if pos then
				table.insert(positions, pos)
			end
		end
	end
	if #positions > 0 then
		const f, p = pick_closest_in_field(positions)
		if f then
			return f, p
		end
		table.clear(positions)
	end

	pcall(function()
		for _, child in workspace:GetChildren() do
			if child:IsA("Model") and child.Name == spec.ModelName then
				const primary = child.PrimaryPart or child:FindFirstChild("HumanoidRootPart") or child:FindFirstChild("Body")
				if primary and primary.Position then
					table.insert(positions, primary.Position)
				end
			end
		end
	end)
	if #positions > 0 then
		return pick_closest_in_field(positions)
	end
	return nil, nil
end

const function pick_round_field(route: any): string?
	if route.field then
		return if Field.FieldNames[route.field] and FieldAvailable(route.field) then route.field else nil
	end
	if route.color then
		const ckey = "rbc_best_" .. string.lower(route.color) .. "_field"
		const cfield = (StateConfig :: any)[ckey]
		if cfield and cfield ~= "None" and Field.FieldNames[cfield] and FieldAvailable(cfield) then
			return cfield
		end
		const list = if route.color == "Blue" then Field.ListBlue
			elseif route.color == "Red" then Field.ListRed
			elseif route.color == "White" then Field.ListWhite else nil
		if list then
			const fields = list()
			for i = #fields, 1, -1 do
				if FieldAvailable(fields[i]) then return fields[i] end
			end
			return nil
		end
	end
	const preset = RBC.preset(StateConfig)
	const pfield = (StateConfig :: any)["rbc_best_" .. string.lower(preset) .. "_field"]
	if pfield and pfield ~= "None" and Field.FieldNames[pfield] and FieldAvailable(pfield) then
		return pfield
	end
	if StateConfig.field and FieldAvailable(StateConfig.field) then
		return StateConfig.field
	end
	return if State.FieldName and FieldAvailable(State.FieldName) then State.FieldName else nil
end

const function get_bee_files(options: any, honeycomb: any): any
	const result: any = {}
	if type(honeycomb) ~= "table" or type(options) ~= "table" then
		return result
	end
	const toolsMod = Storage:FindFirstChild("HoneycombFileTools")
	const typesMod = Storage:FindFirstChild("BeeTypes")
	if not toolsMod or not typesMod then
		return result
	end
	const tools = require(toolsMod)
	const types = require(typesMod)
	for i, coords in options do
		local x, y = coords[1], coords[2]
		if type(x) == "string" then x = tonumber(string.match(x, "^x(%d+)$") or "") end
		if type(y) == "string" then y = tonumber(string.match(y, "^y(%d+)$") or "") end
		if type(x) ~= "number" or type(y) ~= "number" then
			continue
		end
		const file = Remotes.SecureCall(tools.GetBeeFile, toolsMod, honeycomb, x, y)
		if type(file) ~= "table" or type(file.Type) ~= "string" then
			continue
		end
		const def = Remotes.SecureCall(types.Get, typesMod, types, file.Type)
		if type(def) ~= "table" then
			continue
		end
		result[i] = {
			Type = file.Type,
			Lvl = file.Lvl,
			Color = def.ColorType or "None",
			Gifted = type(file.Traits) == "table" and table.find(file.Traits, "Gifted") ~= nil,
		}
	end
	return result
end

type LiveOffer = {
	kind: string,
	options: any,
	free: number?,
	round: number,
	opened_at: number,
}
local live_offer: LiveOffer? = nil

const function make_offer_key(phase: string, round: number, options: any): string
	const parts = { phase, tostring(round) }
	if type(options) == "table" then
		for i = 1, #options do
			const o = options[i]
			if o == "None" then
				table.insert(parts, "None")
			elseif type(o) == "table" then
				if type(o.Tasks) == "table" then
					table.insert(parts, `Q:{tostring(o.Reward)}:{#o.Tasks}`)
					for _, taskSpec in o.Tasks do
						if type(taskSpec) == "table" then
							for _, key in { "Type", "Zone", "Color", "MonsterType", "Tag", "Amount" } do
								table.insert(parts, tostring(taskSpec[key]))
							end
						end
					end
				else
					table.insert(parts, tostring(o[1]) .. ":" .. tostring(o[2]))
				end
			end
		end
	end
	return table.concat(parts, "|")
end

const function parse_quest_btn_choice(panel: any, d: any, screen: any): number?
	local winner: number? = nil
	local best = -1
	for i = 1, 2 do
		const btn = panel:FindFirstChild("Button" .. i, true)
		if not btn or not is_visible(btn, screen) then
			continue
		end
		const texts = collect_btn_texts(btn)
		if #texts == 0 then
			continue
		end
		const joined = string.lower(table.concat(texts, " | "))
		local score = 0
		const rw = string.match(joined, "reward[^%d]*(%d+)")
		if rw then
			score += math.min(99, tonumber(rw) or 0)
		end
		if d.mountain > 0 and string.find(joined, "mountain top", 1, true) then
			score += 1000
		end
		if d.honey > 0 and string.find(joined, "make", 1, true) and string.find(joined, "honey", 1, true) then
			score += 1000
		end
		if d.convert > 0 and string.find(joined, "convert", 1, true) and string.find(joined, "pollen", 1, true) then
			score += 1000
		end
		if d.goo > 0 and string.find(joined, "goo", 1, true) then
			score += 50
		end
		if score > best then
			best = score
			winner = i
		end
	end
	return winner
end

const function parse_bee_btn_choice(panel: any, active: any, data: any, screen: any): number?
	const files: any = {}
	local firstVisible: number? = nil
	local bestLvl = -1
	local bestLvlIdx: number? = nil
	local typesMod: any = nil
	local types: any = nil
	pcall(function()
		typesMod = Storage:FindFirstChild("BeeTypes")
		if typesMod then
			types = require(typesMod)
		end
	end)
	for i = 1, 4 do
		const btn = panel:FindFirstChild("Button" .. i, true)
		if not btn or not is_visible(btn, screen) then
			continue
		end
		if not firstVisible then
			firstVisible = i
		end
		const t1 = btn:FindFirstChild("Text1")
		const okT, raw = pcall(function()
			return if t1 then t1.Text else btn.Text
		end)
		if not okT or type(raw) ~= "string" or raw == "" then
			continue
		end
		const gifted = string.find(raw, "★", 1, true) ~= nil
		const lvl = tonumber(string.match(raw, "%(Lvl%s*(%d+)%)") or "") or 1
		if lvl > bestLvl then
			bestLvl = lvl
			bestLvlIdx = i
		end
		const beeType = string.match(raw, "([A-Za-z][A-Za-z%s]-)%s+Bee%s*%(Lvl")
		if beeType then
			const cleanType = string.match(beeType, "^%s*(.-)%s*$") or beeType
			local color = "None"
			if types and typesMod then
				pcall(function()
					const def = Remotes.SecureCall(types.Get, typesMod, types, cleanType)
					if type(def) == "table" and type(def.ColorType) == "string" then
						color = def.ColorType
					end
				end)
			end
			files[i] = {
				Type = cleanType,
				Lvl = lvl,
				Color = color,
				Gifted = gifted,
			}
		end
	end
	if next(files) ~= nil then
		const cogs = data and data.Eggs and data.Eggs.Cog or 0
		const choice = RBC.pick_bee(files, StateConfig, active, cogs)
		if choice and choice.index then
			return choice.index
		end
	end
	return bestLvlIdx or firstVisible
end

const function find_visible_panel(prompt: any, screen: any): (string?, any)
	if not prompt or not is_visible(prompt, screen) then
		return nil, nil
	end
	const names = { "EndScreen", "QuestSelect", "BeeSelect", "UpgradeSelect" }
	const visible: { { kind: string, panel: any } } = {}
	for _, kind in names do
		const childName = if kind == "EndScreen" then "EndScreen" else kind .. "Screen"
		const p = prompt:FindFirstChild(childName, true)
		if p and is_visible(p, screen) then
			table.insert(visible, { kind = kind, panel = p })
		end
	end
	if #visible == 1 then
		return visible[1].kind, visible[1].panel
	end
	if live_offer then
		for _, entry in visible do
			if entry.kind == live_offer.kind then
				return entry.kind, entry.panel
			end
		end
	end
	const phase = RBC.State.phase
	for _, entry in visible do
		if entry.kind == phase then
			return entry.kind, entry.panel
		end
	end
	return nil, nil
end

const function reconcile_pending(data: any, active: any, rbcState: any, screen: any, now: number): boolean
	const st = Session.Get()
	const p = st.pending
	if not p then
		return true
	end
	const eggs = data and data.Eggs
	const passes = if type(eggs) == "table" and type(eggs.RoboPass) == "number" then eggs.RoboPass else nil
	const cogs = if type(eggs) == "table" and type(eggs.Cog) == "number" then eggs.Cog else nil
	const gumdrops = if type(eggs) == "table" and type(eggs.Gumdrops) == "number" then eggs.Gumdrops else nil

	if p.kind == "PASS" then
		if active ~= nil and passes ~= nil and p.before_pass ~= nil and passes < p.before_pass then
			Session.RecordPassSpent(p.before_pass - passes)
			Session.ClearPending()
			return true
		end
		-- In live BSS, Robo Bear plays multi-line Response.Say after clicking PASS before deducting the pass.
		const npcGui = screen and screen:FindFirstChild("NPC")
		const optFrame = npcGui and npcGui:FindFirstChild("OptionFrame")
		if npcGui and is_visible(npcGui, screen) and is_robo_bear_dialog(npcGui) and not (optFrame and optFrame.Visible) then
			const overlay = npcGui:FindFirstChild("ButtonOverlay")
			if overlay and is_visible(overlay, screen) and (not st.dialog_last_click or now - st.dialog_last_click >= 0.25) then
				st.dialog_last_click = now
				click_button(overlay, screen)
			end
			if now - p.sent_at >= SPEND_TIMEOUT * 2.5 then
				pause("Paused: Robo Pass spend unconfirmed; refusing automatic retry")
			end
			return false
		end
		if now - p.sent_at >= SPEND_TIMEOUT then
			pause("Paused: Robo Pass spend unconfirmed; refusing automatic retry")
			return false
		end
		return false
	elseif p.kind == "UPGRADE" then
		if get_upgrade_stacks(active, p.target_upgrade) > (p.before_stacks or 0) then
			-- Never under-charge if Cog balance rose simultaneously (e.g. reward arrived with purchase).
			const delta = if cogs ~= nil and p.before_cog ~= nil and cogs < p.before_cog then p.before_cog - cogs else 0
			Session.RecordCogSpent(math.max(p.expected_price or 0, delta))
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= SPEND_TIMEOUT then
			pause("Paused: Upgrade purchase unconfirmed; refusing automatic retry")
			return false
		end
		return false
	elseif p.kind == "GUMDROP" then
		if gumdrops ~= nil and p.before_gumdrops ~= nil and gumdrops < p.before_gumdrops then
			Session.RecordGumdropSpent(p.before_gumdrops - gumdrops)
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= SPEND_TIMEOUT then
			pause("Paused: Gumdrops spend unconfirmed; refusing automatic retry")
			return false
		end
		return false
	elseif p.kind == "FINISH_CLICK" then
		if not active or not RBC.running(active) or active.Round ~= p.round or rbcState.phase == "EndScreen" then
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= UI_TIMEOUT then
			Session.ClearPending()
			return true
		end
		-- Handled by QuestionBox confirmation step below
		return true
	elseif p.kind == "FINISH_CONFIRM" then
		if not active or not RBC.running(active) or active.Round ~= p.round or rbcState.phase == "EndScreen" then
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= SPEND_TIMEOUT then
			pause("Paused: round finish unconfirmed")
			return false
		end
		return false
	elseif p.kind == "CLAIM" then
		if rbcState.phase ~= "EndScreen" then
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= UI_TIMEOUT then
			Session.ClearPending()
			return true
		end
		return false
	elseif p.kind == "DIALOG_NEXT" then
		if live_offer ~= nil or rbcState.phase == "BeeSelect" or rbcState.phase == "QuestSelect" or rbcState.phase == "UpgradeSelect" or (RBC.running(active) and active.ActiveQuest ~= nil) then
			Session.ClearPending()
			return true
		end
		const npcGui = screen and screen:FindFirstChild("NPC")
		const optFrame = npcGui and npcGui:FindFirstChild("OptionFrame")
		if npcGui and is_visible(npcGui, screen) and is_robo_bear_dialog(npcGui) and not (optFrame and optFrame.Visible) then
			const overlay = npcGui:FindFirstChild("ButtonOverlay")
			if overlay and is_visible(overlay, screen) and (not st.dialog_last_click or now - st.dialog_last_click >= 0.25) then
				st.dialog_last_click = now
				click_button(overlay, screen)
			end
			if now - p.sent_at >= SPEND_TIMEOUT * 2.5 then
				Session.ClearPending()
			end
			return false
		end
		if now - p.sent_at >= UI_TIMEOUT then
			Session.ClearPending()
		end
		return false
	elseif p.kind == "SELECT_BEE" or p.kind == "SELECT_QUEST" or p.kind == "SELECT_UPGRADE_SKIP" then
		const curKey = if live_offer
			then make_offer_key(live_offer.kind, live_offer.round, live_offer.options)
			else make_offer_key(rbcState.phase, rbcState.round, rbcState.options)
		if curKey ~= p.offer_key or (not live_offer and RBC.running(active) and active.ActiveQuest ~= nil) then
			Session.ClearPending()
			return true
		end
		if now - p.sent_at >= UI_TIMEOUT then
			Session.ClearPending()
			return true
		end
		return false
	end
	Session.ClearPending()
	return true
end

local convert_last_press = -math.huge

const function reset_conversion()
	const st = Session.Get()
	st.convert_arrived = false
	st.convert_low_pollen = nil
	st.convert_last_progress = nil
	st.convert_round = nil
	st.convert_retry_at = nil
	convert_last_press = -math.huge
end

const function safe_convert(round: number?, roundQuest: any?): boolean
	const hive = Player.Honeycomb.Value
	if not hive then
		log_status("Waiting for claimed hive")
		return true
	end
	const st = Session.Get()
	if st.convert_cooldown_until and st.convert_cooldown_round == round and os.clock() < st.convert_cooldown_until then
		return false
	end
	if Player.CoreStats.Pollen.Value <= 0 then
		reset_conversion()
		return false
	end
	if Remotes.IsPlayerFrozen and Remotes.IsPlayerFrozen() then return true end
	if st.convert_round == round and st.convert_retry_at and os.clock() < st.convert_retry_at then
		return true
	end
	st.convert_retry_at = nil
	log_status("Converting pollen at hive (no side items)")
	if not Move(Player.SpawnPos.Value.Position, "Hive") then
		reset_conversion()
		if session_valid() then
			st.convert_round = round
			st.convert_retry_at = os.clock() + 2
			log_status("Hive approach interrupted. Retrying in 2s")
		end
		return true
	end
	const fresh = get_active_challenge(Remotes.Cache())
	if not session_valid() or Player.Honeycomb.Value ~= hive or not hive.Platform.Value
		or (Remotes.IsPlayerFrozen and Remotes.IsPlayerFrozen())
		or (round and (not fresh or fresh.Round ~= round or fresh.ActiveQuest ~= roundQuest or not RBC.running(fresh)))
		or (not round and fresh and RBC.running(fresh)) then
		reset_conversion()
		return true
	end
	-- Measure drainage from arrival, excluding the initial walk to the hive.
	const now = os.clock()
	const pollen = Player.CoreStats.Pollen.Value
	if pollen <= 0 then
		reset_conversion()
		return true
	end
	if not st.convert_arrived or st.convert_round ~= round then
		st.convert_arrived = true
		st.convert_round = round
		st.convert_low_pollen = pollen
		st.convert_last_progress = now
		convert_last_press = -math.huge
	else
		if st.convert_low_pollen == nil or pollen < st.convert_low_pollen then
			st.convert_low_pollen = pollen
			st.convert_last_progress = now
		elseif st.convert_last_progress and now - st.convert_last_progress >= CONVERT_STALL_TIMEOUT then
			reset_conversion()
			st.convert_cooldown_until = now + 30
			st.convert_cooldown_round = round
			log_status("Convert stalled at hive; returning to field")
			return false
		end
	end
	const phase = hive.Phase
	const platform = hive.Platform.Value
	if phase and phase.Value == "Idle" and platform then
		if os.clock() - convert_last_press >= 2.5 then
			convert_last_press = os.clock()
			Remotes.Button("Hives", nil, Player, platform)
			WaitWhile(function()
				return session_valid() and phase.Value == "Idle" and Player.CoreStats.Pollen.Value > 0
			end, 2)
		end
	elseif phase and phase.Value ~= "Idle" then
		WaitWhile(function()
			return session_valid() and phase.Value ~= "Idle" and Player.CoreStats.Pollen.Value > 0
		end, 0.5)
	end
	return true
end

const function find_robo_bear(): any
	const npcData = Remotes.NPCData
	return if type(npcData) == "table" then npcData["Robo Bear"] else nil
end

const function open_robo_bear(npcData: any, screen: any): any
	const model = npcData and npcData.Model
	const platform = model and model:FindFirstChild("Platform")
	if not model or not platform or not platform:IsA("BasePart") then
		return nil
	end
	const npcGui = screen and screen:FindFirstChild("NPC")
	if npcGui and npcGui.Visible then
		if not is_robo_bear_dialog(npcGui) then
			return nil
		end
		return npcGui
	end
	if Remotes.IsPlayerFrozen and Remotes.IsPlayerFrozen() then
		return nil
	end
	if not Move(platform.Position, "Robo Bear") then
		return nil
	end
	if not session_valid() then
		return nil
	end
	Remotes.Button("NPCs", nil, Player, model)
	WaitWhile(function()
		return session_valid() and (not npcGui or not npcGui.Visible)
	end, 4)
	if not session_valid() or not npcGui or not npcGui.Visible or not is_robo_bear_dialog(npcGui) then
		return nil
	end
	return npcGui
end

const function is_quest_start_ready(data: any): boolean
	const npcData = find_robo_bear()
	if not npcData then
		return false
	end
	if Remotes.GetNextEventPhase then
		const idx, phase = Remotes.GetNextEventPhase("Robo Bear", data)
		const ev = if idx and type(npcData.Events) == "table" then npcData.Events[idx] else nil
		if ev and ev.Type == "Single Quest" and ev.Quest == Cake.id and phase == "Start" then
			return true
		end
	end
	if Remotes.ResolveOverrideEvent then
		const ev, phase = Remotes.ResolveOverrideEvent("Robo Bear")
		if ev and ev.Type == "Single Quest" and ev.Quest == Cake.id and phase == "Start" then
			return true
		end
	end
	return false
end

const function handle_npc_accept(data: any, screen: any): boolean
	if not is_quest_start_ready(data) then
		return pause("Paused: RoboBearXmas26 quest is not available")
	end
	const npcData = find_robo_bear()
	log_status("Accepting RoboBearXmas26 from Robo Bear")
	const npcGui = open_robo_bear(npcData, screen)
	if not npcGui then
		return false
	end
	if not session_valid() or not is_robo_bear_dialog(npcGui) then
		return false
	end
	const freshData = Remotes.Cache() :: any
	if type(freshData) ~= "table" then
		return false
	end
	if is_quest_completed(freshData) then
		return pause("Completed: RoboBearXmas26 turned in")
	end
	if get_active_quest(freshData) then
		return false
	end
	const optFrame = npcGui:FindFirstChild("OptionFrame")
	if optFrame and optFrame.Visible then
		-- Never click Spend 1 Robo Pass, Give Present, or Cancel during quest acceptance.
		return pause("Paused: unexpected NPC options while accepting RoboBearXmas26")
	end
	const overlay = npcGui:FindFirstChild("ButtonOverlay")
	if overlay and is_visible(overlay, screen) then
		click_button(overlay, screen)
	end
	return false
end

const function handle_npc_challenge(data: any, active: any, d: any, screen: any): boolean
	const st = Session.Get()
	const eggs = data and data.Eggs
	const passes = if type(eggs) == "table" and type(eggs.RoboPass) == "number" then eggs.RoboPass else 0
	const prev_round = if active then active.Round else nil

	-- Pre-spend checks only when starting a BRAND-NEW challenge (continuing is free!)
	if active == nil then
		const can_progress_any = (d.cogs > 0 or d.rounds > 0 or d.gold > 0 or d.honey > 0 or d.mountain > 0 or d.convert > 0)
			or (d.combos > 0 and #expand_combos(data) > 0)
			or ((d.Autocomplete > 0 or d.DDoS > 0) and Session.RemainingCogBudget() > 0)
		if not can_progress_any then
			return pause("Paused: remaining RBC objectives require assigned Hive Combos or Cog limit")
		end
		if passes < 1 or not Session.CanSpendPass() then
			return pause("Paused: Robo Pass limit reached or no Robo Pass available")
		end
	end

	const npcData = find_robo_bear()
	if not npcData then
		return pause("Paused: Robo Bear NPC data missing")
	end
	log_status(if active == nil then "Starting Robo Bear Challenge (1 Robo Pass)" else `Continuing RBC Round {(prev_round or 0) + 1}`)
	const npcGui = open_robo_bear(npcData, screen)
	if not npcGui or not session_valid() then
		return false
	end
	-- Re-verify quest/session/balance state AFTER moving or waiting for Robo Bear dialog!
	const freshData = Remotes.Cache() :: any
	if type(freshData) ~= "table" or is_quest_completed(freshData) then
		if freshData and is_quest_completed(freshData) then
			return pause("Completed: RoboBearXmas26 turned in")
		end
		return false
	end
	const freshQuest = get_active_quest(freshData)
	if not freshQuest then
		return false
	end
	const def = Remotes.QuestData[Cake.id]
	const latest = def and Cake.read(def.Tasks, get_progress(def.Tasks, freshData, freshQuest.StartValues))
	if not latest or not latest.needRun or not session_valid() then return false end
	const freshActive = get_active_challenge(freshData)
	const freshEggs = freshData.Eggs
	const freshPasses = if type(freshEggs) == "table" and type(freshEggs.RoboPass) == "number" then freshEggs.RoboPass else 0
	const freshPrev = if freshActive then freshActive.Round else nil
	if not is_robo_bear_dialog(npcGui) then
		return false
	end
	const qbox = screen and screen:FindFirstChild("QuestionBox")
	if qbox and qbox.Visible then
		return false
	end
	const optFrame = npcGui:FindFirstChild("OptionFrame")
	if not optFrame or not is_visible(optFrame, screen) then
		const overlay = npcGui:FindFirstChild("ButtonOverlay")
		const now = os.clock()
		if overlay and is_visible(overlay, screen) and (not st.dialog_last_click or now - st.dialog_last_click >= 0.25) then
			st.dialog_last_click = now
			click_button(overlay, screen)
		end
		return false
	end

	const want = if freshActive == nil then "PASS" else "NEXT"
	for _, child in optFrame:GetChildren() do
		if child:IsA("GuiButton") and is_visible(child, screen) then
			const text = get_btn_text(child)
			const kind = Cake.option(text, freshPrev)
			if kind == want then
				if not session_valid() or not is_robo_bear_dialog(npcGui) then
					return false
				end
				if want == "PASS" and (freshPasses < 1 or not Session.CanSpendPass()) then
					return pause("Paused: Robo Pass limit reached")
				end
				if want == "PASS" then
					st.pending = {
						kind = "PASS",
						before_pass = freshPasses,
						sent_at = os.clock(),
					}
				else
					st.pending = {
						kind = "DIALOG_NEXT",
						round = freshPrev,
						sent_at = os.clock(),
					}
				end
				click_button(child, screen)
				return false
			end
		end
	end
	return pause("Paused: expected English Robo Bear option not found")
end

const function has_rbc_mobs(): boolean
	for _, key in { "Cog", "GoldCog", "PartyCog", "CogTurret", "PartyCogTurret", "Mech", "PartyMech", "MegaMech", "PartyMegaMech" } do
		const bucket = (Items :: any)[key]
		if type(bucket) == "table" and next(bucket) ~= nil then
			return true
		end
	end
	const flying = Remotes and Remotes.FlyingEntitiesByID
	return type(flying) == "table" and next(flying) ~= nil
end

const function run_cake_farm(data: any, target: string, allowGum: boolean, now: number, statusText: string)
	const st = Session.Get()
	const eggs = data.Eggs
	const beforeGum = if type(eggs) == "table" and type(eggs.Gumdrops) == "number" then eggs.Gumdrops else 0
	const beforeTime = if type(data.PlayerActiveTimes) == "table" then data.PlayerActiveTimes["Gumdrops"] else nil
	const useGum = allowGum and Session.CanSpendGumdrop() and beforeGum > 0
	if StateConfig.avoid_mobs and has_rbc_mobs() then
		Manager.EnabledTasks.avoidmobs = true
	end
	Field.Set(target, true)
	log_status(statusText)
	if useGum then
		-- Temporarily enable the materials fallback so Gumdrops fire even when StateConfig.materials is false,
		-- while GumdropsOnly passes Skip=true so no other material (Stingers/Enzymes/Oil/etc.) can ever fire.
		Manager.EnabledTasks.materials = true
		const ok, err = pcall(Farm, {
			SkipMats = false,
			SkipConvert = true,
			Gumdrops = true,
			GumdropsOnly = true,
			GumdropsCheck = function()
				return session_valid() and Session.CanSpendGumdrop()
			end,
		} :: any)
		Manager.EnabledTasks.materials = if StateConfig.materials then true else nil
		const fresh = Remotes.Cache() :: any
		const afterGum = if fresh and type(fresh.Eggs) == "table" and type(fresh.Eggs.Gumdrops) == "number" then fresh.Eggs.Gumdrops else nil
		const afterTime = if fresh and type(fresh.PlayerActiveTimes) == "table" then fresh.PlayerActiveTimes["Gumdrops"] else nil
		if afterGum ~= nil and afterGum < beforeGum then
			Session.RecordGumdropSpent(beforeGum - afterGum)
		elseif afterTime ~= beforeTime then
			st.pending = { kind = "GUMDROP", before_gumdrops = beforeGum, sent_at = now }
		end
		if not ok then
			error(err, 0)
		end
	else
		Farm({ SkipMats = true, SkipConvert = true, Gumdrops = false })
	end
end

const function run_party_cake(): boolean
	if not session_valid() then
		return true
	end
	const data = Remotes.Cache() :: any
	if type(data) ~= "table" then
		return true
	end
	const st = Session.Get()
	const now = os.clock()

	-- 1. Already completed? Stop permanently, never start another run!
	if is_quest_completed(data) then
		return pause("Completed: RoboBearXmas26 turned in")
	end

	-- 2. Main place, claimed hive, and Robo1 prerequisite check
	const place = require(Services.ReplicatedFirst.PlaceInfo)
	if place.IsMain ~= true or not Player.Honeycomb.Value or not has_robo1(data) then
		return pause("Paused: requires main place, claimed hive, and completed Robo1")
	end

	const screen = Player.PlayerGui:FindFirstChild("ScreenGui")
	if not screen or screen.Enabled == false then
		return false
	end

	-- 3. Active quest lookup
	const activeQuest = get_active_quest(data)
	if not activeQuest then
		return handle_npc_accept(data, screen)
	end

	const questDef = Remotes.QuestData and Remotes.QuestData[Cake.id]
	if type(questDef) ~= "table" or type(questDef.Tasks) ~= "table" then
		return pause("Paused: RoboBearXmas26 definition unavailable")
	end
	const questProgress = get_progress(questDef.Tasks, data, activeQuest.StartValues)
	if not session_valid() then
		return false
	end
	const d = Cake.read(questDef.Tasks, questProgress)
	if not d then
		return pause("Paused: unexpected RoboBearXmas26 quest format")
	end
	Session.SetProgress(d)

	const active = get_active_challenge(data)
	const rbcState = RBC.State

	-- 4. Reconcile any pending action against real server/cache state BEFORE deciding next action
	if not reconcile_pending(data, active, rbcState, screen, now) then
		return false
	end
	if not session_valid() then
		return false
	end

	-- 5. Handle EndScreen claim if a run just ended (even if d.needRun just turned false!)
	const prompt = screen:FindFirstChild("RoboBearPrompt")
	const endScreen = prompt and prompt:FindFirstChild("EndScreen", true)
	const qbox = screen:FindFirstChild("QuestionBox")
	const visKind, visPanel = find_visible_panel(prompt, screen)
	if rbcState.phase == "EndScreen" or visKind == "EndScreen" then
		if qbox and qbox.Visible then
			return false
		end
		if prompt and endScreen and is_visible(prompt, screen) and is_visible(endScreen, screen) then
			const startBtn = prompt:FindFirstChild("StartRoundButton", true)
			if startBtn and is_visible(startBtn, screen) then
				st.pending = { kind = "CLAIM", sent_at = now }
				log_status("Claiming RBC end rewards")
				click_button(startBtn, screen)
			end
		end
		return false
	end

	-- 6. Check overall completion & manual sticker boundary
	if d.count == 11 then
		return pause("Paused: all 11 objectives complete; turn in RoboBearXmas26 manually")
	end
	if d.count == 10 and d.sticker == 1 then
		return pause("Paused: sticker turn-in requires manual confirmation (Barcode or Pink Cupcake)")
	end

	-- 7. Goo-only outside RBC (never spend a Robo Pass!)
	if not d.needRun and d.goo > 0 then
		if Remotes.IsPlayerFrozen and Remotes.IsPlayerFrozen() then
			return false
		end
		const capacity = Player.CoreStats.Capacity.Value
		const pollen = Player.CoreStats.Pollen.Value
		if pollen > 0 and ((st.convert_arrived and st.convert_round == nil) or (capacity > 0 and pollen >= capacity * 0.95)) then
			if safe_convert(nil) then return false end
		else
			reset_conversion()
		end
		const target = pick_round_field({ field = nil, color = nil })
		if not target then
			log_status("Waiting for an available Goo field")
			return false
		end
		const useGum = Session.CanSpendGumdrop() and type(data.Eggs) == "table" and type(data.Eggs.Gumdrops) == "number" and data.Eggs.Gumdrops > 0
		run_cake_farm(
			data,
			target,
			true,
			now,
			if useGum then `Farming Goo in {target} (Gumdrops authorized)` else `Farming Goo in {target} (passive)`
		)
		return false
	end

	if not d.needRun then
		log_status("Waiting: no RBC run needed")
		return false
	end

	-- 8. Selection screens BEFORE active round check!
	-- Live BSS sets ActiveChallenge.RoundState truthy during QuestSelect/BeeSelect/UpgradeSelect,
	-- so checking visible RoboBearPrompt + live_offer first prevents getting stuck on "waiting for consistent round progress".
	const selPhase = visKind
	if not visKind and active and RBC.running(active) and active.ActiveQuest and not (prompt and prompt.Visible) then
		live_offer = nil
	end
	if (selPhase == "QuestSelect" or selPhase == "BeeSelect" or selPhase == "UpgradeSelect") and active then
		if qbox and qbox.Visible then
			return false
		end
		const npcGui = screen:FindFirstChild("NPC")
		if npcGui and npcGui.Visible then
			return false
		end
		const panel = visPanel or (prompt and prompt:FindFirstChild(selPhase .. "Screen", true))
		if not prompt or not is_visible(prompt, screen) or not panel or not is_visible(panel, screen) then
			return false
		end
		const useLive = live_offer ~= nil and live_offer.kind == selPhase
			and (live_offer.round == 0 or live_offer.round == active.Round or live_offer.round + 1 == active.Round)
		const openedAt = if useLive then (live_offer :: LiveOffer).opened_at else rbcState.opened
		if openedAt and now - openedAt < 0.35 then
			return false
		end
		const options = if useLive
			then (live_offer :: LiveOffer).options
			elseif rbcState.phase == selPhase and type(rbcState.options) == "table" then rbcState.options
			elseif selPhase == "UpgradeSelect" and type(active.ActiveUpgradeOptions) == "table" then active.ActiveUpgradeOptions
			else nil
		const offerRound = if useLive then (live_offer :: LiveOffer).round else rbcState.round
		const offerFree = if useLive then (live_offer :: LiveOffer).free else rbcState.free
		const offer_key = if options then make_offer_key(selPhase, offerRound, options) else `{selPhase}|{offerRound}|ui`

		if selPhase == "QuestSelect" then
			local idx: number? = nil
			if type(options) == "table" then
				const prefChoice = RBC.pick_quest(options, StateConfig, active, offerFree)
				idx = Cake.quest(options, d, if prefChoice then prefChoice.index else nil) or parse_quest_btn_choice(panel, d, screen)
			else
				idx = parse_quest_btn_choice(panel, d, screen)
			end
			const btn = idx and panel:FindFirstChild("Button" .. idx, true)
			if idx and btn and is_visible(btn, screen) and session_valid() then
				st.pending = { kind = "SELECT_QUEST", offer_key = offer_key, sent_at = now }
				log_status(`Selecting Quest #{idx} for Round {active.Round}`)
				click_button(btn, screen)
			end
			return false
		elseif selPhase == "BeeSelect" then
			local idx: number? = nil
			local reason = RBC.preset(StateConfig) .. " hive preset"
			if type(options) == "table" then
				const combos = expand_combos(data)
				const prefChoice = RBC.pick_bee(get_bee_files(options, data.Honeycomb), StateConfig, active, data.Eggs and data.Eggs.Cog or 0)
				idx = Cake.bee(options, active.ActiveBees, combos, d, if prefChoice then prefChoice.index else nil)
				if d.combos > 0 and #combos > 0 and prefChoice and idx ~= prefChoice.index then
					reason = "Hive Combo"
				end
				if not idx then
					idx = parse_bee_btn_choice(panel, active, data, screen)
				end
			else
				-- Script attached mid-BeeSelect before the event fired: parse visible buttons & score by selected hive preset.
				idx = parse_bee_btn_choice(panel, active, data, screen)
				reason = RBC.preset(StateConfig) .. " hive preset (UI)"
			end
			const btn = idx and panel:FindFirstChild("Button" .. idx, true)
			if idx and btn and is_visible(btn, screen) and session_valid() then
				st.pending = { kind = "SELECT_BEE", offer_key = offer_key, sent_at = now }
				log_status(`Selecting Bee #{idx} for Round {active.Round} ({reason})`)
				click_button(btn, screen)
			end
			return false
		elseif selPhase == "UpgradeSelect" then
			if type(options) ~= "table" then
				return false
			end
			const cogs = data.Eggs and data.Eggs.Cog or 0
			const budget = Session.RemainingCogBudget()
			const idx, price = Cake.upgrade(options, active.ActiveUpgradeOptions, active.ActiveUpgrades, d, cogs, budget)
			if idx and price then
				const offer = options[idx]
				const name = if type(offer) == "table" then offer[1] else nil
				if (name == "Autocomplete" or name == "DDoS") and Session.CanSpendCog(price) then
					const btnFrame = panel:FindFirstChild("ButtonFrame")
					const btn = btnFrame and btnFrame:FindFirstChild("Button" .. idx)
					if btn and is_visible(btn, screen) then
						const matchOk, matchErr = upgrade_btn_matches(btn, name, price)
						if not matchOk then
							return pause(`Paused: Upgrade button mismatch for {name} ({matchErr})`)
						end
						if session_valid() then
							st.pending = {
								kind = "UPGRADE",
								target_upgrade = name,
								expected_price = price,
								before_cog = cogs,
								before_stacks = get_upgrade_stacks(active, name),
								offer_key = offer_key,
								sent_at = now,
							}
							log_status(`Purchasing {name} for {price} Cogs`)
							click_button(btn, screen)
							return false
						end
					end
				end
			end
			if StateConfig.rbc_cog_upgrades == true and budget > 0 then
				const liveOpts = if type(active.ActiveUpgradeOptions) == "table" then active.ActiveUpgradeOptions else options
				const catalog = get_upgrade_catalog()
				if type(catalog) == "table" then
					const effCfg = {
						rbc_preset = StateConfig.rbc_preset,
						rbc_upgrades = StateConfig.rbc_upgrades,
						rbc_upgrade_selected = StateConfig.rbc_upgrade_selected,
						rbc_upgrade_list = StateConfig.rbc_upgrade_list,
						rbc_upgrade_max_stacks = StateConfig.rbc_upgrade_max_stacks,
						rbc_homepage = StateConfig.rbc_homepage,
						rbc_reroll_upgrades = false,
					}
					const pick = RBC.pick_upgrade(liveOpts, effCfg, active, math.min(cogs, budget), catalog)
					if pick and pick.action == "UPGRADE" and pick.index and type(pick.cost) == "number"
						and pick.cost <= budget and pick.cost <= cogs and Session.CanSpendCog(pick.cost)
						and (StateConfig.rbc_upgrades == true or (pick.score or 0) > 0) then
						const offer = liveOpts[pick.index]
						const name = if type(offer) == "table" then offer[1] else nil
						if type(name) == "string" then
							const btnFrame = panel:FindFirstChild("ButtonFrame")
							const btn = btnFrame and btnFrame:FindFirstChild("Button" .. pick.index)
							if btn and is_visible(btn, screen) then
								const matchOk, matchErr = upgrade_btn_matches(btn, name, pick.cost)
								if not matchOk then
									return pause(`Paused: Upgrade button mismatch for {name} ({matchErr})`)
								end
								if session_valid() then
									st.pending = {
										kind = "UPGRADE",
										target_upgrade = name,
										expected_price = pick.cost,
										before_cog = cogs,
										before_stacks = get_upgrade_stacks(active, name),
										offer_key = offer_key,
										sent_at = now,
									}
									log_status(`Purchasing {name} for {pick.cost} Cogs`)
									click_button(btn, screen)
									return false
								end
							end
						end
					end
				end
			end
			-- No eligible purchase left: advance cleanly without paid reroll!
			const startBtn = prompt:FindFirstChild("StartRoundButton", true)
			if startBtn and is_visible(startBtn, screen) and session_valid() then
				st.pending = { kind = "SELECT_UPGRADE_SKIP", offer_key = offer_key, sent_at = now }
				log_status(`Starting Round {active.Round} (no eligible Party Cake upgrade)`)
				click_button(startBtn, screen)
			end
			return false
		end
	end

	-- 9. Active round execution (Case C)
	if active and RBC.running(active) and type(active.ActiveQuest) == "table" and not (prompt and is_visible(prompt, screen)) then
		const roundQuest = active.ActiveQuest
		const rTasks = roundQuest and roundQuest.Tasks
		const rProg = if rTasks then get_progress(rTasks, data, roundQuest.StartValues) else nil
		if not session_valid() or get_active_challenge(Remotes.Cache()) ~= active
			or active.ActiveQuest ~= roundQuest or not RBC.running(active)
			or Player.PlayerGui:FindFirstChild("ScreenGui") ~= screen then
			return false
		end
		const route = if rTasks and rProg then Cake.route(rTasks, rProg) else nil
		if not route then
			log_status(`Round {active.Round}: waiting for consistent round progress`)
			return false
		end

		const cInfo = screen:FindFirstChild("ChallengeInfo")
		const rbInfo = cInfo and cInfo:FindFirstChild("RBChallengeInfo")
		const infoMain = rbInfo and rbInfo:FindFirstChild("MainFrame")
		const roundLabel = infoMain and infoMain:FindFirstChild("RoundLabel")
		const endBtn = infoMain and infoMain:FindFirstChild("EndRoundButton")
		const endTextObj = endBtn and endBtn:FindFirstChild("Text1")
		const roundLabelText = if roundLabel and type(roundLabel.Text) == "string" then roundLabel.Text else ""
		const endBtnText = if endTextObj and type(endTextObj.Text) == "string" then endTextObj.Text else ""

		if route.finish then
			if qbox and qbox.Visible then
				-- Confirm QuestionBox ONLY if we initiated FINISH_CLICK while it was hidden and text matches exactly!
				const p = st.pending
				if not p or p.kind ~= "FINISH_CLICK" or p.question_box ~= qbox or p.question_was_visible ~= false or p.round ~= active.Round then
					return false
				end
				const box = qbox:FindFirstChild("Box")
				const txt = box and box:FindFirstChild("TextBox")
				if not txt or txt.Text ~= QUESTION_RBC_TEXT then
					return false
				end
				if not Cake.finish(route, active.Round, roundLabelText, endBtnText) then
					return false
				end
				if not p.question_opened_at then
					p.question_opened_at = now
				end
				if now - p.question_opened_at < QUESTION_SETTLE then
					return false
				end
				const yesBtn = box and box:FindFirstChild("YesButton")
				if yesBtn and is_visible(yesBtn, screen) and session_valid() then
					p.kind = "FINISH_CONFIRM"
					p.sent_at = now
					log_status(`Confirming FINISH for Round {active.Round}`)
					click_button(yesBtn, screen)
				end
				return false
			end
			if st.pending and st.pending.kind == "FINISH_CLICK" and st.pending.round == active.Round then
				return false
			end
			if qbox and qbox.Visible == false and rbInfo and is_visible(rbInfo, screen) and endBtn and is_visible(endBtn, screen)
				and Cake.finish(route, active.Round, roundLabelText, endBtnText) and session_valid() then
				st.pending = {
					kind = "FINISH_CLICK",
					round = active.Round,
					question_was_visible = false,
					question_box = qbox,
					sent_at = now,
				}
				log_status(`Finishing Round {active.Round}`)
				-- QuestionBox.Ask yields inside EndRoundButton.MouseButton1Click; run it in its own coroutine so this scheduler thread never blocks!
				const co = coroutine.create(click_button)
				const ok, err = coroutine.resume(co, endBtn, screen)
				if not ok then
					Session.ClearPending()
					log_status(`Finish click error: {tostring(err)}`)
				end
			end
			return false
		end

		if Remotes.IsPlayerFrozen and Remotes.IsPlayerFrozen() then
			return false
		end

		-- Active round still in progress: Golden Cogmower -> round mob (Cogmower/etc.) -> convert -> field
		local huntField: string? = nil
		local huntPos: Vector3? = nil
		local huntLabel: string? = nil
		if route.mob == "Golden Cogmower" or (d.gold > 0 and not route.convert) then
			huntField, huntPos = find_rbc_mob_target("Golden Cogmower")
			if huntField then
				huntLabel = "Golden Cogmower"
			end
		end
		if not huntField and route.mob and route.mob ~= "Golden Cogmower" then
			huntField, huntPos = find_rbc_mob_target(route.mob)
			if huntField then
				huntLabel = route.mob
			end
		end
		if huntField and huntLabel then
			if StateConfig.avoid_mobs then
				Manager.EnabledTasks.avoidmobs = true
			end
			Field.Set(huntField, true)
			log_status(`Round {active.Round}: hunting {huntLabel} in {huntField}`)
			const farmOpts: any = { SkipMats = true, SkipConvert = true, Gumdrops = false }
			if huntPos then
				farmOpts.Origin = huntPos
				farmOpts.Range = 32
			end
			Farm(farmOpts)
			return false
		end

		const pollenVal = Player.CoreStats.Pollen.Value
		const capVal = Player.CoreStats.Capacity.Value
		const bagFull = capVal > 0 and pollenVal >= capVal * 0.95
		const needConvert = if st.convert_arrived and st.convert_round == active.Round then pollenVal > 0
			elseif not route.convert then bagFull
			elseif route.remaining ~= nil then pollenVal > 0 and pollenVal >= math.min(route.remaining, if capVal > 0 then capVal * 0.9 else route.remaining)
			elseif route.field ~= nil then bagFull
			else pollenVal >= math.max(100, if capVal > 0 then math.min(capVal * 0.15, 5000000) else 100)
		if needConvert then
			if safe_convert(active.Round, roundQuest) then
				return false
			end
		else
			reset_conversion()
		end

		local target = pick_round_field(route)
		local needsGoo = route.goo == true
		if not target then
			-- A blocked zone must not stall other incomplete field goals in this round.
			for i, objective in ipairs(rTasks) do
				if rProg[i][1] >= 1 or (not objective.Zone and not objective.Color) then continue end
				target = pick_round_field({ field = objective.Zone, color = objective.Color })
				if target then
					needsGoo = objective.Type == "Collect Goo"
					break
				end
			end
		end
		if not target then
			log_status(`Round {active.Round}: waiting for {route.field or route.color or "an available field"}`)
			return false
		end
		run_cake_farm(data, target, needsGoo, now, `Round {active.Round}: farming {target}`)
		return false
	end

	-- 10. Between rounds or no active challenge (Case D)
	if (prompt and prompt.Visible) or (qbox and qbox.Visible) or (active and RBC.running(active)) then
		return false
	end
	return handle_npc_challenge(data, active, d, screen)
end

-- Capture raw selection events directly so live RoundState values during QuestSelect/BeeSelect/UpgradeSelect
-- never cause Party Cake to drop offers (fixes real BSS stall where RBC.running() returns true on QuestSelect).
-- Note: in real Roblox, Remotes.Events is a ModuleScript Instance (type == "userdata"), NOT a Lua table!
const function get_remote_event(events: any, name: string): any
	if type(events) == "table" then
		return events[name]
	end
	const ok, ev = pcall(function()
		return if events.FindFirstChild then events:FindFirstChild(name) else events[name]
	end)
	return if ok then ev else nil
end

const function refresh_offers()
	live_offer = nil
	for _, kind in { "QuestSelect", "BeeSelect", "UpgradeSelect", "RoundStart", "RoundEnd", "ChallengeEnd" } do
		Listeners.Disconnect("Cake" .. kind)
	end
	if not StateConfig.rbc_enabled then return end
	const events = Remotes.Events
	if not events then
		return
	end
	for _, kind in { "QuestSelect", "BeeSelect", "UpgradeSelect" } do
		pcall(function()
			const ev = get_remote_event(events, "RoboBear" .. kind)
			if ev and ev.OnClientEvent then
				Listeners.Add("Cake" .. kind, ev.OnClientEvent:Connect(function(payload: any, extra: any)
					if type(payload) ~= "table" then
						return
					end
					const d = Remotes.Cache and Remotes.Cache()
					const a = get_active_challenge(d)
					const r = if a and type(a.Round) == "number" then a.Round else 0
					const free = if kind == "QuestSelect" and type(extra) == "number" then extra else nil
					if live_offer and live_offer.kind == kind and live_offer.round == r and live_offer.free == free
						and make_offer_key(live_offer.kind, live_offer.round, live_offer.options) == make_offer_key(kind, r, payload) then
						return
					end
					live_offer = {
						kind = kind,
						options = payload,
						free = free,
						round = r,
						opened_at = os.clock(),
					}
				end))
			end
		end)
	end
	for _, kind in { "RoundStart", "RoundEnd", "ChallengeEnd" } do
		pcall(function()
			const ev = get_remote_event(events, "RoboBear" .. kind)
			if ev and ev.OnClientEvent then
				Listeners.Add("Cake" .. kind, ev.OnClientEvent:Connect(function()
					live_offer = nil
				end))
			end
		end)
	end
end
Config.Subscribe("rbc_enabled", refresh_offers)
Config.OnProfileChange(function() live_offer = nil end)
refresh_offers()

Manager.Add("party_cake", run_party_cake)
Manager.EnabledTasks.party_cake = nil
return nil
