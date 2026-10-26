-- NpcAnimator：拍卖 NPC 的程序化关节动作（idle 呼吸 / auction 举手）
--
-- 纯程序化，不依赖官方 animation assetId：只改 6 个 Motor6D 的 C0。
-- 角色模型（scripts/npc_models/NpcModels）自带 NpcRig 属性，CharacterViewport 见到它
-- 就不会去加载 Animation 轨道，而是走这个模块。
--
-- 角度约定（实测）：肩关节局部 X 轴负角度是向外抬，-140 度接近举手过头；
-- 正角度会把手臂转进躯干。
--
-- 用法：
--   NpcAnimator.apply(model, "idle")     -- 循环呼吸 + 双臂轻摆
--   NpcAnimator.apply(model, "auction")  -- 右手举手出价一次，播完自动回 idle
--   NpcAnimator.stop(model)              -- 停止并回到 rest 姿态
--   NpcAnimator.getAction(model)         -- "idle" / "auction" / nil

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local NpcAnimator = {}

local BREATH = 0.02
local BREATH_SPEED = 2.1
local SWAY_DEG = 4
local SWAY_SPEED = 1.6

local AUCTION_ANGLE = -140
local AUCTION_UP = 0.34
local AUCTION_HOLD = 0.55
local AUCTION_DOWN = 0.36

local states = setmetatable({}, { __mode = "k" })
local heartbeat = nil

local function findJoint(model, name)
	local torso = model:FindFirstChild("Torso")
	local joint = torso and torso:FindFirstChild(name)
	if joint and joint:IsA("Motor6D") then
		return joint
	end
	return nil
end

local function bind(model)
	local torso = model:FindFirstChild("Torso")
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootJoint = root and root:FindFirstChild("RootJoint")
	if torso == nil or rootJoint == nil then
		return nil, "缺少 Torso / RootJoint"
	end
	local rightShoulder = findJoint(model, "Right Shoulder")
	if rightShoulder == nil then
		return nil, "缺少 Right Shoulder"
	end
	return {
		rootJoint = rootJoint,
		baseRoot = rootJoint.C0,
		rightShoulder = rightShoulder,
		baseRight = rightShoulder.C0,
		leftShoulder = findJoint(model, "Left Shoulder"),
		baseLeft = (findJoint(model, "Left Shoulder") or {}).C0,
	}
end

local function applyIdle(state, time)
	local breath = math.sin(time * BREATH_SPEED) * BREATH
	local sway = math.sin(time * SWAY_SPEED) * SWAY_DEG
	state.rootJoint.C0 = state.baseRoot * CFrame.new(0, breath, 0)
	state.rightShoulder.C0 = state.baseRight * CFrame.Angles(math.rad(sway), 0, 0)
	if state.leftShoulder then
		state.leftShoulder.C0 = state.baseLeft * CFrame.Angles(math.rad(-sway), 0, 0)
	end
end

local function ensureHeartbeat()
	if heartbeat then
		return
	end
	heartbeat = RunService.Heartbeat:Connect(function(deltaTime)
		for model, state in pairs(states) do
			if model == nil or model.Parent == nil then
				states[model] = nil
			elseif state.mode == "idle" then
				state.time += deltaTime
				applyIdle(state, state.time)
			end
		end
	end)
end

local function restoreIdle(model, state)
	state.mode = "idle"
	state.time = 0
	applyIdle(state, 0)
	if states[model] ~= state then
		states[model] = state
	end
end

local function playAuction(model, state)
	state.mode = "auction"
	-- 先把 idle 的残留姿态 tween 回 rest，再抬到 -140 度，避免角度叠加
	local infoUp = TweenInfo.new(AUCTION_UP, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local infoDown = TweenInfo.new(AUCTION_DOWN, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(state.rootJoint, infoUp, { C0 = state.baseRoot }):Play()
	TweenService:Create(state.rightShoulder, infoUp, {
		C0 = state.baseRight * CFrame.Angles(math.rad(AUCTION_ANGLE), 0, 0),
	}):Play()
	if state.leftShoulder then
		TweenService:Create(state.leftShoulder, infoUp, { C0 = state.baseLeft }):Play()
	end

	local token = (state.token or 0) + 1
	state.token = token

	task.delay(AUCTION_UP + AUCTION_HOLD, function()
		if states[model] ~= state or state.token ~= token or state.mode ~= "auction" then
			return
		end
		TweenService:Create(state.rightShoulder, infoDown, { C0 = state.baseRight }):Play()
	end)

	task.delay(AUCTION_UP + AUCTION_HOLD + AUCTION_DOWN, function()
		if states[model] ~= state or state.token ~= token or state.mode ~= "auction" then
			return
		end
		restoreIdle(model, state)
	end)
end

function NpcAnimator.apply(model, actionName)
	if model == nil or not model:IsA("Model") then
		return false
	end

	local state = states[model]
	if state == nil then
		local rig, reason = bind(model)
		if rig == nil then
			warn("BidBlox: NpcAnimator 无法绑骨 " .. tostring(model.Name) .. " -> " .. tostring(reason))
			return false
		end
		state = rig
		state.time = 0
		state.mode = "idle"
		state.token = 0
		states[model] = state
		ensureHeartbeat()
	end

	if actionName == "auction" then
		state.token = (state.token or 0) + 1
		playAuction(model, state)
	else
		state.token = (state.token or 0) + 1
		state.mode = "idle"
		state.time = 0
	end
	return true
end

function NpcAnimator.stop(model)
	local state = states[model]
	if state == nil then
		return
	end
	states[model] = nil
	state.token = (state.token or 0) + 1
	state.mode = "stop"
	state.rootJoint.C0 = state.baseRoot
	state.rightShoulder.C0 = state.baseRight
	if state.leftShoulder then
		state.leftShoulder.C0 = state.baseLeft
	end
end

function NpcAnimator.getAction(model)
	local state = states[model]
	return state and state.mode or nil
end

return NpcAnimator
