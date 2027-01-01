-- Pure decisions for the 2026 quest. Never infer quest credit from a click or an offer.
const Cake = { id = "RoboBearXmas26" }
const goals = {
	goo = 134217728, cogs = 512, rounds = 64, combos = 32, gold = 8,
	honey = 4, mountain = 2, convert = 2, Autocomplete = 1, DDoS = 1, sticker = 1,
}
const totals = {
	["RBCRound5+Completions"] = "rounds",
	RBCHiveCombosActivated = "combos",
	RBCAutocompletePurchased = "Autocomplete",
	RBCDDoSPurchased = "DDoS",
}
const tags = {
	["Make Honey"] = "honey",
	["Convert Pollen"] = "convert",
	["Collect Mountain Top Field Pollen"] = "mountain",
}

const function valid(n: any): boolean
	return type(n) == "number" and n >= 0 and n < math.huge
end

const function consistent(p: any): boolean
	return type(p) == "table" and valid(p[1]) and valid(p[2]) and valid(p[3]) and p[3] > 0
		and math.abs(p[1] - math.min(1, p[2] / p[3])) < 0.000001 and (p[1] >= 1) == (p[2] >= p[3])
end

const function objective(t: any): string?
	if t.Type == "Collect Goo" then return "goo" end
	if t.Type == "Collect Items" and t.Item == "Cog" then return "cogs" end
	if t.Type == "Defeat Monsters" and t.MonsterType == "Golden Cogmower" then return "gold" end
	if t.Type == "Have Total" and t.Temporary then return totals[t.Tag] end
	if t.Type == "Complete RBC Quests" then return tags[t.Tag] end
	if t.Type == "Obtain To Give" and t.NPC == "Robo Bear" then
		const pack = t.Pack
		if type(pack) == "table" and pack.Category == "Sticker" and type(pack.Type) == "table"
			and #pack.Type == 2 and pack.Type[1] == "Barcode" and pack.Type[2] == "Pink Cupcake" then
			return "sticker"
		end
	end
	return nil
end

function Cake.read(tasks: any, progress: any): any
	if type(tasks) ~= "table" or #tasks ~= 11 or type(progress) ~= "table" or #progress ~= 11 then return nil end
	const d: any = { count = 0, needRun = false }
	for i = 1, 11 do
		const t, p = tasks[i], progress[i]
		if type(t) ~= "table" or not consistent(p) then return nil end
		const k = objective(t)
		if not k or d[k] ~= nil or goals[k] ~= p[3] or (if k == "sticker" then t.Pack.Amount else t.Amount) ~= p[3] then
			return nil
		end
		d[k] = math.max(0, p[3] - p[2])
		if d[k] == 0 then
			d.count += 1
		elseif k ~= "goo" and k ~= "sticker" then
			d.needRun = true
		end
	end
	return d
end

function Cake.quest(options: any, d: any, preferred: number?): number?
	local winner, best = nil, -1
	for i = 1, 2 do
		const q = options[i]
		if type(q) ~= "table" or type(q.Tasks) ~= "table" or #q.Tasks == 0 or #q.Tasks > 3 or not valid(q.Reward) then
			continue
		end
		local score = (if i == preferred then 100 else 0) + math.min(99, q.Reward)
		local ok = true
		const found = {}
		for j = 1, #q.Tasks do
			const t = q.Tasks[j]
			if type(t) ~= "table" or type(t.Type) ~= "string" or t.Type == "" then ok = false break end
			const tag = if t.Type == "Collect Pollen" and t.Zone == "Mountain Top Field" then "mountain" else tags[t.Type]
			if tag and d[tag] > 0 and not found[tag] then
				score += 1000
				found[tag] = true
			end
			if t.Type == "Collect Goo" and d.goo > 0 then score += 50 end
		end
		if ok and score > best then winner, best = i, score end
	end
	return winner
end

