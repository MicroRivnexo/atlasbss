const State = require("@s/state")

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer

const Movement = require("@s/movement/walk")
const Stopped = Movement.Stopped
const Jump = Movement.Jump

const function Reset(_target: Vector3): boolean
	State.Humanoid.Health = 0
	Player.CharacterAdded:Wait()

	task.wait(1)
	return not Stopped(State.Humanoid)
end

const function jump_to(target: Vector3, coconut: boolean): boolean
	const humanoid, root = State.Humanoid, State.Root
	const x, y, z = target.X, target.Y, target.Z + (if coconut then 10 else 0)
	const end_time = os.clock() + 2

	while not Stopped(humanoid) and os.clock() < end_time do
		const pos = root.Position
		const height = math.abs(pos.Y - y)

		const dx = x - pos.X
		const dz = z - pos.Z
		const distance = dx * dx + dz * dz

		if
			coconut and height < 2 and humanoid:GetState() == Enum.HumanoidStateType.Landed
			or not coconut and distance < 16
		then
			return true
		end

		if coconut or height > 2 then
			Jump()
		end

		Movement.MoveScaled(humanoid, root, Vector3.new(x, y, z), if coconut then 36 else 32, 2.5)
		RunService.PreRender:Wait()
	end

	return false
end

const function MultiJump(target: Vector3): boolean
	return jump_to(target, false)
end

const function CoconutJump(target: Vector3): boolean
	return jump_to(target, true)
end

return {
	Reset = Reset,
	MultiJump = MultiJump,
	CoconutJump = CoconutJump,
}
