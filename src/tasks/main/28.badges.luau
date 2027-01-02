const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const SecureCall = require("@s/remotes/secure_call")
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")

const BadgesModule = require(ReplicatedStorage.Badges) :: {
	GetSets: () -> { [string]: any }?,
	GetSetData: (name: string, data: any) -> {
		PercentProgress: number,
		LastTier: number?,
		NextTier: any?,
		TierName: string?,
		CurrentAmount: number?,
		GoalAmount: number?,
	}?,
}

local next_claim = 0
local current_badge: { Field: string, Name: string, Tier: number, CheckedAt: number }?

const function field_to_badge(field_name: string): string
	local name = string.gsub(field_name, " Field", "")
	name = string.gsub(name, " Patch", "")
	name = string.gsub(name, " Forest", "")
	return name
end

const function maybe_claim_badges()
	if not StateConfig.badges_claim or os.clock() < next_claim then
		return
	end

	next_claim = os.clock() + 15
	const data = Remotes.Cache()
	const sets = SecureCall(BadgesModule.GetSets, ReplicatedStorage.Badges)
	if not sets then
		return
	end

	const console = assert(State.Console)
	for set_name in sets do
		if not State.Active or not StateConfig.autofarm or not StateConfig.badges_claim or State.Context.Cancelled then
			return
		end
		const info = SecureCall(BadgesModule.GetSetData, ReplicatedStorage.Badges, set_name, data)
		if info and info.NextTier and info.PercentProgress == 1 then
			console.Log("Claiming badge:", info.TierName or set_name)
			Remotes.Event.BadgeEvent("Collect", set_name)
			task.wait(0.5)
		end
	end
end

const function pick_badge_field(): (string?, string?, number?)
	const data = Remotes.Cache()
	const prio = StateConfig.badges_prio

	local best_field: string?
	local best_name: string?
	local best_tier = 0
	local best_needed = math.huge

	for _, field_name in Field.AllFields do
		if StateConfig.badges_bl[field_name] then
			continue
		end

		const badge_name = field_to_badge(field_name)
		const info = SecureCall(BadgesModule.GetSetData, ReplicatedStorage.Badges, badge_name, data)
		if not info or info.PercentProgress >= 1 then
			continue
		end

		const tier = info.LastTier or 0
		const needed = (info.GoalAmount or 0) - (info.CurrentAmount or 0)

		const is_better = if not best_field
			then true
			elseif prio == "Highest Level" then tier > best_tier
			elseif prio == "Lowest Level" then tier < best_tier
			else needed < best_needed

		if is_better then
			best_field = field_name
			best_name = badge_name
			best_tier = tier
			best_needed = needed
		end
	end

	return best_field, best_name, best_tier
end

Manager.Add("badges", function()
	maybe_claim_badges()

	if not StateConfig.badges then
		current_badge = nil
		if not StateConfig.badges_claim then
			Manager.EnabledTasks.badges = nil
		end
		return true
	end

	if current_badge and os.clock() - current_badge.CheckedAt > 3 then
		const info = SecureCall(BadgesModule.GetSetData, ReplicatedStorage.Badges, current_badge.Name, Remotes.Cache())
		if not info or info.PercentProgress >= 1 or (info.LastTier or 0) ~= current_badge.Tier then
			current_badge = nil
		else
			current_badge.CheckedAt = os.clock()
		end
	end

	if not current_badge then
		const field_name, badge_name, tier = pick_badge_field()
		if not field_name or not badge_name or not tier then
			const notify = State.Notify
			if notify then
				notify("Farm Badges", "No badges found")
			end
			Config.Set("badges", false)
			return true
		end

		current_badge = {
			Field = field_name,
			Name = badge_name,
			Tier = tier,
			CheckedAt = os.clock(),
		}
	end

	const badge = assert(current_badge)
	if badge.Field ~= State.FieldName then
		Field.Set(badge.Field, true)
	end

	const console = assert(State.Console)
	console.Status(true, `Farming badge in {badge.Field}`)
	return "farm"
end)

const function refresh()
	current_badge = nil
	const enabled = StateConfig.badges or StateConfig.badges_claim
	Manager.Cancel("badges", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("badges", refresh)
Config.OnChange("badges_claim", refresh)
return nil
