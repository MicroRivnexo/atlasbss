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

const Stats: { [string]: number } = {
	["Total Planters"] = 0,
	["Total Sprouts"] = 0,
	["Quests Done"] = 0,
}

const function count_map(map: any): number
	if type(map) ~= "table" then
		return 0
	end
	local count = 0
	for _ in map do
		count += 1
	end
	return count
end

const function truncate_start(text: string, limit: number): string
	if #text <= limit then
		return text
	end
	return "..." .. string.sub(text, #text - (limit - 4))
end

const function truncate_end(text: string, limit: number): string
	if #text <= limit then
		return text
	end
	return string.sub(text, 1, limit - 3) .. "..."
end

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

const function get_balloon_label(body: Instance, name: string): string?
	const bar = body:FindFirstChild(name, true)
	const label = if bar then bar:FindFirstChild("TextLabel") else nil
	return if label and label:IsA("TextLabel") then label.Text else nil
end

const function format_hive_balloon(cache: any): string?
	const parts: { string } = {}
	local pollen = 0
	local balloon_blessing: number?

	const spawn_pos = Player.SpawnPos and Player.SpawnPos.Value
	const balloons_folder = workspace:FindFirstChild("Balloons")
	const hive_balloons = if balloons_folder then balloons_folder:FindFirstChild("HiveBalloons") else nil
	if spawn_pos and hive_balloons then
		const spawn_x = spawn_pos.Position.X
		for _, instance in hive_balloons:GetChildren() do
			const root = instance:FindFirstChild("BalloonRoot")
			const body = instance:FindFirstChild("BalloonBody")
			if root and body and root:IsA("BasePart") and math.abs(root.Position.X - spawn_x) < 1 then
				const pollen_text = string.gsub(get_balloon_label(body, "Bar") or "", ",", "")
				const blessing_text = string.match(get_balloon_label(body, "BlessingBar") or "", "%d+")
				pollen = tonumber(pollen_text) or 0
				balloon_blessing = if blessing_text then tonumber(blessing_text) else nil
				break
			end
		end
	end

	if pollen == 0 and cache and type(cache.HiveBalloon) == "table" and type(cache.HiveBalloon.Pollen) == "number" then
		pollen = cache.HiveBalloon.Pollen
	end

	if pollen > 0 then
		const suffix = if balloon_blessing then ` (x{balloon_blessing})` else ""
		table.insert(parts, `Balloon Pollen: {FormatNum(pollen)}{suffix}`)
	end

	const start, blessing = Remotes.GetBuffInfo("Balloon Blessing")
	if type(blessing) == "number" then
		const time_left = if type(start) == "number" then math.max(3600 - (workspace:GetServerTimeNow() - start), 0) else nil
		const suffix = if time_left then ` ({math.floor(time_left / 60)}m)` else ""
		table.insert(parts, `Balloon Blessing: x{blessing + 1}{suffix}`)
	end

	return if #parts > 0 then table.concat(parts, "\n") else nil
end

const function format_stickers(cache: any): string?
	const stickers = cache and cache.Stickers
	if type(stickers) ~= "table" then
		return nil
	end
	const book_count = count_map(stickers.Book)
	const inbox_count = count_map(stickers.Inbox)
	const stack = if type(stickers.Stack) == "table" then stickers.Stack else nil
	const stack_count = if stack and type(stack.IDs) == "table" then count_map(stack.IDs) else 0
	return `Book: {book_count} | Inbox: {inbox_count} | Stack: {stack_count}`
end

const function format_beequips(cache: any): string?
	const bq = cache and cache.Beequips
	if type(bq) ~= "table" then
		return nil
	end
	const case_count = if type(bq.Case) == "table" then #bq.Case else 0
	const storage_count = if type(bq.Storage) == "table" then #bq.Storage else 0
	const inbox_count = if type(bq.Inbox) == "table" then #bq.Inbox else 0
	const case_cap = if type(bq.CaseSize) == "number" then `/{bq.CaseSize}` else ""
	const storage_cap = if type(bq.StorageSize) == "number" then `/{bq.StorageSize}` else ""
	return `Case: {case_count}{case_cap} | Storage: {storage_count}{storage_cap} | Inbox: {inbox_count}`
end

const function format_dapper_shop(): string?
	const shop_tools = Services.ReplicatedStorage:FindFirstChild("ShopTools")
	const mod = if shop_tools then shop_tools:FindFirstChild("CyclingShopTools") else nil
	if not mod then
		return nil
	end
	const ok, cycling = pcall(require, mod)
	if not ok or type(cycling) ~= "table" or type(cycling.GetCache) ~= "function" then
		return nil
	end
	const ok_c, offers = pcall(cycling.GetCache)
	if not ok_c or type(offers) ~= "table" then
		return nil
	end

	const lines: { string } = {}
	for i = 1, 6 do
		const offer = offers[`Dapper Bundle {i}`]
		if type(offer) ~= "table" then
			continue
		end
		if i == 1 and type(offer.NextUpdate) == "number" then
			table.insert(lines, `Resets <t:{math.floor(offer.NextUpdate)}:R>`)
		end
		const name = offer.DisplayName or `Bundle {i}`
		const packs = offer.Packs
		const quality = if type(packs) == "table" and type(packs[1]) == "table" and type(packs[1].Quality) == "number"
			then packs[1].Quality
			else nil
		const suffix = if quality then ` - {math.round(quality * 50) / 10} potential` else ""
		table.insert(lines, `• {name}{suffix}`)
	end
	if #lines == 0 then
		return nil
	end
	return truncate_end(table.concat(lines, "\n"), 1020)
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

	if Stats["Total Planters"] > 0 or Stats["Total Sprouts"] > 0 or Stats["Quests Done"] > 0 then
		table.insert(fields, {
			name = "Session Stats",
			value = `Planters: {Stats["Total Planters"]} | Sprouts: {Stats["Total Sprouts"]} | Quests: {Stats["Quests Done"]}`,
			inline = false,
		})
	end

	const cache = Remotes.Cache() :: any
	const eggs = (if type(cache) == "table" and type(cache.Eggs) == "table" then cache.Eggs else {}) :: { [string]: number? }

	if StateConfig.webhook_balloon then
		const balloon_text = format_hive_balloon(cache)
		if balloon_text then
			table.insert(fields, { name = "Hive Balloon", value = balloon_text, inline = false })
		end
	end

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
		const drives = cache and cache.MiscInfo and cache.MiscInfo.DBDrives
		if type(drives) == "table" and type(drives.Counts) == "table" then
			for i, name in DRIVE_ITEMS do
				const count = drives.Counts[i]
				if type(count) == "number" then
					table.insert(lines, `{name}: {math.min(count, 500)}`)
				end
			end
		else
			for _, item in DRIVE_ITEMS do
				const count = eggs[item]
				if count and count > 0 then
					table.insert(lines, `{item}: {FormatNum(count)}`)
				end
			end
		end
		if #lines > 0 then
			table.insert(fields, { name = "Digital Bee Drives", value = table.concat(lines, " | "), inline = false })
		end
	end

	if StateConfig.webhook_stickers then
		const sticker_text = format_stickers(cache)
		if sticker_text then
			table.insert(fields, { name = "Stickers", value = sticker_text, inline = true })
		end
	end

	if StateConfig.webhook_beequips then
		const beequip_text = format_beequips(cache)
		if beequip_text then
			table.insert(fields, { name = "Beequips", value = beequip_text, inline = true })
		end
	end

	if StateConfig.webhook_dappershop then
		const shop_text = format_dapper_shop()
		if shop_text then
			table.insert(fields, { name = "Dapper Bear Shop", value = shop_text, inline = false })
		end
	end

	if StateConfig.webhook_console and State.Console and State.Console.GetLines then
		const lines = State.Console.GetLines()
		if #lines > 0 then
			const start_idx = math.max(1, #lines - 11)
			const recent: { string } = {}
			for i = start_idx, #lines do
				table.insert(recent, lines[i])
			end
			const body = truncate_start(string.gsub(table.concat(recent, "\n"), "```", "'''"), 1000)
			table.insert(fields, { name = "Console", value = "```\n" .. body .. "\n```", inline = false })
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

const function SendQuestDone(npc: string, quest_title: string): boolean
	Stats["Quests Done"] += 1
	if not StateConfig.webhook or not StateConfig.webhook_quest_done or not is_valid_url(StateConfig.webhook_url) then
		return false
	end
	const player_name = if StateConfig.anonymous then "Anonymous" else Player.Name
	return Send({
		username = "Atlas Beta",
		avatar_url = Integrations.GetUrl("icon.png"),
		embeds = {
			{
				title = "Quest Completed",
				color = 0x57F287,
				fields = {
					{ name = "Player", value = player_name, inline = true },
					{ name = "NPC", value = npc, inline = true },
					{ name = "Quest", value = quest_title, inline = false },
				},
				footer = { text = "Atlas Beta" },
			},
		},
	})
end

const function SendStatus(): boolean
	return Send(BuildStatusEmbed("Status Update"))
end

const function SendTest(): boolean
	return Send(BuildStatusEmbed("Atlas Beta — Test Webhook"))
end

return {
	Stats = Stats,
	Send = Send,
	BuildStatusEmbed = BuildStatusEmbed,
	SendQuestDone = SendQuestDone,
	SendStatus = SendStatus,
	SendTest = SendTest,
}
