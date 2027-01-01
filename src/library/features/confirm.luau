const Types = require("@s/types")
const State = require("@s/state")

type ConfirmMode = index<Types.SwitchOptions, "ConfirmOn">

return function(title: string, message: Types.Confirm, mode: ConfirmMode): (boolean?) -> boolean
	local expires_at = 0
	local last_message: string? = nil

	return function(value: boolean?): boolean
		if (mode == "Enable" and value == false) or (mode == "Disable" and value == true) then
			expires_at = 0
			return true
		end

		const text = if type(message) == "function" then message() else message
		const now = os.clock()

		if now < expires_at and text == last_message then
			expires_at = 0
			return true
		end

		last_message = text
		expires_at = now + 4
		const notify = assert(State.Notify)
		notify(title, text, { Type = "warning" })
		return false
	end
end
