-- The observer owns only local snapshots and advice. No game actions belong here.
const RBC = {}
const state: any = {}
RBC.State = state

const function integer(value: any): boolean
	return type(value) == "number" and value >= 0 and value % 1 == 0
end

const function valid_round(round: any): boolean
	return integer(round) and round >= 1 and round <= 25
end

const function snapshot(value: any, depth: number?): any
	if type(value) ~= "table" then
		return value
	end
	const level = depth or 0
	if level >= 8 then
		return nil
	end
	const result: any = {}
	for key, child in value do
		result[key] = snapshot(child, level + 1)
	end
	return result
end

const function same(a: any, b: any, seen: any?): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	const visited = seen or {}
	visited[a] = visited[a] or {}
	if visited[a][b] then
		return true
	end
	visited[a][b] = true
	for key, value in a do
		if not same(value, b[key], visited) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

function RBC.Reset(profile: string?)
	const revision = (state.revision or 0) + 1
	table.clear(state)
	state.revision = revision
	state.profile = profile
	state.phase = "Idle"
	state.round = 0
	state.opened = -math.huge
	state.logged = -math.huge
end
RBC.Reset()

function RBC.running(active: any): boolean
	const status = type(active) == "table" and active.RoundState
	return not not status and status ~= "Complete" and status ~= "Lost"
end

const function transition(phase: string, round: number, now: number, active_ref: any?)
	state.phase, state.round, state.opened = phase, round, now
	state.revision += 1
	state.active_ref = active_ref
	state.options, state.free, state.deadline, state.rewards = nil, nil, nil, nil
	state.round_started_server, state.timer_ambiguous, state.raw_round_timestamp = nil, false, nil
	state.last, state.pending_action, state.message = nil, nil, nil
end

const function is_selection_phase(phase: any): boolean
	return phase == "BeeSelect" or phase == "QuestSelect" or phase == "UpgradeSelect"
end

const function in_round(): boolean
	return state.phase == "InRound" or state.phase == "FinishReady"
end

const function is_new_round_one(a: any): boolean
	if type(a) ~= "table" or a.Round ~= 1 then
		return false
	end
	if state.active_ref ~= nil and a ~= state.active_ref then
		return true
	end
	return state.round == 25 and not in_round()
end

