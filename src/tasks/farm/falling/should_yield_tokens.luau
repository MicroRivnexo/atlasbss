const StateConfig = require("@s/core/config").State
const Items = require("@s/listeners/state").Items
const CheckRange = require("@s/tasks/farm/check_range")

const function count_bucket(
	bucket: { [number]: any }?,
	origin: Vector3?,
	range: number?,
	now: number,
	limit: number
): number
	if not bucket then
		return 0
	end
	const id_map = Items.TokensIdMap
	local count = 0
	for id, entry in bucket do
		const token = id_map and id_map[id]
		if token and token.End <= now then
			continue
		end
		const pos = if typeof(entry) == "Vector3" then entry else entry.Pos
		if pos and CheckRange(pos, origin, range) then
			count += 1
			if count >= limit then
				return count
			end
		end
	end
	return count
end

return function(context: any, field_name: string): boolean
	if not StateConfig.falling_token_prio then
		return false
	end
	const field = Items.Field and Items.Field[field_name]
	if not field then
		return false
	end
	const now = os.clock()
	const origin = context and context.Origin
	const range = context and context.Range
	const min_tokens = StateConfig.falling_token_min or 6

	-- Always yield immediately to Sticker, PriorityToken, or TokenLink.
	if
		count_bucket(field.Sticker, origin, range, now, 1) > 0
		or count_bucket(field.PriorityToken, origin, range, now, 1) > 0
		or count_bucket(field.TokenLink, origin, range, now, 1) > 0
	then
		return true
	end

	-- Yield when the total field token count (BuffToken + Token) reaches the threshold.
	local total = count_bucket(field.BuffToken, origin, range, now, min_tokens)
	if total >= min_tokens then
		return true
	end
	total += count_bucket(field.Token, origin, range, now, min_tokens - total)
	return total >= min_tokens
end
