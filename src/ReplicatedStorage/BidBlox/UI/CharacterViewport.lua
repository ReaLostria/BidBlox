-- CharacterViewport：把 R6 角色放进 ViewportFrame，取景 / 播放动作
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local CharacterViewport = {}

local function findTemplate(name)
	local folder = BidBlox:FindFirstChild("Characters")
	if folder == nil then
		return nil
	end
	return folder:FindFirstChild(name)
end

local function actionDef(name)
	local actions = Config.Characters.ACTIONS
	return actions and actions[name]
end

-- 挂在容器上；options = { frame, model, action, rotate, startAngle, zoom, characterId, proceduralAuction }
function CharacterViewport.mount(parent, options)
	options = options or {}
	local template = findTemplate(options.model or Config.Characters.MODEL_NAME)
	if template == nil then
		warn("BidBlox: CharacterViewport 缺少模型 " .. tostring(options.model))
		return nil
	end

	local ownsFrame = false
	local frame = options.frame
	if frame == nil or frame.Parent == nil then
		frame = Instance.new("ViewportFrame")
		frame.Name = "CharacterViewport"
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel = 0
		frame.Size = UDim2.fromScale(1, 1)
		frame.Parent = parent
		ownsFrame = true
	else
		for _, child in ipairs(frame:GetChildren()) do
			child:Destroy()
		end
	end
	frame.BackgroundTransparency = 1
	frame.Ambient = Color3.fromRGB(150, 150, 165)
	frame.LightColor = Color3.fromRGB(255, 252, 245)
	frame.LightDirection = Vector3.new(-0.4, -1, -0.5)

	local world = Instance.new("WorldModel")
	world.Parent = frame

	local model = template:Clone()
	model.Name = "Avatar"

	local BODY_NAMES = {
		Head = true, Torso = true, ["Left Arm"] = true, ["Right Arm"] = true,
		["Left Leg"] = true, ["Right Leg"] = true, HumanoidRootPart = true,
	}
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")

	-- 程序化 NPC（拍卖 8 人）：不加载 Animation 轨道，改走 NpcAnimator 的关节动画
	local npcRig = model:GetAttribute("NpcRig") == true
	local NpcAnimator = nil
	if npcRig then
		local loaded, module = pcall(function()
			return require(BidBlox:WaitForChild("UI"):WaitForChild("NpcAnimator"))
		end)
		if loaded then
			NpcAnimator = module
		else
			warn("BidBlox: CharacterViewport 找不到 UI.NpcAnimator，NPC 将保持静止")
		end
	end

	-- 只锚定根部件：四肢靠 Motor6D 驱动，被锚定后动作会失效
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = (d == root)
			d.CanCollide = false
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end

	model.Parent = world
	pcall(function()
		model:PivotTo(CFrame.new(0, 0, 0))
	end)

	-- 头发 / 帽子 / 背饰等配件：ViewportFrame 里自带的 AccessoryWeld 不跟随，统一焊到头部
	-- 程序化 NPC 例外：NpcModels 生成时已经按身体部位焊好（NpcOwner 属性），重新焊到头上会让
	-- 手套跟着头走，举手时手就留在原地了。
	local headPart = model:FindFirstChild("Head") or model:FindFirstChild("Torso")
	if headPart then
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") and not BODY_NAMES[part.Name]
				and part:GetAttribute("NpcOwner") == nil then
				part.Anchored = false
				local weld = Instance.new("Weld")
				weld.Name = "AutoWeld"
				weld.Part0 = headPart
				weld.Part1 = part
				weld.C0 = headPart.CFrame:Inverse() * part.CFrame
				weld.Parent = headPart
			end
		end
	end

	local camera = Instance.new("Camera")
	camera.FieldOfView = 26
	camera.Parent = frame
	frame.CurrentCamera = camera

	local ok, bboxCFrame, bboxSize = pcall(function()
		return model:GetBoundingBox()
	end)
	local center = Vector3.new(0, 3, 0)
	local height = 6
	if ok and bboxCFrame then
		center = bboxCFrame.Position
		height = math.max(bboxSize.Y, 4)
	end

	local distance = height * (options.zoom or 2.6)
	local facingPart = model:FindFirstChild("Head") or model:FindFirstChild("Torso") or root
	local baseAngle = 0
	if facingPart then
		local look = facingPart.CFrame.LookVector
		baseAngle = math.atan2(look.X, look.Z)
	end
	-- 角色正面与头部 LookVector 相反，pi 表示相机落在正脸一侧
	local spin = options.startAngle or 0
	local eyeY = center.Y + height * 0.06

	local function updateCamera()
		local a = baseAngle + spin
		local eye = Vector3.new(
			center.X + math.sin(a) * distance,
			eyeY,
			center.Z + math.cos(a) * distance
		)
		camera.CFrame = CFrame.lookAt(eye, center)
	end
	updateCamera()

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if humanoid and animator == nil then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local tracks = {}
	local currentAction = nil
	local connection = nil
	local destroyed = false

	local viewport = {
		frame = frame,
		model = model,
		characterId = options.characterId,
		proceduralAuction = options.proceduralAuction == true,
	}

	local function playTrack(name, blend)
		local def = actionDef(name)
		if def == nil or animator == nil or def.assetId == nil then
			return false
		end
		local track = tracks[name]
		if track == nil then
			local anim = Instance.new("Animation")
			anim.AnimationId = def.assetId
			local loaded, result = pcall(function()
				return animator:LoadAnimation(anim)
			end)
			if not loaded or result == nil then
				return false
			end
			track = result
			track.Looped = def.looped == true
			track.Priority = Enum.AnimationPriority.Action
			tracks[name] = track
		end
		for otherName, otherTrack in pairs(tracks) do
			if otherName ~= name and otherTrack.IsPlaying then
				otherTrack:Stop(blend or 0.15)
			end
		end
		currentAction = name
		if not track.Looped then
			track.Stopped:Once(function()
				if not destroyed and currentAction == name then
					playTrack("idle", 0.2)
				end
			end)
		end
		track:Play(blend or 0.15)
		return true
	end

	-- ===== 程序化动作共用工具（批 6：每个角色一套独立动作） =====
	-- 关节原始姿态缓存：第一次做动作时记录，动作结束 / 切换时还原
	local jointBase = {}
	local partBase = {}
	local activeTweens = {}
	local poseToken = 0

	local function clearTweens()
		for _, tween in ipairs(activeTweens) do
			pcall(function()
				tween:Cancel()
			end)
		end
		activeTweens = {}
	end

	local function captureJoint(joint)
		if jointBase[joint] == nil then
			jointBase[joint] = joint.C0
			if joint.Part1 and joint.Part0 then
				-- 用 C0/C1 反推静止姿态，而不是直接读 Part1.CFrame：
				-- 后者可能正被 Animator 摆到半途，记录下来会把怪姿势当成 rest。
				partBase[joint.Part1] = joint.Part0.CFrame * joint.C0 * joint.C1:Inverse()
			end
		end
	end

	-- 同时补间 C0 与 Part1.CFrame：
	-- ViewportFrame 的 WorldModel 不跑物理，单改 C0 不保证可见；补间部件 CFrame 保证画面一定动。
	-- 角度约定与实测一致：base * Angles(-90,0,0) 为侧平举，-140 以下为举手过头；正角度会转进躯干。
	local function poseJoint(joint, rx, ry, rz, duration, style, direction)
		if joint == nil or joint.Part0 == nil or joint.Part1 == nil then
			return
		end
		captureJoint(joint)
		local targetC0 = jointBase[joint] * CFrame.Angles(rx or 0, ry or 0, rz or 0)
		local targetPart = joint.Part0.CFrame * targetC0 * joint.C1:Inverse()
		local info = TweenInfo.new(duration or 0.25, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
		local c0Tween = TweenService:Create(joint, info, { C0 = targetC0 })
		local partTween = TweenService:Create(joint.Part1, info, { CFrame = targetPart })
		table.insert(activeTweens, c0Tween)
		table.insert(activeTweens, partTween)
		c0Tween:Play()
		partTween:Play()
	end

	local function snapToBase()
		clearTweens()
		for joint, base in pairs(jointBase) do
			if joint.Parent then
				joint.C0 = base
				if joint.Part1 and partBase[joint.Part1] then
					joint.Part1.CFrame = partBase[joint.Part1]
				end
			end
		end
	end

	local function tweenToBase(duration)
		local info = TweenInfo.new(duration or 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		for joint, base in pairs(jointBase) do
			if joint.Parent and joint.Part1 and partBase[joint.Part1] then
				local c0Tween = TweenService:Create(joint, info, { C0 = base })
				local partTween = TweenService:Create(joint.Part1, info, { CFrame = partBase[joint.Part1] })
				table.insert(activeTweens, c0Tween)
				table.insert(activeTweens, partTween)
				c0Tween:Play()
				partTween:Play()
			end
		end
	end

	local function beginProcedural(name)
		snapToBase()
		poseToken += 1
		currentAction = name
		for _, track in pairs(tracks) do
			if track.IsPlaying then
				track:Stop(0.1)
			end
		end
		return poseToken
	end

	local function finishProcedural(token, name)
		if destroyed or token ~= poseToken or currentAction ~= name then
			return
		end
		tweenToBase(0.22)
		task.wait(0.24)
		if not destroyed and token == poseToken and currentAction == name then
			playTrack("idle", 0.2)
		end
	end

	-- 失败动作：程序化"垂头丧气"（官方 Laugh 读起来像嘲笑，弃用）
	local function proceduralLose()
		local torso = model:FindFirstChild("Torso")
		local neck = torso and torso:FindFirstChild("Neck")
		local rightShoulder = torso and torso:FindFirstChild("Right Shoulder")
		local leftShoulder = torso and torso:FindFirstChild("Left Shoulder")
		if torso == nil or neck == nil then
			return false
		end
		-- 从程序化出价动作切过来时先把关节归位，避免姿态叠加
		snapToBase()
		-- 先改状态再停轨道：否则 Stopped 回调会把 idle 重新播上，把姿态覆盖掉
		currentAction = "lose"
		for _, track in pairs(tracks) do
			if track.IsPlaying then
				track:Stop(0.15)
			end
		end
		-- 头低下、双肩内收，站姿塌下来
		-- poseJoint 会记录原始姿态并登记补间：切到别的动作时能取消残余补间并归位
		poseJoint(neck, math.rad(30), 0, 0, 0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		poseJoint(rightShoulder, math.rad(14), 0, math.rad(-8), 0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		poseJoint(leftShoulder, math.rad(14), 0, math.rad(8), 0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		return true
	end

	local function proceduralAuction()
		local arm = model:FindFirstChild("Right Arm")
		local torso = model:FindFirstChild("Torso")
		if arm == nil or torso == nil then
			return false
		end
		-- 从垂头/其它程序化动作切过来时先归位，避免残留姿态
		snapToBase()
		for _, track in pairs(tracks) do
			if track.IsPlaying then
				track:Stop(0.1)
			end
		end
		local shoulder = torso:FindFirstChild("Right Shoulder")
		local pivot = (torso.CFrame * ((shoulder and shoulder.C0) or CFrame.new(1, 0.6, 0))).Position
		local half = arm.Size.Y * 0.5
		local rest = arm.CFrame
		local raised = CFrame.new(pivot) * CFrame.Angles(math.rad(-160), 0, 0) * CFrame.new(0, -half, 0)
		task.spawn(function()
			TweenService:Create(arm, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = raised }):Play()
			task.wait(0.75)
			if destroyed then
				return
			end
			TweenService:Create(arm, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = rest }):Play()
			task.wait(0.32)
			if not destroyed and currentAction == "auction" then
				playTrack("idle", 0.2)
			end
		end)
		currentAction = "auction"
		return true
	end

	-- Doge：拍大腿 + 夸张举手（快、抖、幅度大）
	local function proceduralAuctionDoge()
		local torso = model:FindFirstChild("Torso")
		if torso == nil then
			return false
		end
		local rightShoulder = torso:FindFirstChild("Right Shoulder")
		local leftShoulder = torso:FindFirstChild("Left Shoulder")
		local neck = torso:FindFirstChild("Neck")
		local token = beginProcedural("auction")
		task.spawn(function()
			local function alive()
				return not destroyed and token == poseToken and currentAction == "auction"
			end
			-- 拍大腿：手臂快速下拍两次，头跟着一顿一顿
			poseJoint(rightShoulder, math.rad(-24), 0, 0, 0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			poseJoint(neck, math.rad(12), 0, 0, 0.09)
			task.wait(0.11)
			if not alive() then return end
			poseJoint(rightShoulder, math.rad(0), 0, 0, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			poseJoint(neck, math.rad(-2), 0, 0, 0.07)
			task.wait(0.09)
			if not alive() then return end
			poseJoint(rightShoulder, math.rad(-22), 0, 0, 0.07)
			poseJoint(neck, math.rad(10), 0, 0, 0.07)
			task.wait(0.09)
			if not alive() then return end
			poseJoint(rightShoulder, math.rad(0), 0, 0, 0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.wait(0.08)
			if not alive() then return end
			-- 夸张举手：右手直冲过头，左手跟着半举，头后仰
			poseJoint(rightShoulder, math.rad(-158), 0, 0, 0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			poseJoint(leftShoulder, math.rad(-32), 0, 0, 0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			poseJoint(neck, math.rad(-14), 0, 0, 0.22)
			task.wait(0.62)
			if not alive() then return end
			finishProcedural(token, "auction")
		end)
		return true
	end

	-- Guest：新手紧张，僵硬的直臂举手（慢、直、先左右张望）
	local function proceduralAuctionGuest()
		local torso = model:FindFirstChild("Torso")
		if torso == nil then
			return false
		end
		local rightShoulder = torso:FindFirstChild("Right Shoulder")
		local leftShoulder = torso:FindFirstChild("Left Shoulder")
		local neck = torso:FindFirstChild("Neck")
		local token = beginProcedural("auction")
		task.spawn(function()
			local function alive()
				return not destroyed and token == poseToken and currentAction == "auction"
			end
			-- 不安地左右看
			poseJoint(neck, 0, math.rad(18), 0, 0.32, Enum.EasingStyle.Linear)
			task.wait(0.38)
			if not alive() then return end
			poseJoint(neck, 0, math.rad(-14), 0, 0.30, Enum.EasingStyle.Linear)
			task.wait(0.36)
			if not alive() then return end
			poseJoint(neck, 0, 0, 0, 0.25, Enum.EasingStyle.Linear)
			-- 直臂侧平举，停一下，再笔直抬过头顶
			poseJoint(rightShoulder, math.rad(-90), 0, 0, 0.55, Enum.EasingStyle.Linear)
			task.wait(0.62)
			if not alive() then return end
			poseJoint(rightShoulder, math.rad(-150), 0, 0, 0.45, Enum.EasingStyle.Linear)
			poseJoint(leftShoulder, math.rad(-6), 0, 0, 0.45, Enum.EasingStyle.Linear)
			task.wait(0.72)
			if not alive() then return end
			finishProcedural(token, "auction")
		end)
		return true
	end

	-- Builder：把工具往肩上一扛，再举手（稳、重）
	local function proceduralAuctionBuilder()
		local torso = model:FindFirstChild("Torso")
		if torso == nil then
			return false
		end
		local rightShoulder = torso:FindFirstChild("Right Shoulder")
		local leftShoulder = torso:FindFirstChild("Left Shoulder")
		local neck = torso:FindFirstChild("Neck")
		local token = beginProcedural("auction")
		task.spawn(function()
			local function alive()
				return not destroyed and token == poseToken and currentAction == "auction"
			end
			-- 右手把工具扛到肩侧（R6 无肘关节，用上臂角度模拟）
			poseJoint(rightShoulder, math.rad(-120), 0, 0, 0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			poseJoint(neck, math.rad(-4), 0, 0, 0.34)
			task.wait(0.42)
			if not alive() then return end
			-- 左手举起示意，肩上的手保持不动
			poseJoint(leftShoulder, math.rad(-154), 0, 0, 0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			poseJoint(neck, math.rad(-10), math.rad(8), 0, 0.26)
			task.wait(0.58)
			if not alive() then return end
			finishProcedural(token, "auction")
		end)
		return true
	end

	-- 每个角色一套独立程序化动作（按 characterId 分派）
	local PROCEDURAL_AUCTIONS = {
		noob = proceduralAuction,
		doge = proceduralAuctionDoge,
		guest = proceduralAuctionGuest,
		builder = proceduralAuctionBuilder,
	}

	function viewport.setAction(name, blend)
		if npcRig and NpcAnimator then
			-- 拍卖 NPC 只有 idle / auction 两套程序化动作，其它名字一律回 idle
			local mapped = (name == "auction") and "auction" or "idle"
			currentAction = mapped
			NpcAnimator.apply(model, mapped)
			return true
		end
		if name == "auction" then
			local procedural = PROCEDURAL_AUCTIONS[viewport.characterId]
			if procedural ~= nil then
				return procedural()
			end
			if viewport.proceduralAuction then
				return proceduralAuction()
			end
		end
		if name == "lose" then
			return proceduralLose()
		end
		if currentAction == "auction" then
			snapToBase()
		end
		return playTrack(name, blend)
	end

	function viewport.getAction()
		if npcRig and NpcAnimator then
			return NpcAnimator.getAction(model) or currentAction
		end
		return currentAction
	end

	function viewport.setRotationEnabled(value)
		if value and connection == nil then
			local hold = Config.Characters.FRONT_HOLD or 1.0
			local elapsed = 0
			connection = RunService.RenderStepped:Connect(function(dt)
				if elapsed < hold then
					elapsed = elapsed + dt
					return
				end
				spin = spin + dt * (Config.Characters.ROTATE_SPEED or 0.32)
				updateCamera()
			end)
		elseif not value and connection then
			connection:Disconnect()
			connection = nil
		end
	end

	function viewport.destroy()
		destroyed = true
		if npcRig and NpcAnimator then
			NpcAnimator.stop(model)
		end
		clearTweens()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		for _, track in pairs(tracks) do
			pcall(function()
				track:Stop(0)
			end)
		end
		tracks = {}
		if ownsFrame then
			frame:Destroy()
		else
			frame.CurrentCamera = nil
			if world then
				world:Destroy()
			end
		end
	end

	if options.rotate == true then
		viewport.setRotationEnabled(true)
	end
	viewport.setAction(options.action or "idle", 0)
	return viewport
end

return CharacterViewport