-- Selection events can be reordered. Never infer one screen from another.
function RBC.Receive(kind: string, payload: any, extra: any, active: any, now: number, server: number?)
	if type(payload) ~= "table" then
		return
	end
	if kind == "ChallengeEnd" then
		if type(extra) ~= "table" or type(extra.Rewards) ~= "table" or state.phase == "EndScreen" then
			return
		end
		transition("EndScreen", state.round, now, nil)
		state.rewards = snapshot(extra.Rewards)
		return
	end
	if kind == "RoundStart" or kind == "RoundEnd" then
		const a = payload.ActiveChallenge
		if kind == "RoundEnd" and not a and not active and in_round() then
			RBC.Reset(state.profile)
			return
		end
		if type(a) ~= "table" or not valid_round(a.Round) then
			return
		end
		if state.phase == "EndScreen" then
			if kind == "RoundStart" and RBC.running(a) and (a ~= state.active_ref or a.Round == 1) then
				transition("InRound", a.Round, now, a)
				if type(server) == "number" and server == server then
					state.round_started_server = server
					state.deadline = server + 300
					state.timer_ambiguous = type(extra) == "number"
					state.raw_round_timestamp = if type(extra) == "number" then extra else nil
				else
					state.timer_ambiguous = true
				end
			end
			return
		end
		const new_challenge = kind == "RoundStart" and RBC.running(a) and is_new_round_one(a)
		if a.Round < state.round and not new_challenge then
			return
		end
		if kind == "RoundEnd" then
			if RBC.running(a) or (state.phase == "BetweenRounds" and a.Round == state.round) then
				return
			end
			transition("BetweenRounds", a.Round, now, a)
		elseif RBC.running(a) and (new_challenge or not (a.Round == state.round and (in_round() or state.phase == "BetweenRounds"))) then
			transition("InRound", a.Round, now, a)
			if type(server) == "number" and server == server then
				-- RoboBearGui computes 300 - (p150 - ServerTime), which contradicts start/end mocks.
				-- Track elapsed ServerTime since RoundStart instead of risking false early EXPIRED from p150.
				state.round_started_server = server
				state.deadline = server + 300
				state.timer_ambiguous = type(extra) == "number"
				state.raw_round_timestamp = if type(extra) == "number" then extra else nil
			else
				state.timer_ambiguous = true
			end
		end
		return
	end

	const has_active = type(active) == "table" and valid_round(active.Round)
	if in_round() or state.phase == "EndScreen" then
		return
	end
	if has_active then
		if RBC.running(active) then
			return
		end
		const new_challenge = is_new_round_one(active)
		if active.Round < state.round and not new_challenge then
			return
		end
	elseif state.phase ~= "Idle" and not is_selection_phase(state.phase) then
		return
	elseif active ~= nil then
		return
	end

	const max = if kind == "QuestSelect" then 2 else 4
	if #payload < 1 or #payload > max then
		return
	end
	local usable = false
	for index, option in payload do
		if not integer(index) or index < 1 or index > #payload then
			return
		end
		if kind == "UpgradeSelect" and option == "None" then
			usable = true
		elseif type(option) ~= "table" then
			return
		elseif kind == "UpgradeSelect" then
			usable = usable or (type(option[1]) == "string" and integer(option[2]))
		elseif kind == "QuestSelect" then
			usable = usable or (type(option.Tasks) == "table" and #option.Tasks > 0 and integer(option.Reward))
		elseif kind == "BeeSelect" then
			usable = usable or (option[1] ~= nil and option[2] ~= nil)
		end
	end
	if not usable then return end
	const next_round = if has_active then active.Round else 0
	const free = if kind == "QuestSelect" and integer(extra) then extra else nil
	if state.phase == kind and state.round == next_round and same(state.options, payload) and state.free == free then
		return
	end
	transition(kind, next_round, now, if has_active then active else nil)
	state.options, state.free = snapshot(payload), free
end

function RBC.Sync(active: any, now: number, prompt: boolean?)
	if state.phase == "EndScreen" then
		if (prompt == false and now - state.opened >= 0.35) or (active == nil and now - state.opened > 1) then
			RBC.Reset(state.profile)
		elseif type(active) == "table" and valid_round(active.Round) and RBC.running(active)
			and (active ~= state.active_ref or active.Round == 1) then
			transition("InRound", active.Round, now, active)
			state.timer_ambiguous = true
		end
		return
	end
	if type(active) ~= "table" or not valid_round(active.Round) then
		if active == nil and state.round > 0 and now - state.opened > 1 then
			RBC.Reset(state.profile)
		end
		return
	end
	const new_challenge = active.Round < state.round and RBC.running(active) and is_new_round_one(active)
	if active.Round < state.round and not new_challenge then
		return
	end
	if RBC.running(active) then
		if new_challenge or state.phase ~= "BetweenRounds" or active.Round > state.round then
			if new_challenge or not in_round() or active.Round ~= state.round then
				transition("InRound", active.Round, now, active)
				state.timer_ambiguous = true
			end
		end
	elseif is_selection_phase(state.phase) and (state.round == 0 or active.Round == state.round + 1) then
		-- Preserve early selection offer when ActiveChallenge.Round catches up (or first appears).
		state.round = active.Round
		state.active_ref = active
		state.revision += 1
	elseif state.phase == "Idle" or active.Round > state.round or (in_round() and now - state.opened > 1) then
		transition("BetweenRounds", active.Round, now, active)
	end
end

const function recommendation(action: string, reason: string): any
	return { action = action, reasons = { reason }, score = 0, cost = 0 }
end

const function bonus(choice: any, label: string, points: number)
	choice.score += points
	table.insert(choice.reasons, `{label} {if points >= 0 then "+" else ""}{points}`)
end

const function best(previous: any, candidate: any): any
	if not previous or candidate.score > previous.score
		or (candidate.score == previous.score and (candidate.cost < previous.cost
			or (candidate.cost == previous.cost and candidate.index < previous.index))) then
		return candidate
	end
	return previous
end

const function reroll(choice: any, count: any, cap: any, round: number, cogs: number)
	if integer(count) and integer(cap) and count < cap and valid_round(round) then
		const base = 4 + 8 * (round - 1) / 24
		const cost = math.floor(base + base * 0.5 * count + 0.5)
		if integer(cogs) and cogs >= cost then
			choice.rerollCost = cost
		end
	end
end

const specialists: any = {
	Red = { Precise = true, Spicy = true, Fire = true, Rage = true },
	Blue = { Tadpole = true, Buoyant = true, Bubble = true, Frosty = true },
	White = { Vector = true, Precise = true, Gummy = true, Carpenter = true },
}

function RBC.preset(cfg: any): string
	return if cfg.rbc_preset == "Blue" or cfg.rbc_preset == "White" then cfg.rbc_preset else "Red"
end

function RBC.pick_bee(bees: any, cfg: any, active: any, cogs: number): any
	const preset = RBC.preset(cfg)
	local winner: any = nil
	local digital = false
	for i = 1, 4 do
		const bee = bees[i]
		if not bee or type(bee.Type) ~= "string" or not integer(bee.Lvl) then
			continue
		end
		const choice = recommendation("BEE", bee.Type .. " Bee")
		choice.index = i
		bonus(choice, "level", math.min(bee.Lvl, 30))
		if preset == "White" then
			if bee.Color == "None" then bonus(choice, "Colorless", 10) end
		elseif bee.Color == preset then
			bonus(choice, preset, 30)
		end
		if bee.Gifted then bonus(choice, "Gifted", 12) end
		if specialists[preset][bee.Type] then bonus(choice, "specialist", 20) end
		if bee.Type == "Digital" then
			digital = true
			bonus(choice, "Digital", 100)
		end
		winner = best(winner, choice)
	end
	if winner and not digital and cfg.rbc_reroll_bees then
		reroll(winner, active.RoundBeeRerolls, cfg.rbc_reroll_bees_max, active.Round, cogs)
	end
	return winner
end

const function is_convert(kind: any): boolean
	return kind == "Convert Pollen" or kind == "Make Honey"
end

const function valid_tasks(tasks: any): boolean
	if type(tasks) ~= "table" or #tasks < 1 or #tasks > 3 then return false end
	for i = 1, #tasks do
		if type(tasks[i]) ~= "table" or type(tasks[i].Type) ~= "string" or tasks[i].Type == "" then return false end
	end
	return true
end

const function best_quest(previous: any, candidate: any, by_reward: boolean): any
	if not previous then
		return candidate
	end
	if by_reward and candidate.reward ~= previous.reward then
		return if candidate.reward > previous.reward then candidate else previous
	end
	return best(previous, candidate)
end

function RBC.pick_quest(options: any, cfg: any, active: any, free: number?): any
	const color = RBC.preset(cfg)
	const field = cfg["rbc_best_" .. string.lower(color) .. "_field"]
	const by_reward = cfg.rbc_highest_cog == true
	local winner: any = nil
	local badColor = false
	for i = 1, 2 do
		const q = options[i]
		if type(q) ~= "table" or not valid_tasks(q.Tasks) or not integer(q.Reward) then continue end
		const choice = recommendation("QUEST", `{q.Reward} Cogs`)
		choice.index = i
		choice.reward = q.Reward
		local allowed, mismatch = true, false
		if by_reward then bonus(choice, "reward", q.Reward) end
		for _, objective in q.Tasks do
			if is_convert(objective.Type) and (not cfg.rbc_cog_convert or active.Round > cfg.rbc_cog_max_round) then
				allowed = false
				break
			end
			if objective.Color then
				if objective.Color == color then
					bonus(choice, color, 12)
				else
					mismatch = true
					bonus(choice, "other color", -16)
				end
			end
			if objective.Zone and objective.Zone == (if field == "None" then cfg.field else field) then bonus(choice, "field", 8) end
			if objective.Type == "Defeat Monsters" then bonus(choice, "combat", 4) end
		end
		if allowed then
			winner = best_quest(winner, choice, by_reward)
			if winner == choice then badColor = mismatch end
		end
	end
	if (badColor or not winner) and cfg.rbc_reroll_quests and active.Round >= cfg.rbc_reroll_quests_min
		and free and integer(active.QuestRerolls) and active.QuestRerolls < free then
		winner = winner or recommendation("WAIT", "No suitable quest")
		winner.rerollCost = 0
	end
	return winner
end

const function stacks(active: any, name: string): number
	if type(active.ActiveUpgrades) == "table" then
		for _, entry in active.ActiveUpgrades do
			if type(entry) == "table" and entry[1] == name then
				return if integer(entry[2]) then entry[2] else math.huge
			end
		end
	end
	return 0
end

const upgrade_tags: any = {
	Red = { Flame = 16, Red = 16 },
	Blue = { Bubble = 16, Blue = 16 },
	White = { White = 12, ["Mark Ability"] = 12, ["Buzz Bomb"] = 12 },
}

const function mod_sign(mod: any): number
	const value = if type(mod.Value) == "number" then mod.Value elseif type(mod.MinValue) == "number" then mod.MinValue else nil
	if not value or value ~= value then return 0 end
	if mod.Op == "Mul" then
		return if value > 1 then 1 elseif value < 1 then -1 else 0
	elseif mod.Op == "Add" then
		return if value > 0 then 1 elseif value < 0 then -1 else 0
	end
	return 0
end

const function score_upgrade_mods(choice: any, def: any, color: string)
	if type(def.BuffMods) ~= "table" then return end
	const tags = upgrade_tags[color]
	for _, mod in def.BuffMods do
		if type(mod) ~= "table" or type(mod.Type) ~= "string" then continue end
		const sign = mod_sign(mod)
		if sign == 0 then continue end
		const kind = mod.Type
		const params = if type(mod.Params) == "table" then mod.Params else nil
		const pcolor = params and params.Color
		const ptag = params and params.Tag
		const matches_color = pcolor ~= nil and (pcolor == color or (color == "White" and pcolor == "Colorless"))
		if kind == "PollenBonus" then
			if matches_color then
				bonus(choice, color .. " pollen", sign * 20)
			elseif ptag and tags and tags[ptag] then
				bonus(choice, ptag .. " pollen", sign * tags[ptag])
			end
		elseif kind == "ContainerSpaceMultiplier" or kind == "BaseProductionRate" then
			if matches_color then
				bonus(choice, color .. " " .. (if kind == "ContainerSpaceMultiplier" then "capacity" else "convert"), sign * 12)
			end
		elseif kind == "PollenConversion" then
			if matches_color then
				bonus(choice, color .. " conversion", sign * 4)
			end
		elseif kind == "BeeAttackMultiplier" or kind == "BeeAttack" then
			if matches_color then
				bonus(choice, tostring(pcolor) .. " attack", sign * 8)
			end
		elseif kind == "CriticalChance" and not params and sign > 0 then
			bonus(choice, "crit chance", 6)
		end
	end
end

function RBC.pick_upgrade(options: any, cfg: any, active: any, cogs: number, catalog: any): any
	if not integer(cogs) or type(catalog) ~= "table" or type(active.ActiveUpgrades) ~= "table" then return nil end
	const color = RBC.preset(cfg)
	const allowed: { [string]: boolean } = {}
	if cfg.rbc_upgrades then
		if type(cfg.rbc_upgrade_list) == "string" then
			for entry in string.gmatch(cfg.rbc_upgrade_list, "[^,]+") do
				allowed[string.lower(string.match(entry, "^%s*(.-)%s*$") or "")] = true
			end
		end
		if type(cfg.rbc_upgrade_selected) == "table" then
			for name, enabled in cfg.rbc_upgrade_selected do
				if enabled and type(name) == "string" then
					allowed[string.lower(name)] = true
				end
			end
		end
	end
	const raw_caps = if type(cfg.rbc_upgrade_max_stacks) == "table" then cfg.rbc_upgrade_max_stacks else nil
	local winner: any = nil
	for i = 1, 4 do
		const offer = options[i]
		if type(offer) ~= "table" then continue end
		const name, price = offer[1], offer[2]
		const def = type(name) == "string" and catalog[name]
		if type(def) ~= "table" or not integer(price) or price > cogs or not integer(def.MaxStacks) then continue end
		const raw_cap = raw_caps and raw_caps[name]
		const user_cap = if integer(raw_cap) and (raw_cap :: number) >= 1
			then math.min(raw_cap :: number, def.MaxStacks)
			else def.MaxStacks
		if stacks(active, name) >= user_cap or (cfg.rbc_upgrades and not allowed[string.lower(name)]) then continue end
		const choice = recommendation("UPGRADE", name)
		choice.cost, choice.index, choice.locked = price, i, offer[3] == true
		score_upgrade_mods(choice, def, color)
		if name == "Homepage" and cfg.rbc_homepage then bonus(choice, "Homepage", 10) end
		if choice.locked then table.insert(choice.reasons, "locked") end
		winner = best(winner, choice)
	end
	winner = winner or recommendation("SKIP", "No affordable eligible upgrade")
	if cfg.rbc_reroll_upgrades then
		reroll(winner, active.RoundUpgradeRerolls, cfg.rbc_reroll_upgrades_max, active.Round, cogs)
	end
	return winner
end

function RBC.isDialog(npc: any): boolean
	const tag = npc:GetAttribute("ActionTag")
	if tag == "GivePresentRobo BearXmas2026" then return false end
	if tag == "StartRoboBearChallenge" or tag == "StartRoboBearChallenge2" or tag == "StartRoboBearChallengeRound" then
		return true
	end
	const label = npc:FindFirstChild("NameTag")
	return label ~= nil and label.Text == "Robo Bear"
end

function RBC.dialog(tag: string?, data: any, cfg: any, now: number?, lastBuy: number?, hive: boolean, main: boolean): any
	if tag == nil then
		return recommendation("MANUAL", "Robo Bear dialogue detected. Review the options in the game")
	end
	const continuing = tag == "StartRoboBearChallengeRound"
	if not continuing and tag ~= "StartRoboBearChallenge" and tag ~= "StartRoboBearChallenge2" then
		return nil
	end
	const done = data.Quests and data.Quests.Completed
	if not hive or not main or type(done) ~= "table" or not table.find(done, "Robo1") then
		return recommendation("WAIT", "Check the main place, claimed hive and Robo1")
	end
	const active = data.RoboChallenges and data.RoboChallenges.ActiveChallenge
	if active or continuing then
		if continuing and active and not RBC.running(active) then
			return recommendation("CONTINUE", "Continue this challenge without another pass")
		end
		return recommendation("WAIT", "Check the active challenge")
	end
	const passes = data.Eggs and data.Eggs.RoboPass
	if integer(passes) and passes > 0 then
		const choice = recommendation("START", "Starting manually costs 1 Robo Pass")
		choice.cost = 1
		return choice
	end
	if cfg.rbc_buy_pass and (cfg.rbc_pass_cooldown == 0 or (now and lastBuy and now - lastBuy >= cfg.rbc_pass_cooldown * 60)) then
		return recommendation("PASS", "Check pass availability manually")
	end
	return recommendation("WAIT", "A Robo Pass is required")
end

function RBC.round(active: any, cfg: any, progress: any, server: number?, gold: boolean, fields: any): any
	const round = active.Round
	const tasks = active.ActiveQuest and active.ActiveQuest.Tasks
	local complete = valid_tasks(tasks) and type(progress) == "table" and #progress == #tasks
	local convert = false
	if valid_tasks(tasks) then
		for i = 1, #tasks do
			local p = if type(progress) == "table" then progress[i] else nil
			if type(p) ~= "table" or type(p[1]) ~= "number" or not (p[1] >= 1)
				or type(p[2]) ~= "number" or type(p[3]) ~= "number" or not (p[3] > 0 and p[2] >= p[3]) then
				complete = false
				convert = convert or is_convert(tasks[i].Type)
			end
		end
	end
	const has_server = type(server) == "number" and server == server
	const has_start = type(state.round_started_server) == "number"
	const clock_back = has_server and has_start and server < state.round_started_server
	if has_server and has_start and not clock_back and state.deadline and server >= state.deadline then
		return recommendation("EXPIRED", "Wait for the round result")
	end
	if complete then
		const d = recommendation("FINISH", "All objectives complete")
		d.isQuit = false
		return d
	end
	if round >= cfg.rbc_disable_at_round_min then
		if cfg.rbc_quit_at_round then
			const d = recommendation("QUIT", "Configured stop round reached. Quitting forfeits this round")
			d.isQuit = true
			return d
		elseif cfg.rbc_disable_at_round then
			return recommendation("PAUSE", "Configured manual round reached")
		end
	end

	const color = string.lower(RBC.preset(cfg))
	const field = cfg["rbc_best_" .. color .. "_field"]
	const gear = {
		field = if field and field ~= "None" and fields[field] then field else cfg.field,
		mask = if cfg.rbc_mask and round >= cfg.rbc_mask_min_round then cfg["rbc_" .. color .. "_mask"] else nil,
		tool = if cfg.rbc_tool and round >= cfg.rbc_tool_min_round then cfg["rbc_" .. color .. "_tool"] else nil,
		precise = cfg.rbc_precise and round >= cfg.rbc_precise_min,
		homepage = cfg.rbc_homepage and stacks(active, "Homepage") >= cfg.rbc_homepage_min,
		gold = gold and cfg.rbc_gold_cog and round <= cfg.rbc_gold_cog_max,
		convert = convert,
	}
	const d = recommendation("ROUND", RBC.preset(cfg) .. " preset")
	d.loadout = gear
	for _, item in { gear.field, gear.mask, gear.tool } do
		if item then table.insert(d.reasons, item) end
	end
	if gear.gold then table.insert(d.reasons, "Prioritize Gold Cogmower") end
	if gear.precise then table.insert(d.reasons, "Maintain precision") end
	if gear.homepage then table.insert(d.reasons, "Homepage ready") end
	if convert then table.insert(d.reasons, "Conversion objective") end
	if state.timer_ambiguous or not has_start or clock_back then
		table.insert(d.reasons, "Timer approximate")
	end
	return d
end

function RBC.Publish(choice: any, now: number, log: (string) -> ())
	if not choice or now - state.logged < 0.25 then return end
	local message = `[RBC] Round {state.round} | {choice.action}`
	if choice.index then
		message ..= ` #{choice.index} (score {choice.score})`
	end
	if choice.action == "UPGRADE" then message ..= ` for {choice.cost} Cogs` end
	message ..= " | " .. table.concat(choice.reasons, ", ")
	if choice.rerollCost then message ..= ` | Optional reroll: {choice.rerollCost} Cogs` end
	if message == state.message then return end

	if in_round() then
		state.phase = if choice.action == "FINISH" then "FinishReady" else "InRound"
	end
	state.last, state.logged, state.message = choice, now, message
	-- A suggestion is never an acknowledgement. Only a new observation can retire it.
	if not state.pending_action and (choice.index or choice.action == "START" or choice.action == "CONTINUE"
		or choice.action == "FINISH" or choice.action == "CLAIM" or choice.action == "QUIT") then
		state.pending_action = { action = choice.action, index = choice.index, revision = state.revision }
	end
	log(message)
end

RBC.claim = function()
	return recommendation("CLAIM", "Review the rewards before claiming manually")
end
return RBC
