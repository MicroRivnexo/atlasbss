-- Runtime-only session authorization for Robo Bear's Party Cake (RoboBearXmas26).
-- Never persisted to JSON, never enabled via ImportJSON/LoadConfig/WebSocket/old toggles.
const Config = require("@s/core/config")

export type PendingAction = {
	kind: string,
	sent_at: number,
	round: number?,
	before_pass: number?,
	before_cog: number?,
	before_gumdrops: number?,
	offer_key: string?,
	target_upgrade: string?,
	expected_price: number?,
	before_stacks: number?,
	question_was_visible: boolean?,
	question_box: any?,
	question_opened_at: number?,
}

export type SessionState = {
	active: boolean,
	profile: string?,
	profile_version: number,
	pass_limit: number,
	cog_limit: number,
	gumdrops_allowed: boolean,
	gumdrops_limit: number,
	pass_spent: number,
	cog_spent: number,
	gumdrops_spent: number,
	pending: PendingAction?,
	status: string,
	progress_text: string,
	last_progress: any,
	dialog_started_at: number?,
	dialog_last_click: number?,
	convert_arrived: boolean,
	convert_round: number?,
	convert_retry_at: number?,
	convert_low_pollen: number?,
	convert_last_progress: number?,
	convert_cooldown_until: number?,
	convert_cooldown_round: number?,
	last_quest_key: string?,
}

const Session = {}

const state: SessionState = {
	active = false,
	profile = nil,
	profile_version = 0,
	pass_limit = 0,
	cog_limit = 0,
	gumdrops_allowed = false,
	gumdrops_limit = 0,
	pass_spent = 0,
	cog_spent = 0,
	gumdrops_spent = 0,
	pending = nil,
	status = "Stopped",
	progress_text = "Progress: Waiting for quest data",
	last_progress = nil,
	dialog_started_at = nil,
	dialog_last_click = nil,
	convert_arrived = false,
	convert_low_pollen = nil,
	convert_last_progress = nil,
	convert_cooldown_until = nil,
	convert_cooldown_round = nil,
	last_quest_key = nil,
}

const function non_neg_int(v: any): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v < 0 then
		return 0
	end
	return math.floor(v)
end

const function update_label(id: string, text: string)
	const update = Config.GetUpdateEvent(id)
	if update then
		pcall(update, text)
	end
end

function Session.Get(): SessionState
	return state
end

function Session.IsActive(): boolean
	return state.active == true
end

function Session.SetStatus(text: string)
	if state.status ~= text then
		state.status = text
		update_label("rbc_cake_status", "Status: " .. text)
	end
end

function Session.SetProgress(d: any)
	state.last_progress = d
	if not d then
		state.progress_text = "Progress: Waiting for quest data"
		update_label("rbc_cake_progress", state.progress_text)
		for _, id in { "rbc_cake_rounds", "rbc_cake_quests", "rbc_cake_items", "rbc_cake_spent" } do
			update_label(id, "")
		end
		return
	end
	const line = string.format(
		"Progress: %d/11 | Goo:%d Cogs:%d R5+:%d Combos:%d Gold:%d Honey:%d Mtn:%d Conv:%d Auto:%d DDoS:%d Sticker:%d | Spent P:%d/%d C:%d/%d G:%d/%d",
		d.count or 0,
		d.goo or 0,
		d.cogs or 0,
		d.rounds or 0,
		d.combos or 0,
		d.gold or 0,
		d.honey or 0,
		d.mountain or 0,
		d.convert or 0,
		d.Autocomplete or 0,
		d.DDoS or 0,
		d.sticker or 0,
		state.pass_spent,
		state.pass_limit,
		state.cog_spent,
		state.cog_limit,
		state.gumdrops_spent,
		state.gumdrops_limit
	)
	if line ~= state.progress_text then
		state.progress_text = line
		update_label("rbc_cake_progress", string.format("%d/11 done   Left: %d Goo, %d Cogs", d.count or 0, d.goo or 0, d.cogs or 0))
		update_label("rbc_cake_rounds", string.format("R5+ %d   Combos %d   Gold %d", d.rounds or 0, d.combos or 0, d.gold or 0))
		update_label("rbc_cake_quests", string.format("Honey %d   Mountain %d   Convert %d", d.honey or 0, d.mountain or 0, d.convert or 0))
		update_label("rbc_cake_items", string.format("Autocomplete %d   DDoS %d   Sticker %d", d.Autocomplete or 0, d.DDoS or 0, d.sticker or 0))
		update_label("rbc_cake_spent", string.format("Used: P %d/%d  C %d/%d  G %d/%d", state.pass_spent, state.pass_limit, state.cog_spent, state.cog_limit, state.gumdrops_spent, state.gumdrops_limit))
	end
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

