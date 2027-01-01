const State = require("@s/state")
const WAIT_OFFSET = Vector3.new(0, 0, 2)

const Walk = require("@s/movement/walk")
const Stopped = Walk.Stopped
const MoveTowardFor = Walk.MoveTowardFor
const Jump = Walk.Jump
const WaitUntilLanded = Walk.WaitUntilLanded

const function DropWait(_target: Vector3): boolean
	task.wait(0.5)
	return WaitUntilLanded(State.Character, State.Humanoid)
end

const function TunnelBearDrop(target: Vector3): boolean
	const humanoid, root = State.Humanoid, State.Root
	-- Brake high WalkSpeed buffs before stepping into the narrow Tunnel Bear drop-in gap
	Walk.BrakeToSpeed(humanoid, root, 8, 0.25)
	task.wait(0.1)
	if not MoveTowardFor(humanoid, root, target, 1.4, 24, 2) then
		return false
	end
	return MoveTowardFor(humanoid, root, target + WAIT_OFFSET, 1.0, 22, 2)
end

const function Night(target: Vector3): boolean
	const character, humanoid, root = State.Character, State.Humanoid, State.Root
	Walk.BrakeToSpeed(humanoid, root, 16, 0.2)
	task.wait(0.15)

	if Stopped(humanoid) then
		return false
	end

	Jump()
	return MoveTowardFor(humanoid, root, target, 1.2, 32, 3) and WaitUntilLanded(character, humanoid)
end

return {
	DropWait = DropWait,
	TunnelBearDrop = TunnelBearDrop,
	Night = Night,
}
