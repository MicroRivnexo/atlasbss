const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Integrations = require("@s/integrations")
const Services = require("@s/services")
const Remotes = require("@s/remotes")
const FormatNum = require("@s/utils/format").FormatNum

const HttpService = Services.HttpService
const Player = Services.LocalPlayer

const NECTARS = {
	"Comforting Nectar",
	"Motivating Nectar",
	"Satisfying Nectar",
	"Refreshing Nectar",
	"Invigorating Nectar",
}

const KEY_ITEMS = {
	"Ticket",
	"RoyalJelly",
	"Stinger",
	"MagicBean",
	"CloudVial",
	"Gumdrops",
	"Enzymes",
	"Oil",
	"Glue",
	"RedExtract",
	"BlueExtract",
}

const DRIVE_ITEMS = {
	"RedDrive",
	"BlueDrive",
	"WhiteDrive",
	"GlitchedDrive",
}

const function is_valid_url(url: string): boolean
	return url ~= "" and string.find(url, "https://", 1, true) == 1
end

const function Send(payload: { [string]: any }, url_override: string?): boolean
	const url = url_override or StateConfig.webhook_url
	if not is_valid_url(url) then
		return false
	end

	const body, status = Integrations.Req({
		Method = "POST",
		Url = url,
		Headers = { ["Content-Type"] = "application/json" },
		Body = HttpService:JSONEncode(payload),
	}, "Failed to send webhook")

	return body ~= nil or status == 204
end

const function BuildStatusEmbed(title: string): { [string]: any }
	const stats = Player.CoreStats
	const honey = FormatNum(stats.Honey.Value)
	const pollen = FormatNum(stats.Pollen.Value)
	const capacity = FormatNum(stats.Capacity.Value)
	const player_name = if StateConfig.anonymous then "Anonymous" else Player.Name
	const field_name = State.FieldName or "None"

	const fields: { { name: string, value: string, inline: boolean? } } = {
		{ name = "Player", value = player_name, inline = true },
		{ name = "Field", value = field_name, inline = true },
		{ name = "Honey", value = honey, inline = true },
		{ name = "Pollen", value = `{pollen} / {capacity}`, inline = true },
	}

	const cache = Remotes.Cache()
	const eggs = cache.Eggs :: { [string]: number? }

	if StateConfig.webhook_nectars then
		const lines: { string } = {}
		for _, name in NECTARS do
			const started = Remotes.GetBuffInfo(name)
			if started then
				table.insert(lines, `• {name}`)
			end
		end
		if #lines > 0 then
			table.insert(fields, { name = "Active Nectars", value = table.concat(lines, "\n"), inline = true })
		end
	end

	if StateConfig.webhook_planters then
		const lines: { string } = {}
		for _, planter in Remotes.GetPlanters() do
			if planter.Active and not planter.Collected then
				const pct = math.floor((planter.GrowthPercent or 0) * 100)
				table.insert(lines, `• {planter.Type} ({pct}%)`)
			end
		end
		if #lines > 0 then
			table.insert(fields, { name = "Planters", value = table.concat(lines, "\n"), inline = true })
		end
	end

	if StateConfig.webhook_items then
		const lines: { string } = {}
		for _, item in KEY_ITEMS do
			const count = eggs[item]
			if count and count > 0 then
				table.insert(lines, `{item}: {FormatNum(count)}`)
			end
		end
		if #lines > 0 then
			table.insert(fields, { name = "Items", value = table.concat(lines, " | "), inline = false })
		end
	end

	if StateConfig.webhook_drives then
		const lines: { string } = {}
		for _, item in DRIVE_ITEMS do
			const count = eggs[item]
			if count and count > 0 then
				table.insert(lines, `{item}: {FormatNum(count)}`)
			end
		end
		if #lines > 0 then
			table.insert(fields, { name = "Digital Bee Drives", value = table.concat(lines, " | "), inline = false })
		end
	end

	return {
		username = "Atlas Beta",
		avatar_url = Integrations.GetUrl("icon.png"),
		embeds = {
			{
				title = title,
				color = 0x5865F2,
				fields = fields,
				footer = { text = "Atlas Beta" },
			},
		},
	}
end

const function SendStatus(): boolean
	return Send(BuildStatusEmbed("Status Update"))
end

const function SendTest(): boolean
	return Send(BuildStatusEmbed("Atlas Beta — Test Webhook"))
end

return {
	Send = Send,
	BuildStatusEmbed = BuildStatusEmbed,
	SendStatus = SendStatus,
	SendTest = SendTest,
}