function Session.TrySettlePending(data: any): boolean
	const p = state.pending
	if not p then
		return true
	end
	if type(data) ~= "table" then
		return false
	end
	const rc = data.RoboChallenges
	const active = if type(rc) == "table" and type(rc.ActiveChallenge) == "table" then rc.ActiveChallenge else nil
	const eggs = data.Eggs
	const passes = if type(eggs) == "table" and type(eggs.RoboPass) == "number" then eggs.RoboPass else nil
	const cogs = if type(eggs) == "table" and type(eggs.Cog) == "number" then eggs.Cog else nil
	const gumdrops = if type(eggs) == "table" and type(eggs.Gumdrops) == "number" then eggs.Gumdrops else nil

	if p.kind == "PASS" then
		if active ~= nil and passes ~= nil and p.before_pass ~= nil and passes < p.before_pass then
			Session.RecordPassSpent(p.before_pass - passes)
			state.pending = nil
			return true
		end
		return false
	elseif p.kind == "UPGRADE" then
		if get_upgrade_stacks(active, p.target_upgrade) > (p.before_stacks or 0) then
			const delta = if cogs ~= nil and p.before_cog ~= nil and cogs < p.before_cog then p.before_cog - cogs else 0
			Session.RecordCogSpent(math.max(p.expected_price or 0, delta))
			state.pending = nil
			return true
		end
		return false
	elseif p.kind == "GUMDROP" then
		if gumdrops ~= nil and p.before_gumdrops ~= nil and gumdrops < p.before_gumdrops then
			Session.RecordGumdropSpent(p.before_gumdrops - gumdrops)
			state.pending = nil
			return true
		end
		return false
	end
	return true
end

function Session.Start(cfg: any, profile: string?, profile_version: number?, data: any?): boolean
	if type(cfg) ~= "table" then
		return false
	end
	if data then
		Session.TrySettlePending(data)
	end
	if state.pending and (state.pending.kind == "PASS" or state.pending.kind == "UPGRADE" or state.pending.kind == "GUMDROP") then
		Session.SetStatus("Paused: previous spend awaiting confirmation (" .. state.pending.kind .. ")")
		return false
	end
	state.active = true
	state.profile = profile
	state.profile_version = profile_version or (if Config.GetProfileVersion then Config.GetProfileVersion() else 0)
	state.pass_limit = non_neg_int(cfg.rbc_cake_pass_limit)
	state.cog_limit = non_neg_int(cfg.rbc_cake_cog_limit)
	state.gumdrops_allowed = cfg.rbc_cake_gumdrops == true
	state.gumdrops_limit = if state.gumdrops_allowed then non_neg_int(cfg.rbc_cake_gumdrops_limit) else 0
	state.pass_spent = 0
	state.cog_spent = 0
	state.gumdrops_spent = 0
	state.pending = nil
	state.dialog_started_at = nil
	state.dialog_last_click = nil
	state.convert_arrived = false
	state.convert_round = nil
	state.convert_retry_at = nil
	state.convert_low_pollen = nil
	state.convert_last_progress = nil
	state.convert_cooldown_until = nil
	state.convert_cooldown_round = nil
	state.last_quest_key = nil
	Session.SetStatus(
		string.format(
			"Active (limits: Pass %d, Cog %d, Gumdrops %d)",
			state.pass_limit,
			state.cog_limit,
			state.gumdrops_limit
		)
	)
	if state.last_progress then
		Session.SetProgress(state.last_progress)
	end
	return true
end

function Session.Stop(reason: string?)
	state.active = false
	state.dialog_started_at = nil
	state.dialog_last_click = nil
	state.convert_arrived = false
	state.convert_round = nil
	state.convert_retry_at = nil
	state.convert_low_pollen = nil
	state.convert_last_progress = nil
	state.convert_cooldown_until = nil
	state.convert_cooldown_round = nil
	Session.SetStatus(reason or "Stopped")
end

function Session.ClearPending()
	state.pending = nil
end

function Session.UpdateLimit(kind: string, value: any): boolean
	if not state.active then
		return true
	end
	const limit = non_neg_int(value)
	if kind == "pass" then
		if limit < state.pass_limit then
			state.pass_limit = limit
			Session.SetStatus(string.format("Active (Pass limit lowered to %d)", limit))
			return true
		end
		return false
	elseif kind == "cog" then
		if limit < state.cog_limit then
			state.cog_limit = limit
			Session.SetStatus(string.format("Active (Cog limit lowered to %d)", limit))
			return true
		end
		return false
	elseif kind == "gumdrops" then
		if limit < state.gumdrops_limit then
			state.gumdrops_limit = limit
			Session.SetStatus(string.format("Active (Gumdrops limit lowered to %d)", limit))
			return true
		end
		return false
	end
	return false
end

function Session.RevokeGumdrops()
	state.gumdrops_allowed = false
	state.gumdrops_limit = 0
end

function Session.CanSpendPass(): boolean
	return state.active and state.pass_spent + 1 <= state.pass_limit
end

function Session.RemainingCogBudget(): number
	if not state.active then return 0 end
	return math.max(0, state.cog_limit - state.cog_spent)
end

function Session.CanSpendCog(cost: number): boolean
	return state.active and non_neg_int(cost) == cost and state.cog_spent + cost <= state.cog_limit
end

function Session.CanSpendGumdrop(): boolean
	return state.active and state.gumdrops_allowed and state.gumdrops_spent + 1 <= state.gumdrops_limit
end

function Session.RecordPassSpent(amount: number)
	state.pass_spent += non_neg_int(amount)
	if state.last_progress then Session.SetProgress(state.last_progress) end
end

function Session.RecordCogSpent(amount: number)
	state.cog_spent += non_neg_int(amount)
	if state.last_progress then Session.SetProgress(state.last_progress) end
end

function Session.RecordGumdropSpent(amount: number)
	state.gumdrops_spent += non_neg_int(amount)
	if state.last_progress then Session.SetProgress(state.last_progress) end
end

return Session
