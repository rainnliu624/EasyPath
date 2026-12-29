--!strict
-- The default Mover: drives a Humanoid.
local RunService = game:GetService("RunService")

local Types = require(script.Parent.Types)

-- Humanoid:MoveTo gives up after 8 seconds, so long walks are renewed.
local RENEW_INTERVAL = 2

local HumanoidMover = {}
HumanoidMover.__index = HumanoidMover

type Fields = {
	_humanoid: Humanoid,
	_root: BasePart,
	_feetOffset: number,
	_target: Vector3?,
	_climbing: boolean,
	_renewAt: number,
}
export type HumanoidMover = typeof(setmetatable({} :: Fields, HumanoidMover))

local function getFeetOffset(model: Model, humanoid: Humanoid, root: BasePart): number
	local offset = root.Size.Y / 2 + humanoid.HipHeight
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		-- R6 leaves the legs out of HipHeight.
		local leg = model:FindFirstChild("Left Leg") or model:FindFirstChild("Right Leg")
		if leg and leg:IsA("BasePart") then
			offset += leg.Size.Y
		end
	end
	return offset
end

-- Returns a mover, or nil and the reason the model cannot have one.
function HumanoidMover.new(model: Model): (HumanoidMover?, string?)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil, "it has no Humanoid"
	end
	local root = humanoid.RootPart or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not root or not root:IsA("BasePart") then
		return nil, "it has no HumanoidRootPart or PrimaryPart"
	end
	return setmetatable({
		_humanoid = humanoid,
		_root = root,
		_feetOffset = getFeetOffset(model, humanoid, root),
		_target = nil :: Vector3?,
		_climbing = false,
		_renewAt = 0,
	}, HumanoidMover),
		nil
end

function HumanoidMover.TakeServerOwnership(self: HumanoidMover)
	if
		RunService:IsServer()
		and self._root:IsDescendantOf(workspace)
		and self._root:CanSetNetworkOwnership()
	then
		self._root:SetNetworkOwner(nil)
	end
end

function HumanoidMover.MoveTo(self: HumanoidMover, position: Vector3, climbing: boolean)
	local now = os.clock()
	if climbing then
		-- The waypoint is overhead, so walk into the truss rather than towards it.
		local offset = position - self._root.Position
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local look = self._root.CFrame.LookVector
		self._humanoid:Move(if flat.Magnitude > 0.5 then flat.Unit else Vector3.new(look.X, 0, look.Z).Unit)
	elseif self._target ~= position or self._climbing or now >= self._renewAt then
		self._renewAt = now + RENEW_INTERVAL
		self._humanoid:MoveTo(position)
	end
	self._target = position
	self._climbing = climbing
end

function HumanoidMover.Jump(self: HumanoidMover)
	self._humanoid.Jump = true
end

function HumanoidMover.Stop(self: HumanoidMover)
	self._target = nil
	self._climbing = false
	self._humanoid:Move(Vector3.zero)
	self._humanoid:MoveTo(self._root.Position)
end

function HumanoidMover.GetPosition(self: HumanoidMover): Vector3
	return self._root.Position
end

function HumanoidMover.GetFeetPosition(self: HumanoidMover): Vector3
	return self._root.Position - Vector3.new(0, self._feetOffset, 0)
end

function HumanoidMover.GetSpeed(self: HumanoidMover): number
	return self._humanoid.WalkSpeed
end

function HumanoidMover.IsGrounded(self: HumanoidMover): boolean
	if self._humanoid.FloorMaterial ~= Enum.Material.Air then
		return true
	end
	local state = self._humanoid:GetState()
	return state == Enum.HumanoidStateType.Climbing or state == Enum.HumanoidStateType.Swimming
end

function HumanoidMover.GetProblem(self: HumanoidMover): Types.FailureReason?
	if not self._root:IsDescendantOf(workspace) then
		return "ModelRemoved"
	elseif self._humanoid.Health <= 0 or self._humanoid:GetState() == Enum.HumanoidStateType.Dead then
		return "Died"
	elseif self._root.Anchored then
		return "RootAnchored"
	end
	return nil
end

return HumanoidMover
