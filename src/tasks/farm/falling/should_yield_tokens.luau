const StateConfig = require("@s/core/config").State
const Items = require("@s/listeners/state").Items
const CheckRange = require("@s/tasks/farm/check_range")

const function count_bucket(
	bucket: { [number]: any }?,
	origin: Vector3?,
	range: number?,
	now: number,
	limit: number,
	seen: { [number]: boolean }?
): number
	if not bucket then
		return 0
	end
	const id_map = Items.TokensIdMap
	local count = 0
	for id, entry in bucket do
		if seen and seen[id] then
			continue
		end
		const token = id_map and id_map[id]
		if token and (token.Collected or token.End <= now or (token.RetryAt and token.RetryAt > now)) then
			continue
		end
		const pos = if typeof(entry) == "Vector3" then entry else entry.Pos
		if pos and CheckRange(pos, origin, range) then
			if seen then
				seen[id] = true
			end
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
	const min_tokens = math.max(1, StateConfig.falling_token_min or 1)
	const seen: { [number]: boolean }? = if min_tokens > 1 then {} else nil

	-- Only count unique, available priority tokens (Sticker, PriorityToken, TokenLink).
	local total = count_bucket(field.Sticker, origin, range, now, min_tokens, seen)
	if total >= min_tokens then
		return true
	end
	total += count_bucket(field.PriorityToken, origin, range, now, min_tokens - total, seen)
	if total >= min_tokens then
		return true
	end
	total += count_bucket(field.TokenLink, origin, range, now, min_tokens - total, seen)
	return total >= min_tokens
end