const function coord(n: any, prefix: string): number?
	if type(n) == "string" then n = tonumber(string.match(n, "^" .. prefix .. "(%d+)$") or n) end
	return if valid(n) and n > 0 and n % 1 == 0 then n else nil
end

function Cake.bee(options: any, active: any, combos: any, d: any, preferred: number?): number?
	if d.combos == 0 or type(combos) ~= "table" or type(active) ~= "table" then return preferred end
	local best, winner = 0, preferred
	for _, combo in combos do
		if type(combo) ~= "table" or type(combo.Slots) ~= "table" then continue end
		local remaining = 0
		const available = {}
		for _, slot in combo.Slots do
			const x, y = slot[1], slot[2]
			const col = active["x" .. x] or active[x]
			if col and (col["y" .. y] or col[y]) then continue end
			remaining += 1
			for i, cell in options do
				if coord(cell[1], "x") == x and coord(cell[2], "y") == y then available[i] = true end
			end
		end
		for i = 1, 4 do
			if not available[i] then continue end
			const score = 100 / remaining + (if i == preferred then 1 else 0)
			if score > best then best, winner = score, i end
		end
	end
	return winner
end

-- Only two named purchases are allowed. Never use an unrelated upgrade or a paid reroll.
function Cake.upgrade(options: any, live: any, stacks: any, d: any, cogs: number, budget: number): (number?, number?)
	if type(live) ~= "table" or #options ~= #live or type(stacks) ~= "table" or not valid(cogs) or not valid(budget) then
		return nil, nil
	end
	const owned = {}
	for _, entry in stacks do
		if type(entry) ~= "table" or type(entry[1]) ~= "string" then return nil, nil end
		owned[entry[1]] = true
	end
	local winner, price = nil, nil
	for i, offer in options do
		const current = live[i]
		if offer == "None" and current == "None" then continue end
		if type(offer) ~= "table" or type(current) ~= "table" or offer[1] ~= current[1] or offer[2] ~= current[2] then
			return nil, nil
		end
		const name, cost = offer[1], offer[2]
		if (name == "Autocomplete" or name == "DDoS") and d[name] > 0 and not owned[name]
			and valid(cost) and cost % 1 == 0 and cost <= cogs and cost <= budget then
			if not winner or (name == "Autocomplete" and d.combos > 0) or (d.combos == 0 and cost < price) then
				winner, price = i, cost
			end
		end
	end
	return winner, price
end

function Cake.option(text: string, previous: number?): string?
	const label = string.match(text, "^%s*•%s*(.-)%s*$") or string.match(text, "^%s*(.-)%s*$")
	if previous == nil and label == "Spend 1 Robo Pass to start Robo Bear's Challenge." then return "PASS" end
	if previous and previous >= 1 and previous < 25 and label == `Start Round {previous + 1} of Robo Bear's Challenge.` then
		return "NEXT"
	end
	return nil
end

function Cake.route(tasks: any, progress: any): any
	if type(tasks) ~= "table" or #tasks == 0 or #tasks > 3 or type(progress) ~= "table" or #progress ~= #tasks then return nil end
	const route: any = { finish = true, convert = false, goo = false }
	for i = 1, #tasks do
		const t, p = tasks[i], progress[i]
		if type(t) ~= "table" or type(t.Type) ~= "string" or t.Type == "" or not consistent(p) then return nil end
		if p[1] >= 1 then continue end
		route.finish = false
		if t.Type == "Convert Pollen" or t.Type == "Make Honey" then
			route.convert = true
			if t.Type == "Convert Pollen" then route.remaining = p[3] - p[2] end
		elseif t.Type == "Defeat Monsters" then
			route.mob = t.MonsterType
		else
			route.field = route.field or t.Zone
			route.color = route.color or t.Color
			route.goo = route.goo or t.Type == "Collect Goo"
		end
	end
	return route
end

function Cake.finish(route: any, round: number, label: string, button: string): boolean
	return route ~= nil and route.finish == true and label == `ROUND:{round}` and button == "FINISH"
end

return Cake
