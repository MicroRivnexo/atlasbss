const Tasks = require("@s/core/tasks")
const Config = require("@s/core/config")
const Remotes = require("@s/remotes")
const FormatTime = require("@s/utils/format").FormatTime

const GetUpdateEvent = Config.GetUpdateEvent

const BOSSES = {
	{ Id = "timer_commando", Label = "Commando Chick", Spawner = "Commando Chick" },
	{ Id = "timer_crab", Label = "Coconut Crab", Spawner = "CoconutCrab" },
	{ Id = "timer_tunnel_bear", Label = "Tunnel Bear", Spawner = "TunnelBear" },
	{ Id = "timer_king_beetle", Label = "King Beetle", Spawner = "King Beetle Cave" },
	{ Id = "timer_stump_snail", Label = "Stump Snail", Spawner = "StumpSnail" },
}

const updaters: { { Update: (value: any) -> (), Label: string, Spawner: string } } = {}
for _, boss in BOSSES do
	const update = GetUpdateEvent(boss.Id)
	if update then
		table.insert(updaters, {
			Update = update,
			Label = boss.Label,
			Spawner = boss.Spawner,
		})
	end
end

if #updaters == 0 then
	return false
end

const function format_status(remaining: number?): string
	if remaining == nil then
		return "?"
	elseif remaining <= 0 then
		return "Ready"
	else
		return FormatTime(remaining)
	end
end

Tasks.Add("combat_timers", function()
	while true do
		for _, entry in updaters do
			const remaining = Remotes.GetMobCooldown(entry.Spawner)
			entry.Update(`{entry.Label}: {format_status(remaining)}`)
		end
		task.wait(1)
	end
end)

return true
