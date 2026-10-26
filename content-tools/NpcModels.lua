--[[
	NpcModels：Bid Blox 拍卖 NPC 模型生成器（纯 Part R6）

	用途：在 Studio（Edit 模式）里程序化生成 8 个拍卖 NPC 模型，放到
	ReplicatedStorage.BidBlox.Characters.<id>。不依赖任何 assetId 的服装/配饰，
	所有部件都是 Part，颜色 / 材质直接写在部件上，方便后续上色脚本再处理。

	骨架：R6（Head / Torso / Left Arm / Right Arm / Left Leg / Right Leg /
	HumanoidRootPart + 6 个 Motor6D + Humanoid + Animator），与项目里已有的
	BaconHair 完全一致（C0/C1 逐条对齐）。

	运行方式（Studio command bar / execute_luau）：
		local M = require(game.ServerStorage.__NpcModels)
		M.buildAll()            -- 生成 / 重建 8 个模型
		M.stage("npc_rich")     -- 把某个模型摆到 Workspace 的 QA 台上（截图用）
		M.unstage()             -- 清掉 QA 台

	每个模型 25~40 个 Part：7 个身体件 + 若干 Acc_* / Cap_* 装饰件。
	装饰件用 Weld 挂到所属身体件上，并用属性 NpcOwner 标记归属（NpcAnimator
	靠它让配饰跟着手臂 / 躯干一起动）。配饰的名字都能被上色脚本识别。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Characters = BidBlox:WaitForChild("Characters")

local NpcModels = {}
local V3 = Vector3.new

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

-- 共用调色板
local C = {
	skin = rgb(240, 200, 170),
	skinTan = rgb(216, 170, 130),
	skinDark = rgb(160, 112, 82),
	black = rgb(24, 24, 28),
	charcoal = rgb(45, 47, 56),
	white = rgb(242, 242, 246),
	cream = rgb(226, 216, 190),
	navy = rgb(36, 44, 70),
	wine = rgb(112, 34, 46),
	denim = rgb(52, 74, 112),
	brown = rgb(120, 82, 52),
	darkBrown = rgb(82, 56, 36),
	orange = rgb(232, 124, 52),
	teal = rgb(46, 140, 144),
	tealDark = rgb(30, 96, 104),
	neon = rgb(70, 240, 255),
	pale = rgb(198, 212, 232),
	gold = rgb(246, 196, 78),
	silver = rgb(200, 206, 216),
	red = rgb(200, 60, 62),
	green = rgb(84, 140, 84),
	yellow = rgb(246, 212, 84),
	gray = rgb(120, 124, 134),
	beige = rgb(232, 210, 170),
}

local function newPart(model, name, size, cf, color, material, opts)
	opts = opts or {}
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.Anchored = false
	part.CanCollide = false
	part.CastShadow = opts.castShadow ~= false
	part.Transparency = opts.transparency or 0
	part.Reflectance = opts.reflectance or 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if opts.shape then
		part.Shape = opts.shape
	end
	part.Parent = model
	return part
end

local function weldTo(target, part)
	local weld = Instance.new("Weld")
	weld.Name = "Weld_" .. part.Name
	weld.Part0 = target
	weld.Part1 = part
	weld.C0 = target.CFrame:Inverse() * part.CFrame
	weld.Parent = target
	return weld
end

-- 圆片：Part.Shape = Cylinder 的轴在局部 X 上。
-- axis = "y"（水平圆盘，帽子）/ "z"（正面圆盘，怀表 / 单片眼镜）
local function discCFrame(pos, axis)
	if axis == "z" then
		return CFrame.new(pos) * CFrame.Angles(0, math.rad(90), 0)
	end
	return CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
end

-- ===================== 骨架 =====================

local function buildRig(model, spec)
	local t = spec.transparency or 0
	local material = spec.material or Enum.Material.SmoothPlastic

	local torso = newPart(model, "Torso", V3(2, 2, 1), CFrame.new(0, 0, 0), spec.torso, material, { transparency = t })
	local head = newPart(model, "Head", V3(2, 1, 1), CFrame.new(0, 1.5, 0), spec.head, material, { transparency = t })
	local leftArm = newPart(model, "Left Arm", V3(1, 2, 1), CFrame.new(-1.5, 0, 0), spec.arms, material, { transparency = t })
	local rightArm = newPart(model, "Right Arm", V3(1, 2, 1), CFrame.new(1.5, 0, 0), spec.arms, material, { transparency = t })
	local leftLeg = newPart(model, "Left Leg", V3(1, 2, 1), CFrame.new(-0.5, -2, 0), spec.legs, material, { transparency = t })
	local rightLeg = newPart(model, "Right Leg", V3(1, 2, 1), CFrame.new(0.5, -2, 0), spec.legs, material, { transparency = t })
	local hrp = newPart(model, "HumanoidRootPart", V3(2, 2, 1), CFrame.new(0, 0, 0), C.black, Enum.Material.SmoothPlastic, { transparency = 1 })
	hrp.Anchored = true
	hrp.CanCollide = false
	model.PrimaryPart = hrp

	-- 标准 R6 头：SpecialMesh(Scale 1.25) + 正面笑脸贴图
	local mesh = Instance.new("SpecialMesh")
	mesh.Name = "Mesh"
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = V3(1.25, 1.25, 1.25)
	mesh.Parent = head

	local face = Instance.new("Decal")
	face.Name = "face"
	face.Face = Enum.NormalId.Front
	face.Texture = "rbxasset://textures/face.png"
	face.Parent = head

	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.RigType = Enum.HumanoidRigType.R6
	humanoid.HipHeight = 0
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = model
	local animator = Instance.new("Animator")
	animator.Parent = humanoid

	local R90 = CFrame.Angles(0, math.rad(90), 0)
	local L90 = CFrame.Angles(0, math.rad(-90), 0)
	local N180 = CFrame.Angles(0, math.rad(180), 0)

	local function motor(name, part0, part1, c0, c1)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0 = part0
		m.Part1 = part1
		m.C0 = c0
		m.C1 = c1
		m.Parent = part0
		return m
	end

	motor("Right Shoulder", torso, rightArm, CFrame.new(1, 0.5, 0) * R90, CFrame.new(-0.5, 0.5, 0) * R90)
	motor("Left Shoulder", torso, leftArm, CFrame.new(-1, 0.5, 0) * L90, CFrame.new(0.5, 0.5, 0) * L90)
	motor("Right Hip", torso, rightLeg, CFrame.new(1, -1, 0) * R90, CFrame.new(0.5, 1, 0) * R90)
	motor("Left Hip", torso, leftLeg, CFrame.new(-1, -1, 0) * L90, CFrame.new(-0.5, 1, 0) * L90)
	motor("Neck", torso, head, CFrame.new(0, 1, 0) * N180, CFrame.new(0, -0.5, 0) * N180)
	motor("RootJoint", hrp, torso, CFrame.new(0, 0, 0) * N180, CFrame.new(0, 0, 0) * N180)

	return {
		model = model,
		torso = torso,
		head = head,
		leftArm = leftArm,
		rightArm = rightArm,
		leftLeg = leftLeg,
		rightLeg = rightLeg,
		hrp = hrp,
	}
end

-- ===================== 各 NPC 的装饰件 =====================

local DECOR = {}

-- 老钱收藏家：礼帽 + 金怀表链 + 西装马甲
function DECOR.npc_rich(add, addPair)
	add("Cap_Brim", V3(0.1, 2.5, 2.5), discCFrame(V3(0, 2.19, 0), "y"), C.black, Enum.Material.Fabric, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Cap_Crown", V3(0.45, 1.5, 1.5), discCFrame(V3(0, 2.48, 0), "y"), C.black, Enum.Material.Fabric, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Cap_Band", V3(0.14, 1.56, 1.56), discCFrame(V3(0, 2.3, 0), "y"), C.wine, Enum.Material.Fabric, { shape = Enum.PartType.Cylinder, owner = "Head" })

	add("Acc_Vest", V3(1.42, 1.5, 0.1), CFrame.new(0, -0.12, -0.53), rgb(52, 56, 70), Enum.Material.Fabric)
	add("Acc_ShirtFront", V3(0.34, 1.45, 0.07), CFrame.new(0, -0.12, -0.59), C.white, Enum.Material.Fabric)
	add("Acc_Vest_Back", V3(1.42, 1.5, 0.1), CFrame.new(0, -0.12, 0.53), rgb(52, 56, 70), Enum.Material.Fabric)
	add("Acc_Lapel_R", V3(0.3, 1.0, 0.08), CFrame.new(0.45, 0.35, -0.56) * CFrame.Angles(0, 0, math.rad(-8)), C.charcoal, Enum.Material.Fabric)
	add("Acc_Lapel_L", V3(0.3, 1.0, 0.08), CFrame.new(-0.45, 0.35, -0.56) * CFrame.Angles(0, 0, math.rad(8)), C.charcoal, Enum.Material.Fabric)
	add("Acc_Collar", V3(0.5, 0.12, 0.08), CFrame.new(0, 0.94, -0.55), C.white, Enum.Material.Fabric)
	add("Acc_TieKnot", V3(0.26, 0.2, 0.12), CFrame.new(0, 0.85, -0.6), C.wine, Enum.Material.Fabric)
	add("Acc_Tie", V3(0.24, 0.62, 0.09), CFrame.new(0, 0.48, -0.6), C.wine, Enum.Material.Fabric)

	add("Acc_Chain_1", V3(0.5, 0.07, 0.07), CFrame.new(-0.4, 0.18, -0.61) * CFrame.Angles(0, 0, math.rad(-20)), C.gold, Enum.Material.Metal)
	add("Acc_Chain_2", V3(0.44, 0.07, 0.07), CFrame.new(-0.05, -0.05, -0.61) * CFrame.Angles(0, 0, math.rad(25)), C.gold, Enum.Material.Metal)
	add("Acc_Chain_3", V3(0.36, 0.07, 0.07), CFrame.new(0.28, -0.28, -0.61) * CFrame.Angles(0, 0, math.rad(-35)), C.gold, Enum.Material.Metal)
	add("Acc_Watch", V3(0.1, 0.42, 0.42), discCFrame(V3(0.52, -0.52, -0.6), "z"), C.gold, Enum.Material.Metal, { shape = Enum.PartType.Cylinder })
	add("Acc_WatchFace", V3(0.06, 0.3, 0.3), discCFrame(V3(0.52, -0.52, -0.65), "z"), C.white, Enum.Material.SmoothPlastic, { shape = Enum.PartType.Cylinder })
	add("Acc_PocketSquare", V3(0.2, 0.24, 0.06), CFrame.new(-0.4, 0.72, -0.6) * CFrame.Angles(0, 0, math.rad(12)), C.white, Enum.Material.Fabric)

	addPair("Acc_Cuff", V3(1.03, 0.16, 1.03), V3(1.5, -0.85, 0), C.white, Enum.Material.SmoothPlastic)
	addPair("Acc_Hand", V3(0.62, 0.5, 0.62), V3(1.5, -1.08, 0), C.skin, Enum.Material.SmoothPlastic)

	add("Acc_Monocle", V3(0.06, 0.34, 0.34), discCFrame(V3(-0.27, 1.64, -0.56), "z"), C.gold, Enum.Material.Metal, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Acc_MonocleLens", V3(0.05, 0.26, 0.26), discCFrame(V3(-0.27, 1.64, -0.6), "z"), C.white, Enum.Material.Glass, { shape = Enum.PartType.Cylinder, transparency = 0.55, owner = "Head" })
	add("Acc_MonocleChain", V3(0.05, 0.4, 0.05), CFrame.new(-0.24, 1.4, -0.56) * CFrame.Angles(0, 0, math.rad(18)), C.gold, Enum.Material.Metal, { owner = "Head" })
	add("Acc_Boutonniere", V3(0.16, 0.16, 0.08), CFrame.new(0.5, 0.82, -0.6), C.red, Enum.Material.Fabric)
	add("Acc_Leaf", V3(0.22, 0.08, 0.06), CFrame.new(0.6, 0.74, -0.6) * CFrame.Angles(0, 0, math.rad(-25)), C.green, Enum.Material.Fabric)

	addPair("Acc_Shoe", V3(0.95, 0.42, 1.48), V3(0.5, -2.82, -0.12), C.black, Enum.Material.Leather)
end

-- 二手商贩：鸭舌帽 + 格子衬衫 + 挎包
function DECOR.npc_dealer(add, addPair)
	add("Cap_Crown", V3(1.18, 0.46, 1.18), CFrame.new(0, 2.18, 0), C.green, Enum.Material.Fabric, { owner = "Head" })
	add("Cap_Brim", V3(1.3, 0.1, 0.72), CFrame.new(0, 2.0, -0.7) * CFrame.Angles(math.rad(-10), 0, 0), C.green, Enum.Material.Fabric, { owner = "Head" })
	add("Cap_Button", V3(0.16, 0.08, 0.16), CFrame.new(0, 2.42, 0), C.green, Enum.Material.Fabric, { owner = "Head" })

	for _, x in ipairs({ -0.6, 0, 0.6 }) do
		add("Acc_PlaidV" .. tostring(math.floor((x + 0.6) * 10)), V3(0.07, 1.9, 0.05), CFrame.new(x, 0, -0.53), rgb(196, 150, 136), Enum.Material.Fabric)
	end
	for _, y in ipairs({ -0.55, 0.05, 0.65 }) do
		add("Acc_PlaidH" .. tostring(math.floor((y + 1) * 10)), V3(1.9, 0.07, 0.05), CFrame.new(0, y, -0.53), rgb(196, 150, 136), Enum.Material.Fabric)
	end
	addPair("Acc_PlaidArm", V3(1.03, 0.1, 1.03), V3(1.5, -0.35, 0), rgb(214, 156, 132), Enum.Material.Fabric)
	addPair("Acc_PlaidArm2", V3(1.03, 0.1, 1.03), V3(1.5, 0.5, 0), rgb(214, 156, 132), Enum.Material.Fabric)

	add("Acc_Belt", V3(2.06, 0.2, 1.04), CFrame.new(0, -0.94, 0), C.brown, Enum.Material.Leather)
	add("Acc_Buckle", V3(0.26, 0.2, 0.06), CFrame.new(0, -0.94, -0.55), C.gold, Enum.Material.Metal)

	add("Acc_Satchel", V3(1.05, 0.8, 0.45), CFrame.new(1.35, -0.6, 0.5), C.brown, Enum.Material.Leather)
	add("Acc_SatchelFlap", V3(1.07, 0.3, 0.47), CFrame.new(1.35, -0.35, 0.5), C.darkBrown, Enum.Material.Leather)
	add("Acc_SatchelBuckle", V3(0.16, 0.14, 0.06), CFrame.new(1.35, -0.5, 0.27), C.gold, Enum.Material.Metal)
	add("Acc_StrapBack", V3(0.2, 2.4, 0.08), CFrame.new(0, 0.15, 0.56) * CFrame.Angles(0, 0, math.rad(38)), C.brown, Enum.Material.Leather)
	add("Acc_StrapFront", V3(0.2, 1.1, 0.08), CFrame.new(0, 0.55, -0.55) * CFrame.Angles(0, 0, math.rad(38)), C.brown, Enum.Material.Leather)

	addPair("Acc_Boot", V3(0.95, 0.5, 1.4), V3(0.5, -2.8, -0.1), C.darkBrown, Enum.Material.Leather)
	addPair("Acc_Hand", V3(0.6, 0.5, 0.62), V3(1.5, -1.05, 0), C.skinTan, Enum.Material.SmoothPlastic)

	add("Acc_Pocket", V3(0.42, 0.34, 0.05), CFrame.new(-0.45, 0.42, -0.55), C.wine, Enum.Material.Fabric)
	add("Acc_Pen", V3(0.04, 0.24, 0.04), CFrame.new(-0.45, 0.62, -0.58), C.navy, Enum.Material.SmoothPlastic)
end

-- 拾荒老太太：头巾 + 披肩 + 手推车把手
function DECOR.npc_granny(add, addPair)
	add("Cap_Scarf", V3(1.26, 0.44, 1.26), CFrame.new(0, 2.1, 0), C.wine, Enum.Material.Fabric, { owner = "Head" })
	add("Cap_ScarfBand", V3(1.3, 0.22, 1.3), CFrame.new(0, 1.9, 0), C.wine, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_ScarfKnot", V3(0.36, 0.32, 0.36), CFrame.new(0.35, 1.72, 0.55), C.wine, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_ScarfTail_1", V3(0.4, 0.85, 0.16), CFrame.new(0.3, 1.2, 0.62) * CFrame.Angles(math.rad(12), 0, 0), C.wine, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_ScarfTail_2", V3(0.3, 0.6, 0.14), CFrame.new(0.05, 1.02, 0.7) * CFrame.Angles(math.rad(-10), 0, 0), C.wine, Enum.Material.Fabric, { owner = "Head" })

	add("Acc_Shawl", V3(1.95, 0.62, 1.12), CFrame.new(0, 0.56, 0.02), C.brown, Enum.Material.Fabric)
	add("Acc_ShawlCollar", V3(1.4, 0.12, 1.14), CFrame.new(0, 0.88, 0.02), C.darkBrown, Enum.Material.Fabric)
	for _, x in ipairs({ -0.9, 0, 0.9 }) do
		add("Acc_Fringe" .. tostring(math.floor((x + 1) * 10)), V3(0.12, 0.36, 0.1), CFrame.new(x, 0.06, -0.56), C.brown, Enum.Material.Fabric)
	end
	add("Acc_ShawlPin", V3(0.16, 0.16, 0.07), CFrame.new(-0.62, 0.76, -0.56), C.gold, Enum.Material.Metal)

	add("Acc_Apron", V3(1.5, 1.3, 0.08), CFrame.new(0, -0.55, -0.55), C.cream, Enum.Material.Fabric)
	add("Acc_ApronPocket", V3(0.7, 0.4, 0.1), CFrame.new(0, -0.72, -0.59), C.beige, Enum.Material.Fabric)

	addPair("Acc_GlassesLens", V3(0.26, 0.22, 0.05), V3(0.24, 1.62, -0.55), C.silver, Enum.Material.SmoothPlastic)
	add("Acc_GlassesBridge", V3(0.14, 0.05, 0.05), CFrame.new(0, 1.62, -0.56), C.silver, Enum.Material.SmoothPlastic, { owner = "Head" })
	addPair("Acc_GlassesTemple", V3(0.05, 0.05, 0.4), V3(0.4, 1.62, -0.34), C.silver, Enum.Material.SmoothPlastic)

	add("Acc_CartBar", V3(0.55, 0.12, 0.12), CFrame.new(-1.72, -0.32, -0.12), C.brown, Enum.Material.Wood)
	add("Acc_CartPost", V3(0.12, 2.6, 0.12), CFrame.new(-1.72, -1.65, -0.12), C.brown, Enum.Material.Wood)
	add("Acc_CartGrip", V3(0.2, 0.2, 0.2), CFrame.new(-1.72, -0.32, -0.12), C.darkBrown, Enum.Material.Leather)

	addPair("Acc_Shoe", V3(0.95, 0.42, 1.4), V3(0.5, -2.83, -0.12), C.black, Enum.Material.Leather)
	addPair("Acc_Hand", V3(0.6, 0.5, 0.6), V3(1.5, -1.05, 0), C.skin, Enum.Material.SmoothPlastic)
end

-- 极客收藏家：黑框眼镜 + 连帽衫 + 双肩包
function DECOR.npc_nerd(add, addPair)
	add("Acc_Hood", V3(1.62, 0.95, 0.6), CFrame.new(0, 1.48, 0.52), C.tealDark, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_HoodRim", V3(1.5, 0.14, 0.66), CFrame.new(0, 1.87, 0.5), C.teal, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_Pocket", V3(1.3, 0.45, 0.08), CFrame.new(0, -0.55, -0.55), C.tealDark, Enum.Material.Fabric)
	add("Acc_Zipper", V3(0.07, 1.5, 0.06), CFrame.new(0, 0.15, -0.55), C.gray, Enum.Material.SmoothPlastic)
	addPair("Acc_Drawstring", V3(0.07, 0.5, 0.07), V3(0.18, 0.95, -0.58), C.white, Enum.Material.Fabric)

	addPair("Acc_GlassesFrame", V3(0.32, 0.26, 0.06), V3(0.26, 1.62, -0.55), C.black, Enum.Material.SmoothPlastic)
	add("Acc_GlassesBridge", V3(0.14, 0.06, 0.06), CFrame.new(0, 1.62, -0.56), C.black, Enum.Material.SmoothPlastic, { owner = "Head" })
	addPair("Acc_GlassesTemple", V3(0.05, 0.05, 0.4), V3(0.45, 1.62, -0.34), C.black, Enum.Material.SmoothPlastic)

	add("Acc_Backpack", V3(1.25, 1.4, 0.55), CFrame.new(0, 0.15, 0.78), C.tealDark, Enum.Material.Fabric)
	add("Acc_BackpackFlap", V3(1.27, 0.35, 0.57), CFrame.new(0, 0.62, 0.78), C.teal, Enum.Material.Fabric)
	add("Acc_BackpackZip", V3(1.2, 0.06, 0.06), CFrame.new(0, 0, 1.07), C.gray, Enum.Material.SmoothPlastic)
	add("Acc_BackpackBuckle", V3(0.2, 0.14, 0.08), CFrame.new(0, 0.45, 1.07), C.gray, Enum.Material.Metal)
	addPair("Acc_Strap", V3(0.18, 1.55, 0.1), V3(0.45, 0.55, -0.53), C.tealDark, Enum.Material.Fabric)

	addPair("Acc_Sneaker", V3(0.95, 0.4, 1.45), V3(0.5, -2.85, -0.1), C.white, Enum.Material.Fabric)
	addPair("Acc_Sole", V3(0.97, 0.12, 1.47), V3(0.5, -3.06, -0.1), C.gray, Enum.Material.SmoothPlastic)

	add("Acc_Patch", V3(0.3, 0.3, 0.06), CFrame.new(0.5, 0.4, -0.56), C.orange, Enum.Material.Fabric)
	add("Acc_Patch2", V3(0.24, 0.2, 0.06), CFrame.new(-0.55, 0.2, -0.56), C.yellow, Enum.Material.Fabric)
end

-- 打手：光头 + 背心 + 手臂疤痕贴块
function DECOR.npc_brawler(add, addPair)
	add("Acc_Scar_L", V3(0.09, 0.5, 0.04), CFrame.new(-1.5, 0.2, -0.52) * CFrame.Angles(0, 0, math.rad(20)), rgb(206, 158, 148), Enum.Material.SmoothPlastic)
	add("Acc_Scar_R", V3(0.08, 0.38, 0.04), CFrame.new(1.5, -0.05, -0.52) * CFrame.Angles(0, 0, math.rad(-25)), rgb(206, 158, 148), Enum.Material.SmoothPlastic)
	add("Acc_ScarFace", V3(0.07, 0.28, 0.05), CFrame.new(0.42, 1.55, -0.64) * CFrame.Angles(0, 0, math.rad(12)), C.pale, Enum.Material.SmoothPlastic, { owner = "Head" })
	addPair("Acc_Wrap", V3(0.94, 0.34, 0.94), V3(1.5, -0.8, 0), rgb(48, 48, 54), Enum.Material.Fabric)
	addPair("Acc_Wristband", V3(1.03, 0.18, 1.03), V3(1.5, -0.5, 0), C.wine, Enum.Material.Fabric)
	addPair("Acc_Knuckle", V3(0.28, 0.18, 0.32), V3(1.5, -1.0, -0.3), rgb(48, 48, 54), Enum.Material.Fabric)
	addPair("Acc_Tattoo", V3(0.3, 0.3, 0.05), V3(1.5, 0.55, -0.52), C.navy, Enum.Material.SmoothPlastic)
	addPair("Acc_Boot", V3(0.98, 0.55, 1.45), V3(0.5, -2.8, -0.1), C.black, Enum.Material.Leather)

	add("Acc_Belt", V3(2.06, 0.2, 1.04), CFrame.new(0, -0.94, 0), C.black, Enum.Material.Leather)
	add("Acc_Buckle", V3(0.24, 0.18, 0.06), CFrame.new(0, -0.94, -0.55), C.silver, Enum.Material.Metal)
	add("Acc_DogTag_1", V3(0.12, 0.14, 0.04), CFrame.new(-0.12, -0.25, -0.6), C.silver, Enum.Material.Metal)
	add("Acc_DogTag_2", V3(0.12, 0.14, 0.04), CFrame.new(0.1, -0.3, -0.6) * CFrame.Angles(0, 0, math.rad(15)), C.silver, Enum.Material.Metal)
	add("Acc_Chain_1", V3(0.35, 0.05, 0.05), CFrame.new(-0.18, 0.5, -0.6) * CFrame.Angles(0, 0, math.rad(40)), C.silver, Enum.Material.Metal)
	add("Acc_Chain_2", V3(0.35, 0.05, 0.05), CFrame.new(0.18, 0.5, -0.6) * CFrame.Angles(0, 0, math.rad(-40)), C.silver, Enum.Material.Metal)
end

-- 管家：白手套 + 领结 + 燕尾服下摆
function DECOR.npc_butler(add, addPair)
	add("Acc_Shirt", V3(0.46, 0.62, 0.05), CFrame.new(0, 0.5, -0.55), C.white, Enum.Material.Fabric)
	add("Acc_Collar", V3(0.5, 0.12, 0.06), CFrame.new(0, 0.86, -0.56), C.white, Enum.Material.Fabric)
	addPair("Acc_BowtieWing", V3(0.28, 0.2, 0.08), V3(0.16, 0.86, -0.6), C.wine, Enum.Material.Fabric)
	add("Acc_BowtieKnot", V3(0.12, 0.16, 0.1), CFrame.new(0, 0.86, -0.62), C.wine, Enum.Material.Fabric)
	add("Acc_Vest", V3(1.05, 1.0, 0.07), CFrame.new(0, -0.12, -0.55), rgb(58, 62, 76), Enum.Material.Fabric)
	addPair("Acc_Lapel", V3(0.3, 0.95, 0.08), V3(0.46, 0.4, -0.56), C.black, Enum.Material.Fabric)
	addPair("Acc_Glove", V3(0.6, 0.62, 0.62), V3(1.5, -0.88, 0), C.white, Enum.Material.SmoothPlastic)
	addPair("Acc_Cuff", V3(1.03, 0.12, 1.03), V3(1.5, -0.52, 0), C.white, Enum.Material.SmoothPlastic)
	addPair("Acc_Tail", V3(0.85, 1.3, 0.1), V3(0.45, -1.4, 0.56), C.black, Enum.Material.Fabric)
	addPair("Acc_Shoe", V3(0.95, 0.42, 1.5), V3(0.5, -2.84, -0.14), C.black, Enum.Material.Leather)
	add("Acc_WatchChain_1", V3(0.34, 0.05, 0.05), CFrame.new(0.28, -0.05, -0.59) * CFrame.Angles(0, 0, math.rad(18)), C.gold, Enum.Material.Metal)
	add("Acc_WatchChain_2", V3(0.3, 0.05, 0.05), CFrame.new(0.5, -0.28, -0.59) * CFrame.Angles(0, 0, math.rad(-25)), C.gold, Enum.Material.Metal)
	add("Acc_Tray", V3(0.85, 0.06, 0.55), CFrame.new(1.5, -1.02, -0.5), C.silver, Enum.Material.Metal)
	add("Acc_TrayCloth", V3(0.5, 0.05, 0.34), CFrame.new(1.5, -0.96, -0.45), C.white, Enum.Material.Fabric)
end

-- 小孩：反戴棒球帽 + 短裤 + 创可贴
function DECOR.npc_kid(add, addPair)
	addPair("Acc_Shorts", V3(1.08, 0.95, 1.06), V3(0.5, -1.3, 0), C.denim, Enum.Material.Fabric)
	add("Cap_Crown", V3(1.14, 0.44, 1.14), CFrame.new(0, 2.16, 0), C.red, Enum.Material.Fabric, { owner = "Head" })
	add("Cap_Brim", V3(1.3, 0.1, 0.68), CFrame.new(0, 2.0, 0.62) * CFrame.Angles(math.rad(10), 0, 0), C.red, Enum.Material.Fabric, { owner = "Head" })
	add("Cap_Button", V3(0.14, 0.07, 0.14), CFrame.new(0, 2.4, 0), C.red, Enum.Material.Fabric, { owner = "Head" })

	add("Acc_BandAid_1", V3(0.26, 0.09, 0.04), CFrame.new(0.24, 1.62, -0.52) * CFrame.Angles(0, 0, math.rad(35)), C.beige, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_BandAid_2", V3(0.24, 0.08, 0.04), CFrame.new(0.2, 1.6, -0.53) * CFrame.Angles(0, 0, math.rad(-20)), C.beige, Enum.Material.Fabric, { owner = "Head" })
	add("Acc_BandAidKnee", V3(0.32, 0.1, 0.05), CFrame.new(0.5, -2.35, -0.55), C.beige, Enum.Material.Fabric)

	addPair("Acc_Sneaker", V3(0.95, 0.42, 1.45), V3(0.5, -2.85, -0.1), C.white, Enum.Material.Fabric)
	addPair("Acc_Sock", V3(1.02, 0.26, 1.02), V3(0.5, -2.55, 0), C.white, Enum.Material.Fabric)
	add("Acc_Logo", V3(0.5, 0.5, 0.05), CFrame.new(0, 0.3, -0.55), C.red, Enum.Material.Fabric)
	add("Acc_LogoStar", V3(0.22, 0.22, 0.06), CFrame.new(0, 0.3, -0.57) * CFrame.Angles(0, 0, math.rad(45)), C.yellow, Enum.Material.Fabric)
	addPair("Acc_Pocket", V3(0.5, 0.32, 0.06), V3(0.4, -0.42, -0.55), C.yellow, Enum.Material.Fabric)
	addPair("Acc_Hand", V3(0.6, 0.48, 0.6), V3(1.5, -1.02, 0), C.skin, Enum.Material.SmoothPlastic)
	addPair("Acc_ShoeLace", V3(0.5, 0.06, 0.08), V3(0.5, -2.68, -0.55), C.gray, Enum.Material.Fabric)
end

-- 神秘买家：半透明斗篷 + Neon 发光眼睛
function DECOR.npc_ghost(add, addPair)
	add("Acc_Cloak", V3(2.7, 2.5, 1.45), CFrame.new(0, 0, 0), C.pale, Enum.Material.Fabric, { transparency = 0.45 })
	add("Acc_Hood", V3(1.72, 0.95, 0.8), CFrame.new(0, 1.55, 0.3), C.pale, Enum.Material.Fabric, { transparency = 0.4, owner = "Head" })
	add("Acc_HoodRim", V3(1.82, 0.18, 0.88), CFrame.new(0, 1.95, 0.3), C.white, Enum.Material.Fabric, { transparency = 0.35, owner = "Head" })
	addPair("Acc_Sleeve", V3(1.2, 1.7, 1.2), V3(1.45, -0.15, 0), C.pale, Enum.Material.Fabric, { transparency = 0.45 })

	local hem = {
		{ -1.0, -1.55, 0.62 }, { -0.5, -1.4, 0.72 }, { 0, -1.6, 0.6 }, { 0.5, -1.45, 0.7 }, { 1.0, -1.55, 0.64 },
	}
	for index, row in ipairs(hem) do
		add("Acc_Hem" .. index, V3(0.42, row[3], 0.95), CFrame.new(row[1], row[2], 0.2), C.pale, Enum.Material.Fabric, { transparency = 0.45 })
	end

	addPair("Acc_Eye", V3(0.24, 0.24, 0.12), V3(0.3, 1.55, -0.66), C.neon, Enum.Material.Neon, { owner = "Head" })
	add("Acc_Glow", V3(0.7, 0.7, 0.1), CFrame.new(0, 1.55, -0.62), C.neon, Enum.Material.Neon, { transparency = 0.85, owner = "Head" })

	add("Acc_Chain_1", V3(0.08, 0.5, 0.08), CFrame.new(0.85, -0.55, -0.55) * CFrame.Angles(0, 0, math.rad(20)), C.silver, Enum.Material.Metal)
	add("Acc_Chain_2", V3(0.08, 0.4, 0.08), CFrame.new(0.78, -1.0, -0.6) * CFrame.Angles(0, 0, math.rad(-15)), C.silver, Enum.Material.Metal)
	add("Acc_Chain_3", V3(0.08, 0.45, 0.08), CFrame.new(-0.82, -0.7, -0.55) * CFrame.Angles(0, 0, math.rad(-20)), C.silver, Enum.Material.Metal)

	add("Acc_Wisp_1", V3(0.3, 0.3, 0.3), CFrame.new(1.55, 0.15, 0.55), C.neon, Enum.Material.Neon, { shape = Enum.PartType.Ball, transparency = 0.55 })
	add("Acc_Wisp_2", V3(0.26, 0.26, 0.26), CFrame.new(-1.65, 0.35, -0.4), C.neon, Enum.Material.Neon, { shape = Enum.PartType.Ball, transparency = 0.6 })
	add("Acc_Wisp_3", V3(0.22, 0.22, 0.22), CFrame.new(0.85, -1.15, -0.85), C.neon, Enum.Material.Neon, { shape = Enum.PartType.Ball, transparency = 0.65 })
end

-- ===================== 规格表 =====================

NpcModels.SPECS = {
	npc_rich = {
		torso = C.navy, head = C.skin, arms = C.navy, legs = C.navy,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_rich,
	},
	npc_dealer = {
		torso = rgb(150, 70, 55), head = C.skinTan, arms = rgb(150, 70, 55), legs = C.denim,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_dealer,
	},
	npc_granny = {
		torso = rgb(110, 84, 112), head = C.skin, arms = rgb(110, 84, 112), legs = C.gray,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_granny,
	},
	npc_nerd = {
		torso = rgb(60, 130, 140), head = C.skin, arms = rgb(60, 130, 140), legs = rgb(45, 50, 70),
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_nerd,
	},
	npc_brawler = {
		torso = C.wine, head = C.skinTan, arms = C.skinTan, legs = rgb(62, 62, 68),
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.SmoothPlastic, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_brawler,
	},
	npc_butler = {
		torso = C.black, head = C.skin, arms = C.black, legs = C.black,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		decorate = DECOR.npc_butler,
	},
	npc_kid = {
		torso = C.yellow, head = C.skin, arms = C.yellow, legs = C.skin,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.SmoothPlastic,
		decorate = DECOR.npc_kid,
	},
	npc_ghost = {
		torso = C.pale, head = C.pale, arms = C.pale, legs = C.pale,
		torsoMat = Enum.Material.Fabric, headMat = Enum.Material.SmoothPlastic,
		armMat = Enum.Material.Fabric, legMat = Enum.Material.Fabric,
		transparency = 0.5,
		decorate = DECOR.npc_ghost,
	},
}

NpcModels.IDS = {
	"npc_rich", "npc_dealer", "npc_granny", "npc_nerd",
	"npc_brawler", "npc_butler", "npc_kid", "npc_ghost",
}


-- 装饰件重挂到最近的躯干部件：手套/袖口 -> 手臂，帽子/眼镜 -> 头。
-- R6 只有 6 个关节，手臂上的手必须焊在手臂上，否则举手时手会留在原地。
local RIG_BODY_NAMES = { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }

local function rebindAccessories(model)
	local bodies = {}
	for _, name in ipairs(RIG_BODY_NAMES) do
		local part = model:FindFirstChild(name)
		if part ~= nil then
			bodies[name] = part
		end
	end
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") and bodies[part.Name] == nil then
			local best, bestDistance = nil, math.huge
			for _, body in pairs(bodies) do
				local distance = (body.Position - part.Position).Magnitude
				if distance < bestDistance then
					best, bestDistance = body, distance
				end
			end
			if best ~= nil then
				for _, existing in ipairs(model:GetDescendants()) do
					if existing:IsA("Weld") and existing.Part1 == part then
						existing:Destroy()
					end
				end
				local weld = Instance.new("Weld")
				weld.Name = "Weld_" .. part.Name
				weld.Part0 = best
				weld.Part1 = part
				weld.C0 = best.CFrame:Inverse() * part.CFrame
				weld.Parent = best
			end
		end
	end
end

-- ===================== 生成 =====================

function NpcModels.build(id)
	local spec = NpcModels.SPECS[id]
	assert(spec ~= nil, "NpcModels: unknown npc id " .. tostring(id))

	local old = Characters:FindFirstChild(id)
	if old ~= nil then
		old:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = id

	local rig = buildRig(model, spec)

	local function add(name, size, cf, color, material, opts)
		opts = opts or {}
		local part = newPart(model, name, size, cf, color, material, opts)
		local ownerName = opts.owner or "Torso"
		local owner = model:FindFirstChild(ownerName)
		assert(owner ~= nil, "NpcModels: missing owner " .. ownerName)
		part:SetAttribute("NpcOwner", ownerName)
		if ownerName == "Head" then
			part:SetAttribute("NpcHeadAccessory", true)
		end
		weldTo(owner, part)
		return part
	end

	local function addPair(prefix, size, pos, color, material, opts)
		add(prefix .. "_R", size, CFrame.new(pos), color, material, opts)
		local mirrored = V3(-pos.X, pos.Y, pos.Z)
		add(prefix .. "_L", size, CFrame.new(mirrored), color, material, opts)
	end

	spec.decorate(add, addPair)
	rebindAccessories(model)
	model:SetAttribute("NpcRig", true)
	model.Parent = Characters

	-- 统计 / 自检（包围盒必须用 GetBoundingBox：圆柱件旋转后局部 Size 不等于世界尺寸）
	local parts = 0
	local welds = 0
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") then
			parts = parts + 1
		elseif part:IsA("Weld") then
			welds = welds + 1
		end
	end
	local bboxCFrame, bboxSize = model:GetBoundingBox()

	return {
		id = id,
		parts = parts,
		welds = welds,
		height = bboxSize.Y,
		minY = bboxCFrame.Position.Y - bboxSize.Y * 0.5,
		maxY = bboxCFrame.Position.Y + bboxSize.Y * 0.5,
	}
end

function NpcModels.buildAll()
	local report = {}
	for _, id in ipairs(NpcModels.IDS) do
		report[id] = NpcModels.build(id)
	end
	return report
end

-- ===================== QA 摆台 =====================

local QA_NAME = "__NpcQA"

function NpcModels.unstage()
	local ws = game:GetService("Workspace")
	local old = ws:FindFirstChild(QA_NAME)
	if old ~= nil then
		old:Destroy()
	end
end

--[[ 把模型摆到 Workspace 的纯色台上，供 MCP screen_capture 截图自查。
	pos 默认为 (0, 30, 0)：相机放在 (0, 0.6, -4.62)（等效 FOV 26 @ 14 格）正对脸。
]]
function NpcModels.stage(id, pos)
	local ws = game:GetService("Workspace")
	NpcModels.unstage()

	local holder = Instance.new("Folder")
	holder.Name = QA_NAME
	holder.Parent = ws

	local origin = pos or V3(0, 30, 0)
	local source = Characters:FindFirstChild(id)
	assert(source ~= nil, "NpcModels.stage: missing model " .. tostring(id))
	local model = source:Clone()
	model.Parent = holder
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
		end
	end
	model:PivotTo(CFrame.new(origin))

	local base = Instance.new("Part")
	base.Name = "Base"
	base.Anchored = true
	base.CanCollide = false
	base.Size = V3(6.5, 0.2, 6.5)
	local box = select(2, model:GetBoundingBox())
	local bcf = select(1, model:GetBoundingBox())
	base.Position = V3(bcf.Position.X, bcf.Position.Y - box.Y * 0.5 - 0.1, bcf.Position.Z)
	base.Color = rgb(46, 50, 60)
	base.Material = Enum.Material.Slate
	base.Parent = holder

	return model, origin
end

return NpcModels
