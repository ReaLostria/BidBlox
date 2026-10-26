--[[
	NpcModels2：Bid Blox 拍卖 NPC 造型 v2（纯 Part R6）

	相对 v1 的改动（对应美术反馈）：
	  1. 服装做成薄片分层：躯干前后各一层 Thickness 0.06 的深色外套片，
	     领口/袖口用「比身体大一号的细环」做出层次，下摆比躯干宽 0.06 且低 0.05；
	  2. 所有装饰件贴合表面（距离 0.02~0.05），手上/肩上的道具一律与身体相交，
	     不再出现悬空的手推车把手 / 怀表链 / 挎包带；
	  3. 不再使用 rbxasset://textures/face.png：8 张脸各用 6~10 个小方块拼出
	     眉眼 / 胡子 / 眼镜 / 皱纹 / 疤 / 雀斑，五官全部焊在 Head 上；
	  4. npc_ghost：主体 Transparency 0.75 + Neon 轮廓框（躯干 4 条 / 手臂 2 条 /
	     头部 3 条），深色背景下也能看清剪影；
	  5. 每个模型 25~42 个 Part，R6 六关节、HumanoidRootPart 透明不碰撞、
	     NpcRig / NpcOwner 属性齐全（NpcOwner 与真实 Weld 的 Part0 严格一致）。

	骨架与 v1 完全一致：Head 2x1x1 + SpecialMesh(1.25)、Torso 2x2x1、
	Arm/Leg 1x2x1、6 个 Motor6D（C0/C1 逐条对齐 BaconHair）。

	运行方式（Studio Edit / execute_luau）：
		local M = require(<本模块>)
		M.buildAll()            -- 生成 / 覆盖 8 个模型
		M.stage("npc_rich")     -- 摆到 QA 台并摆好相机（截图用）
		M.unstage()             -- 清掉 QA 台
		M.audit()               -- 自检：部件数 / 悬空件 / NpcOwner 一致性
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Characters = BidBlox:WaitForChild("Characters")

local NpcModels = {}
local V3 = Vector3.new

local SMOOTH = Enum.Material.SmoothPlastic
local FABRIC = Enum.Material.SmoothPlastic
local LEATHER = Enum.Material.Leather
local METAL = Enum.Material.Metal
local WOOD = Enum.Material.Wood
local NEON = Enum.Material.Neon
local GLASS = Enum.Material.Glass

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

-- 共用调色板
local C = {
	skin = rgb(242, 202, 172),
	skinWarm = rgb(232, 186, 152),
	skinTan = rgb(214, 168, 128),
	skinDark = rgb(168, 120, 88),
	skinShadow = rgb(196, 146, 112),
	ink = rgb(38, 34, 38),
	black = rgb(26, 26, 30),
	charcoal = rgb(48, 50, 60),
	white = rgb(242, 242, 246),
	cream = rgb(228, 218, 194),
	navy = rgb(38, 46, 74),
	coatNavy = rgb(28, 34, 56),
	wine = rgb(116, 36, 48),
	wineDark = rgb(82, 24, 34),
	denim = rgb(54, 76, 116),
	denimDark = rgb(40, 58, 92),
	brown = rgb(124, 84, 52),
	darkBrown = rgb(84, 56, 36),
	orange = rgb(234, 126, 52),
	teal = rgb(52, 136, 140),
	tealDark = rgb(28, 90, 98),
	neon = rgb(96, 244, 255),
	pale = rgb(190, 216, 228),
	gold = rgb(246, 196, 78),
	silver = rgb(198, 206, 218),
	red = rgb(202, 62, 60),
	green = rgb(84, 142, 82),
	yellow = rgb(246, 212, 84),
	yellowDark = rgb(214, 176, 52),
	gray = rgb(122, 126, 136),
	beige = rgb(232, 212, 174),
	plum = rgb(108, 80, 112),
	plumDark = rgb(76, 52, 80),
	hairGray = rgb(206, 206, 212),
	hairBrown = rgb(74, 56, 44),
	stubble = rgb(96, 96, 108),
}

-- 几何常量：全部用「身体表面 + 间隙」推导，避免手写魔数导致悬空
local TORSO_HX, TORSO_HZ = 1, 0.5
local HEAD_HX, HEAD_HY, HEAD_HZ = 1.25, 0.625, 0.625 -- SpecialMesh 1.25 之后的可见尺寸
local GAP = 0.02 -- 服装片离身体表面的标准间隙

local function frontZ(thickness, gap)
	return -(TORSO_HZ + (gap or GAP) + thickness * 0.5)
end

local function backZ(thickness, gap)
	return TORSO_HZ + (gap or GAP) + thickness * 0.5
end

local function faceZ(thickness, gap)
	return -(HEAD_HZ + (gap or GAP) + thickness * 0.5)
end

local function newPart(model, name, size, cf, color, material, opts)
	opts = opts or {}
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material or SMOOTH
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

-- 圆柱片：Cylinder 的轴在局部 X 上，这里统一摆成 Y 轴（水平圆盘）或 Z 轴（正面圆片）
local function discCFrame(pos, axis)
	if axis == "z" then
		return CFrame.new(pos) * CFrame.Angles(0, math.rad(90), 0)
	end
	return CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
end

-- ===================== 骨架 =====================

local function buildRig(model, spec)
	local t = spec.transparency or 0
	local material = spec.material or SMOOTH

	local torso = newPart(model, "Torso", V3(2, 2, 1), CFrame.new(0, 0, 0), spec.torso, material, { transparency = t })
	local head = newPart(model, "Head", V3(2, 1, 1), CFrame.new(0, 1.5, 0), spec.head, spec.headMat or SMOOTH, { transparency = t })
	local leftArm = newPart(model, "Left Arm", V3(1, 2, 1), CFrame.new(-1.5, 0, 0), spec.arms, material, { transparency = t })
	local rightArm = newPart(model, "Right Arm", V3(1, 2, 1), CFrame.new(1.5, 0, 0), spec.arms, material, { transparency = t })
	local leftLeg = newPart(model, "Left Leg", V3(1, 2, 1), CFrame.new(-0.5, -2, 0), spec.legs, material, { transparency = t })
	local rightLeg = newPart(model, "Right Leg", V3(1, 2, 1), CFrame.new(0.5, -2, 0), spec.legs, material, { transparency = t })
	local hrp = newPart(model, "HumanoidRootPart", V3(2, 2, 1), CFrame.new(0, 0, 0), C.black, SMOOTH, { transparency = 1, castShadow = false })
	hrp.Anchored = true
	hrp.CanCollide = false
	model.PrimaryPart = hrp

	-- 标准 R6 头：SpecialMesh(Scale 1.25)。脸部不再用贴图，改用 Part 拼（见各 DECOR）
	local mesh = Instance.new("SpecialMesh")
	mesh.Name = "Mesh"
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = V3(1.25, 1.25, 1.25)
	mesh.Parent = head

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

-- ===================== 可复用的服装 / 五官小件 =====================

-- 躯干「环」：比躯干大 0.03，看起来就是贴身的领口 / 下摆 / 腰带
local function torsoHoop(add, name, y, height, color, material, opts)
	opts = opts or {}
	return add(name, V3(2.06, height, 1.06), CFrame.new(0, y, 0), color, material or FABRIC, opts)
end

-- 手臂「环」：袖口 / 腕带 / 绷带
local function armHoop(addPair, name, y, height, color, material, opts)
	opts = opts or {}
	addPair(name, V3(1.06, height, 1.06), V3(1.5, y, 0), color, material or FABRIC, opts)
end

-- 躯干正面薄片（默认厚 0.06、离表面 0.02）
local function frontPlate(add, name, width, height, x, y, color, material, opts)
	opts = opts or {}
	local thickness = opts.thickness or 0.06
	local z = opts.z or frontZ(thickness, opts.gap)
	local cf = CFrame.new(x, y, z)
	if opts.rotZ then
		cf = cf * CFrame.Angles(0, 0, math.rad(opts.rotZ))
	end
	return add(name, V3(width, height, thickness), cf, color, material or FABRIC, opts)
end

local function backPlate(add, name, width, height, x, y, color, material, opts)
	opts = opts or {}
	local thickness = opts.thickness or 0.06
	local z = opts.z or backZ(thickness, opts.gap)
	return add(name, V3(width, height, thickness), CFrame.new(x, y, z), color, material or FABRIC, opts)
end

-- 脸部件：默认贴在 Head 正面前方 0.02，厚 0.05
local function faceFeat(add, name, width, height, x, y, color, opts)
	opts = opts or {}
	local thickness = opts.thickness or 0.05
	local z = opts.z or faceZ(thickness)
	local cf = CFrame.new(x, y, z)
	if opts.rotZ then
		cf = cf * CFrame.Angles(0, 0, math.rad(opts.rotZ))
	end
	opts.owner = "Head"
	opts.castShadow = false
	return add(name, V3(width, height, thickness), cf, color, opts.material or SMOOTH, opts)
end

-- ===================== 各 NPC 的装饰件 =====================
--[[ 造型约定（8 个模型统一，v2.1 重做）
	1. 躯干底色 = 主服装色：薄片之间露出的缝是「深一档」而不是浅色边框（v1 的假相框就是这么来的）；
	2. 深度阶梯：外套片 z=-0.55（厚 0.06）→ 领口/驳头/口袋/包带 z=-0.60 → 金属件 z=-0.63，
	   任何两层不共面，避免 z-fighting；
	3. 五官统一在 y=1.28~1.82、|x|<=0.7，厚 0.06、z=-0.665（离头面 0.04），远看也能认出是谁；
	4. 成对件（手/鞋/袖口/短裤）全部与身体件相交 0.02 以上，禁止悬空。
]]

local DECOR = {}

-- 鼻子：一块肤色凸块，统一位置
local function nose(add, height, thickness)
	faceFeat(add, "Face_Nose", 0.13, height or 0.18, 0, 1.45, C.skinShadow, { thickness = thickness or 0.1 })
end

-- 老钱收藏家：礼帽 + 单片眼镜 + 金怀表链 + 三件套 + 白手套
function DECOR.npc_rich(add, addPair)
	-- 礼帽：帽檐压住头顶（-0.06 相交），帽冠 + 酒红帽带
	add("Cap_Brim", V3(0.1, 2.58, 2.58), discCFrame(V3(0, 2.16, 0), "y"), C.black, SMOOTH, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Cap_Crown", V3(0.52, 1.48, 1.48), discCFrame(V3(0, 2.45, 0), "y"), C.black, SMOOTH, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Cap_Band", V3(0.14, 1.52, 1.52), discCFrame(V3(0, 2.27, 0), "y"), C.wine, SMOOTH, { shape = Enum.PartType.Cylinder, owner = "Head" })

	-- 脸：眯眼 + 高眉 + 小胡子 + 一条法令纹
	faceFeat(add, "Face_Eye_R", 0.3, 0.12, 0.38, 1.64, C.ink)
	faceFeat(add, "Face_Eye_L", 0.3, 0.12, -0.38, 1.64, C.ink, { thickness = 0.04, z = -0.755 })
	faceFeat(add, "Face_Brow_R", 0.36, 0.09, 0.38, 1.82, C.hairBrown, { rotZ = -8 })
	faceFeat(add, "Face_Brow_L", 0.36, 0.09, -0.38, 1.82, C.hairBrown, { rotZ = 8 })
	faceFeat(add, "Face_Mouth", 0.34, 0.08, 0, 1.28, C.ink)
	faceFeat(add, "Face_Mustache", 0.42, 0.1, 0, 1.38, C.hairBrown)
	nose(add, 0.16, 0.1)

	-- 单片眼镜（左眼）+ 金链垂到颧骨
	add("Acc_Monocle", V3(0.06, 0.4, 0.4), discCFrame(V3(-0.38, 1.64, -0.69), "z"), C.gold, METAL, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Acc_MonocleLens", V3(0.04, 0.31, 0.31), discCFrame(V3(-0.38, 1.64, -0.72), "z"), C.skin, SMOOTH, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Acc_MonocleChain", V3(0.04, 0.36, 0.04), CFrame.new(-0.26, 1.44, -0.68) * CFrame.Angles(0, 0, math.rad(20)), C.gold, METAL, { owner = "Head" })

	-- 三件套：外套前片留 0.18 门襟；门襟里是马甲（深一档）+ 白衬衫尖 + 酒红领带
	frontPlate(add, "Cloth_Coat_R", 0.88, 1.72, 0.52, -0.14, C.navy)
	frontPlate(add, "Cloth_Coat_L", 0.88, 1.72, -0.52, -0.14, C.navy)
	backPlate(add, "Cloth_CoatBack", 1.96, 1.72, 0, -0.14, C.navy)
	frontPlate(add, "Cloth_Lapel_R", 0.3, 0.62, 0.34, 0.46, C.charcoal, SMOOTH, { z = -0.6, rotZ = -8 })
	frontPlate(add, "Cloth_Lapel_L", 0.3, 0.62, -0.34, 0.46, C.charcoal, SMOOTH, { z = -0.6, rotZ = 8 })
	torsoHoop(add, "Cloth_Collar", 0.9, 0.16, C.charcoal)
	torsoHoop(add, "Cloth_Hem", -1.06, 0.18, C.navy)

	frontPlate(add, "Cloth_Vest", 0.36, 1.1, 0, -0.26, rgb(64, 70, 94), SMOOTH, { z = -0.54, thickness = 0.04 })
	frontPlate(add, "Cloth_Shirt", 0.28, 0.34, 0, 0.66, C.white, SMOOTH, { z = -0.53, thickness = 0.04 })
	add("Acc_TieKnot", V3(0.2, 0.16, 0.1), CFrame.new(0, 0.82, -0.61), C.wine, SMOOTH)
	add("Acc_Tie", V3(0.16, 0.84, 0.06), CFrame.new(0, 0.34, -0.6), C.wine, SMOOTH)

	-- 怀表链：三段沿弧线接住表盘（每段端点相接，不悬空）
	add("Acc_Chain_1", V3(0.2, 0.05, 0.05), CFrame.new(0.38, 0.16, -0.63) * CFrame.Angles(0, 0, math.rad(-38)), C.gold, METAL)
	add("Acc_Chain_2", V3(0.2, 0.05, 0.05), CFrame.new(0.5, 0.0, -0.63) * CFrame.Angles(0, 0, math.rad(-52)), C.gold, METAL)
	add("Acc_Chain_3", V3(0.16, 0.05, 0.05), CFrame.new(0.59, -0.18, -0.63) * CFrame.Angles(0, 0, math.rad(-64)), C.gold, METAL)
	add("Acc_Watch", V3(0.06, 0.36, 0.36), discCFrame(V3(0.62, -0.42, -0.64), "z"), C.gold, METAL, { shape = Enum.PartType.Cylinder })
	add("Acc_WatchFace", V3(0.04, 0.28, 0.28), discCFrame(V3(0.62, -0.42, -0.67), "z"), C.white, SMOOTH, { shape = Enum.PartType.Cylinder })

	-- 袖口 / 手 / 皮鞋
	armHoop(addPair, "Acc_Cuff", -0.8, 0.12, C.white)
	addPair("Acc_Hand", V3(0.6, 0.46, 0.58), V3(1.5, -1.12, 0), C.skin, SMOOTH)
	addPair("Acc_Shoe", V3(0.98, 0.4, 1.46), V3(0.5, -2.86, -0.14), C.black, LEATHER)
end

-- 二手商贩：鸭舌帽 + 格子衬衫 + 卷袖 + 腰包 + 斜挎带
function DECOR.npc_dealer(add, addPair)
	add("Cap_Crown", V3(1.36, 0.34, 1.36), CFrame.new(0, 2.2, 0), C.green, SMOOTH, { owner = "Head" })
	add("Cap_Brim", V3(1.42, 0.08, 0.64), CFrame.new(0, 2.07, -0.54) * CFrame.Angles(math.rad(-16), 0, 0), C.green, SMOOTH, { owner = "Head" })
	add("Cap_Button", V3(0.12, 0.06, 0.12), CFrame.new(0, 2.38, 0), C.green, SMOOTH, { owner = "Head" })

	-- 脸：笑眼 + 大眼睛 + 咧嘴 + 络腮胡茬
	faceFeat(add, "Face_Eye_R", 0.24, 0.15, 0.37, 1.64, C.ink)
	faceFeat(add, "Face_Eye_L", 0.24, 0.15, -0.37, 1.64, C.ink)
	faceFeat(add, "Face_Brow_R", 0.3, 0.07, 0.38, 1.8, C.hairBrown, { rotZ = -5 })
	faceFeat(add, "Face_Brow_L", 0.3, 0.07, -0.38, 1.8, C.hairBrown, { rotZ = 5 })
	faceFeat(add, "Face_Mouth", 0.44, 0.09, 0, 1.28, C.ink)
	faceFeat(add, "Face_Smile_R", 0.05, 0.09, 0.21, 1.31, C.ink, { rotZ = 26 })
	faceFeat(add, "Face_Smile_L", 0.05, 0.09, -0.21, 1.31, C.ink, { rotZ = -26 })
	nose(add, 0.16, 0.1)

	-- 格子衬衫：整片前片 + 2 竖 2 横压在片上 0.035
	frontPlate(add, "Cloth_Shirt", 1.96, 1.74, 0, -0.08, rgb(178, 98, 76), Enum.Material.Fabric)
	backPlate(add, "Cloth_ShirtBack", 1.96, 1.74, 0, -0.08, rgb(128, 64, 52))
	torsoHoop(add, "Cloth_Collar", 0.9, 0.16, rgb(128, 64, 52))
	torsoHoop(add, "Cloth_Hem", -1.06, 0.18, rgb(128, 64, 52))
	frontPlate(add, "Cloth_PlaidV_R", 0.06, 1.6, 0.56, -0.08, C.cream, SMOOTH, { thickness = 0.03, z = -0.59 })
	frontPlate(add, "Cloth_PlaidV_L", 0.06, 1.6, -0.56, -0.08, C.cream, SMOOTH, { thickness = 0.03, z = -0.59 })
	frontPlate(add, "Cloth_PlaidH_T", 1.84, 0.06, 0, 0.44, C.cream, SMOOTH, { thickness = 0.03, z = -0.59 })
	frontPlate(add, "Cloth_PlaidH_B", 1.84, 0.06, 0, -0.62, C.cream, SMOOTH, { thickness = 0.03, z = -0.59 })

	-- 腰带 + 腰包（压进腰侧 0.02）+ 斜挎带（两端都落在腰包和肩上）
	torsoHoop(add, "Acc_Belt", -0.98, 0.2, C.darkBrown, LEATHER)
	add("Acc_Buckle", V3(0.26, 0.18, 0.06), CFrame.new(0, -0.98, -0.6), C.gold, METAL)
	add("Acc_Satchel", V3(0.74, 0.54, 0.36), CFrame.new(0.74, -0.88, -0.6), C.brown, LEATHER)
	add("Acc_SatchelFlap", V3(0.76, 0.18, 0.38), CFrame.new(0.74, -0.68, -0.6), C.darkBrown, LEATHER)
	add("Acc_SatchelBuckle", V3(0.14, 0.14, 0.05), CFrame.new(0.74, -0.75, -0.8), C.gold, METAL)
	add("Acc_Strap", V3(0.16, 2.2, 0.06), CFrame.new(0, 0.02, -0.6) * CFrame.Angles(0, 0, math.rad(42)), C.darkBrown, LEATHER)

	-- 卷袖：小臂露皮肤 0.68，卷边压在皮肤上
	addPair("Acc_Forearm", V3(1.02, 0.72, 1.02), V3(1.5, -0.68, 0), C.skinTan, SMOOTH)
	armHoop(addPair, "Acc_RolledCuff", -0.34, 0.18, C.cream)
	addPair("Acc_Boot", V3(0.98, 0.46, 1.44), V3(0.5, -2.84, -0.12), C.darkBrown, LEATHER)
end

-- 拾荒老太太：头巾 + 披肩 + 围裙 + 手杖（穿手落地）
function DECOR.npc_granny(add, addPair)
	add("Cap_Scarf", V3(1.4, 0.4, 1.4), CFrame.new(0, 2.2, 0), C.wine, SMOOTH, { owner = "Head" })
	add("Cap_ScarfBand", V3(1.44, 0.2, 1.44), CFrame.new(0, 1.94, 0), C.wineDark, SMOOTH, { owner = "Head" })

	-- 脸：半透明老花镜 + 皱纹 + 小鼻子（眼睛从镜片里透出来）
	faceFeat(add, "Face_Eye_R", 0.18, 0.12, 0.34, 1.63, C.ink)
	faceFeat(add, "Face_Eye_L", 0.18, 0.12, -0.34, 1.63, C.ink)
	faceFeat(add, "Acc_Lens_R", 0.36, 0.28, 0.34, 1.63, C.hairGray, { material = GLASS, transparency = 0.62, thickness = 0.03, z = -0.7 })
	faceFeat(add, "Acc_Lens_L", 0.36, 0.28, -0.34, 1.63, C.hairGray, { material = GLASS, transparency = 0.62, thickness = 0.03, z = -0.7 })
	faceFeat(add, "Acc_LensBridge", 0.16, 0.05, 0, 1.63, C.hairGray, { thickness = 0.04, z = -0.7 })
	faceFeat(add, "Face_Brow_R", 0.26, 0.06, 0.34, 1.8, C.hairGray, { rotZ = -8 })
	faceFeat(add, "Face_Brow_L", 0.26, 0.06, -0.34, 1.8, C.hairGray, { rotZ = 8 })
	faceFeat(add, "Face_Mouth", 0.3, 0.07, 0, 1.26, C.ink)
	nose(add, 0.16, 0.1)

	-- 披肩：盖肩 + 前襟 + 胸针
	add("Acc_Shawl", V3(2.04, 0.52, 1.1), CFrame.new(0, 0.6, 0.02), C.brown, SMOOTH)
	add("Acc_ShawlCollar", V3(1.5, 0.14, 1.12), CFrame.new(0, 0.88, 0.02), C.darkBrown, SMOOTH)
	add("Acc_ShawlPin", V3(0.14, 0.14, 0.06), CFrame.new(-0.62, 0.74, -0.6), C.gold, METAL)

	-- 围裙（前片压住下摆，口袋再压围裙 0.03）
	frontPlate(add, "Acc_Apron", 1.4, 1.24, 0, -0.52, C.cream)
	frontPlate(add, "Cloth_ApronStrap_R", 0.09, 0.36, 0.5, 0.28, C.cream, SMOOTH, { thickness = 0.04, z = -0.57 })
	frontPlate(add, "Cloth_ApronStrap_L", 0.09, 0.36, -0.5, 0.28, C.cream, SMOOTH, { thickness = 0.04, z = -0.57 })
	frontPlate(add, "Acc_ApronPocket", 0.66, 0.4, 0, -0.66, rgb(206, 188, 152), SMOOTH, { thickness = 0.08, z = -0.6 })
	torsoHoop(add, "Cloth_Hem", -1.02, 0.18, C.plumDark)
	backPlate(add, "Cloth_CardiganBack", 1.96, 1.7, 0, -0.02, C.plumDark)

	-- 手杖：杆穿过手掌（-0.2 相交），杆头在手上方，杆尾落地
	add("Acc_CaneShaft", V3(0.1, 2.0, 0.1), CFrame.new(1.5, -1.98, -0.22), C.brown, WOOD)
	add("Acc_CaneHandle", V3(0.36, 0.1, 0.1), CFrame.new(1.35, -1.0, -0.22), C.darkBrown, WOOD)
	add("Acc_CaneTip", V3(0.12, 0.08, 0.12), CFrame.new(1.5, -3.02, -0.22), C.charcoal, SMOOTH)

	armHoop(addPair, "Acc_Cuff", -0.8, 0.16, C.beige)
	addPair("Acc_Hand", V3(0.6, 0.46, 0.58), V3(1.5, -1.12, 0), C.skin, SMOOTH)
	addPair("Acc_Shoe", V3(0.98, 0.4, 1.42), V3(0.5, -2.84, -0.14), C.black, LEATHER)
end

-- 极客收藏家：连帽衫 + 双肩包 + 大黑框眼镜 + 补丁
function DECOR.npc_nerd(add, addPair)
	add("Acc_Hood", V3(1.5, 0.58, 0.5), CFrame.new(0, 1.14, 0.62), C.tealDark, SMOOTH, { owner = "Head" })
	add("Acc_HoodRim", V3(1.56, 0.12, 0.54), CFrame.new(0, 1.42, 0.62), C.teal, SMOOTH, { owner = "Head" })

	-- 脸：大黑框 + 反光 + 抬眉 + 露齿笑
	faceFeat(add, "Acc_Glasses_R", 0.46, 0.34, 0.38, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_Glasses_L", 0.46, 0.34, -0.38, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_GlassesBridge", 0.18, 0.07, 0, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Face_Sclera_R", 0.3, 0.2, 0.36, 1.63, C.white, { thickness = 0.04, z = -0.72 })
	faceFeat(add, "Face_Sclera_L", 0.3, 0.2, -0.36, 1.63, C.white, { thickness = 0.04, z = -0.72 })
	faceFeat(add, "Face_Pupil_R", 0.12, 0.14, 0.34, 1.62, C.ink, { thickness = 0.03, z = -0.75 })
	faceFeat(add, "Face_Pupil_L", 0.12, 0.14, -0.34, 1.62, C.ink, { thickness = 0.03, z = -0.75 })
	faceFeat(add, "Face_Brow_R", 0.28, 0.07, 0.38, 1.87, C.hairBrown, { rotZ = -6 })
	faceFeat(add, "Face_Brow_L", 0.28, 0.07, -0.38, 1.87, C.hairBrown, { rotZ = 6 })
	faceFeat(add, "Face_Mouth", 0.34, 0.09, 0, 1.27, C.ink)
	faceFeat(add, "Face_Teeth", 0.2, 0.05, 0, 1.27, C.white, { thickness = 0.03, z = -0.7 })
	nose(add, 0.16, 0.1)

	-- 连帽衫：口袋 / 拉链 / 抽绳 / 领口 / 下摆
	frontPlate(add, "Cloth_Pocket", 1.24, 0.44, 0, -0.56, C.tealDark)
	frontPlate(add, "Cloth_Zipper", 0.06, 1.34, 0, 0.3, C.gray, SMOOTH, { thickness = 0.03, z = -0.59 })
	add("Acc_Drawstring_R", V3(0.06, 0.4, 0.06), CFrame.new(0.26, 0.82, -0.56), C.white, SMOOTH)
	add("Acc_Drawstring_L", V3(0.06, 0.4, 0.06), CFrame.new(-0.26, 0.82, -0.56), C.white, SMOOTH)
	torsoHoop(add, "Cloth_Collar", 0.9, 0.16, C.tealDark)
	torsoHoop(add, "Cloth_Hem", -1.06, 0.18, C.tealDark)

	-- 双肩包（背面压进背 0.02）+ 肩带（搭在肩膀上）
	add("Acc_Backpack", V3(1.24, 1.24, 0.52), CFrame.new(0, 0.12, 0.74), C.tealDark, SMOOTH)
	add("Acc_BackpackFlap", V3(1.26, 0.3, 0.54), CFrame.new(0, 0.62, 0.74), C.teal, SMOOTH)
	add("Acc_BackpackBuckle", V3(0.18, 0.14, 0.06), CFrame.new(0, 0.5, 1.0), C.gray, METAL)
	add("Acc_Strap_R", V3(0.18, 1.1, 0.08), CFrame.new(0.56, 0.52, -0.56), C.tealDark, SMOOTH)
	add("Acc_Strap_L", V3(0.18, 1.1, 0.08), CFrame.new(-0.56, 0.52, -0.56), C.tealDark, SMOOTH)

	-- 袖口 / 手 / 球鞋
	armHoop(addPair, "Acc_Cuff", -0.82, 0.16, C.tealDark)
	addPair("Acc_Hand", V3(0.6, 0.46, 0.58), V3(1.5, -1.12, 0), C.skin, SMOOTH)
	addPair("Acc_Sneaker", V3(0.98, 0.4, 1.46), V3(0.5, -2.84, -0.12), C.white, SMOOTH)
	addPair("Acc_Sole", V3(1.0, 0.12, 1.48), V3(0.5, -3.06, -0.12), C.gray, SMOOTH)
	frontPlate(add, "Acc_Patch", 0.3, 0.3, 0.52, 0.34, C.orange)
end

-- 打手：背心 + 绷带 + 军牌 + 脸上的疤
function DECOR.npc_brawler(add, addPair)
	-- 脸：压低的怒眉 + 断鼻 + 疤 + 下巴胡茬
	faceFeat(add, "Face_Brow_R", 0.36, 0.1, 0.38, 1.76, C.hairBrown, { thickness = 0.07, rotZ = 18 })
	faceFeat(add, "Face_Brow_L", 0.36, 0.1, -0.38, 1.76, C.hairBrown, { thickness = 0.07, rotZ = -18 })
	faceFeat(add, "Face_Eye_R", 0.24, 0.12, 0.36, 1.6, C.ink)
	faceFeat(add, "Face_Eye_L", 0.24, 0.12, -0.36, 1.6, C.ink)
	nose(add, 0.2, 0.12)
	faceFeat(add, "Face_Mouth", 0.38, 0.08, 0, 1.25, C.ink)
	faceFeat(add, "Face_Scar", 0.05, 0.3, 0.5, 1.46, C.skinShadow, { thickness = 0.04, rotZ = 16 })

	-- 背心：U 形领口（3 条）+ 下摆 + 腰带
	frontPlate(add, "Cloth_Neck_R", 0.09, 0.3, -0.32, 0.86, C.wineDark, SMOOTH, { thickness = 0.03, z = -0.59 })
	frontPlate(add, "Cloth_Neck_L", 0.09, 0.3, 0.32, 0.86, C.wineDark, SMOOTH, { thickness = 0.03, z = -0.59 })
	frontPlate(add, "Cloth_NeckBottom", 0.73, 0.09, 0, 0.72, C.wineDark, SMOOTH, { thickness = 0.03, z = -0.59 })
	torsoHoop(add, "Cloth_Hem", -0.96, 0.16, C.wineDark)
	torsoHoop(add, "Acc_Belt", -1.06, 0.2, C.black, LEATHER)
	add("Acc_Buckle", V3(0.26, 0.18, 0.06), CFrame.new(0, -1.06, -0.6), C.silver, METAL)

	-- 军牌：两条链 + 牌
	add("Acc_DogTagChain_1", V3(0.32, 0.05, 0.05), CFrame.new(-0.14, 0.52, -0.6) * CFrame.Angles(0, 0, math.rad(42)), C.silver, METAL)
	add("Acc_DogTagChain_2", V3(0.32, 0.05, 0.05), CFrame.new(0.14, 0.52, -0.6) * CFrame.Angles(0, 0, math.rad(-42)), C.silver, METAL)
	add("Acc_DogTag", V3(0.16, 0.18, 0.05), CFrame.new(0, 0.38, -0.6), C.silver, METAL)

	-- 手臂：腕带 / 绷带 / 指虎 / 手臂疤
	armHoop(addPair, "Acc_WristTape", -0.62, 0.18, C.cream)
	armHoop(addPair, "Acc_Wrap", -0.9, 0.16, C.charcoal)
	addPair("Acc_Knuckle", V3(0.32, 0.16, 0.32), V3(1.5, -1.04, -0.26), C.charcoal, SMOOTH)
	addPair("Acc_ArmScar", V3(0.06, 0.4, 0.04), V3(1.5, 0.22, -0.52), C.skinShadow)
	addPair("Acc_Boot", V3(1.0, 0.5, 1.46), V3(0.5, -2.82, -0.12), C.black, LEATHER)
end

-- 管家：燕尾服 + 领结 + 白手套 + 托盘
function DECOR.npc_butler(add, addPair)
	-- 头发：后脑一片 + 两鬓
	add("Acc_Hair", V3(1.38, 0.14, 0.92), CFrame.new(0, 2.12, 0.1), C.coatNavy, SMOOTH, { owner = "Head" })
	faceFeat(add, "Face_Sideburn_R", 0.1, 0.38, 0.66, 1.5, C.coatNavy, { thickness = 0.04, rotZ = -4 })
	faceFeat(add, "Face_Sideburn_L", 0.1, 0.38, -0.66, 1.5, C.coatNavy, { thickness = 0.04, rotZ = 4 })

	-- 脸：深眼窝 + 一字胡 + 平嘴
	faceFeat(add, "Face_Eye_R", 0.24, 0.1, 0.36, 1.62, C.ink)
	faceFeat(add, "Face_Eye_L", 0.24, 0.1, -0.36, 1.62, C.ink)
	faceFeat(add, "Face_Brow_R", 0.32, 0.07, 0.36, 1.78, C.coatNavy, { rotZ = -4 })
	faceFeat(add, "Face_Brow_L", 0.32, 0.07, -0.36, 1.78, C.coatNavy, { rotZ = 4 })
	faceFeat(add, "Face_Mouth", 0.3, 0.06, 0, 1.28, C.ink)
	faceFeat(add, "Face_Mustache", 0.36, 0.08, 0, 1.38, C.coatNavy)
	nose(add, 0.16, 0.1)

	-- 燕尾服：前后片 + 驳头 + 领口 + 下摆 + 燕尾
	frontPlate(add, "Cloth_Coat_R", 0.88, 1.72, 0.52, -0.14, C.charcoal)
	frontPlate(add, "Cloth_Coat_L", 0.88, 1.72, -0.52, -0.14, C.charcoal)
	backPlate(add, "Cloth_CoatBack", 1.96, 1.72, 0, -0.14, C.charcoal)
	frontPlate(add, "Cloth_Lapel_R", 0.28, 0.56, 0.34, 0.5, C.black, SMOOTH, { z = -0.6, rotZ = -8 })
	frontPlate(add, "Cloth_Lapel_L", 0.28, 0.56, -0.34, 0.5, C.black, SMOOTH, { z = -0.6, rotZ = 8 })
	torsoHoop(add, "Cloth_Collar", 0.9, 0.16, C.black)
	torsoHoop(add, "Cloth_Hem", -1.06, 0.18, C.charcoal)
	add("Acc_Tail_R", V3(0.82, 1.24, 0.08), CFrame.new(0.45, -1.5, 0.55), C.charcoal, SMOOTH)
	add("Acc_Tail_L", V3(0.82, 1.24, 0.08), CFrame.new(-0.45, -1.5, 0.55), C.charcoal, SMOOTH)

	-- 白衬衫胸片 + 马甲 + 领结
	frontPlate(add, "Acc_Shirt", 0.3, 0.72, 0, 0.5, C.white, SMOOTH, { z = -0.53, thickness = 0.04 })
	frontPlate(add, "Acc_Vest", 0.62, 0.92, 0, -0.24, rgb(58, 62, 78), SMOOTH, { z = -0.6, thickness = 0.04 })
	add("Acc_BowtieKnot", V3(0.14, 0.16, 0.1), CFrame.new(0, 0.86, -0.63), C.wine, SMOOTH)
	addPair("Acc_BowtieWing", V3(0.28, 0.22, 0.08), V3(0.19, 0.86, -0.61), C.wine, SMOOTH)

	-- 袖口 / 白手套 / 皮鞋
	armHoop(addPair, "Acc_Cuff", -0.5, 0.14, C.white)
	addPair("Acc_Glove", V3(0.64, 0.62, 0.64), V3(1.5, -1.06, 0), C.white, SMOOTH)
	addPair("Acc_Shoe", V3(0.98, 0.4, 1.48), V3(0.5, -2.84, -0.16), C.black, LEATHER)

	-- 托盘：压在右手套顶上，杯子和垫布落在盘里
	add("Acc_Tray", V3(0.92, 0.05, 0.62), CFrame.new(1.5, -0.74, -0.62), C.silver, METAL)
	add("Acc_TrayCloth", V3(0.54, 0.04, 0.36), CFrame.new(1.5, -0.71, -0.63), C.white, SMOOTH)
	add("Acc_TrayCup", V3(0.14, 0.2, 0.14), CFrame.new(1.6, -0.6, -0.55), C.white, SMOOTH)
end

-- 小孩：反戴棒球帽 + 短袖 + 短裤 + 创可贴 + 雀斑
function DECOR.npc_kid(add, addPair)
	add("Cap_Crown", V3(1.36, 0.34, 1.36), CFrame.new(0, 2.2, 0), C.red, SMOOTH, { owner = "Head" })
	add("Cap_Brim", V3(1.4, 0.08, 0.6), CFrame.new(0, 2.06, 0.58) * CFrame.Angles(math.rad(14), 0, 0), C.red, SMOOTH, { owner = "Head" })
	add("Cap_Button", V3(0.12, 0.06, 0.12), CFrame.new(0, 2.38, 0), C.red, SMOOTH, { owner = "Head" })

	-- 脸：大眼 + 张嘴笑 + 雀斑 + 创可贴
	faceFeat(add, "Face_Sclera_R", 0.3, 0.26, 0.36, 1.64, C.white, { thickness = 0.04, z = -0.665 })
	faceFeat(add, "Face_Sclera_L", 0.3, 0.26, -0.36, 1.64, C.white, { thickness = 0.04, z = -0.665 })
	faceFeat(add, "Face_Pupil_R", 0.14, 0.16, 0.34, 1.63, C.ink, { thickness = 0.04, z = -0.7 })
	faceFeat(add, "Face_Pupil_L", 0.14, 0.16, -0.34, 1.63, C.ink, { thickness = 0.04, z = -0.7 })
	faceFeat(add, "Face_Brow_R", 0.24, 0.06, 0.36, 1.83, C.hairBrown, { rotZ = -8 })
	faceFeat(add, "Face_Brow_L", 0.24, 0.06, -0.36, 1.83, C.hairBrown, { rotZ = 8 })
	faceFeat(add, "Face_Mouth", 0.36, 0.07, 0, 1.28, C.ink)
	faceFeat(add, "Face_Smile_R", 0.05, 0.08, 0.2, 1.31, C.ink, { rotZ = 26 })
	faceFeat(add, "Face_Smile_L", 0.05, 0.08, -0.2, 1.31, C.ink, { rotZ = -26 })
	nose(add, 0.14, 0.09)
	faceFeat(add, "Face_BandAid", 0.22, 0.09, 0.46, 1.42, C.beige, { thickness = 0.03, z = -0.67, rotZ = 22 })

	-- 短袖 T 恤：袖管 + 下摆 + 胸口徽章
	addPair("Acc_Sleeve", V3(1.06, 0.72, 1.06), V3(1.5, 0.6, 0), C.yellow, SMOOTH)
	torsoHoop(add, "Cloth_Hem", -0.96, 0.14, C.yellowDark)
	frontPlate(add, "Acc_Logo", 0.56, 0.56, 0, 0.18, C.red)
	frontPlate(add, "Acc_LogoStar", 0.26, 0.26, 0, 0.18, C.yellow, SMOOTH, { thickness = 0.04, z = -0.6, rotZ = 45 })

	-- 短裤 / 袜子 / 球鞋 / 膝盖创可贴
	addPair("Acc_Shorts", V3(1.04, 0.82, 1.06), V3(0.5, -1.36, 0), C.denim, SMOOTH)
	torsoHoop(add, "Acc_ShortsBelt", -0.98, 0.1, C.denimDark, SMOOTH)
	addPair("Acc_Sock", V3(1.0, 0.3, 1.0), V3(0.5, -2.58, 0), C.white, SMOOTH)
	addPair("Acc_Sneaker", V3(1.0, 0.42, 1.48), V3(0.5, -2.9, -0.14), C.white, SMOOTH)
	addPair("Acc_Sole", V3(1.02, 0.12, 1.5), V3(0.5, -3.12, -0.14), C.gray, SMOOTH)
	add("Acc_KneeBandAid", V3(0.32, 0.1, 0.05), CFrame.new(0.5, -2.36, -0.56) * CFrame.Angles(0, 0, math.rad(18)), C.beige, SMOOTH)
end

-- 神秘买家：半透明本体 + Neon 轮廓框 + 发光眼
function DECOR.npc_ghost(add, addPair)
	local bodyTrans = 0.78
	local frameColor = C.neon

	-- 兜帽（只做体积）+ 兜帽边
	add("Acc_Hood", V3(1.7, 0.88, 0.62), CFrame.new(0, 1.52, 0.5), C.pale, SMOOTH, { owner = "Head", transparency = bodyTrans })
	add("Acc_HoodRim", V3(1.76, 0.14, 0.68), CFrame.new(0, 1.95, 0.46), C.pale, SMOOTH, { owner = "Head", transparency = 0.55 })

	-- 发光眼 + 发光嘴
	faceFeat(add, "Acc_Eye_R", 0.3, 0.22, 0.38, 1.63, frameColor, { material = NEON, thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_Eye_L", 0.3, 0.22, -0.38, 1.63, frameColor, { material = NEON, thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_Mouth", 0.36, 0.06, 0, 1.28, frameColor, { material = NEON, thickness = 0.04, z = -0.7 })

	-- 躯干轮廓：4 条细 Neon 边（贴在躯干表面外侧 0.02）
	add("Acc_FrameTop", V3(2.04, 0.06, 0.06), CFrame.new(0, 1.02, -0.53), frameColor, NEON, { castShadow = false })
	add("Acc_FrameBottom", V3(2.04, 0.06, 0.06), CFrame.new(0, -1.02, -0.53), frameColor, NEON, { castShadow = false })
	add("Acc_Frame_R", V3(0.06, 2.1, 0.06), CFrame.new(1.02, 0, -0.53), frameColor, NEON, { castShadow = false })
	add("Acc_Frame_L", V3(0.06, 2.1, 0.06), CFrame.new(-1.02, 0, -0.53), frameColor, NEON, { castShadow = false })

	-- 手臂外轮廓
	add("Acc_ArmFrame_R", V3(0.06, 2.1, 0.06), CFrame.new(2.02, 0, -0.53), frameColor, NEON, { castShadow = false })
	add("Acc_ArmFrame_L", V3(0.06, 2.1, 0.06), CFrame.new(-2.02, 0, -0.53), frameColor, NEON, { castShadow = false })

	-- 头部轮廓：左右竖条 + 顶条（贴着头面）
	add("Acc_HeadFrameTop", V3(2.56, 0.06, 0.06), CFrame.new(0, 2.12, -0.63), frameColor, NEON, { castShadow = false })
	add("Acc_HeadFrame_R", V3(0.06, 1.26, 0.06), CFrame.new(1.28, 1.5, -0.63), frameColor, NEON, { castShadow = false })
	add("Acc_HeadFrame_L", V3(0.06, 1.26, 0.06), CFrame.new(-1.28, 1.5, -0.63), frameColor, NEON, { castShadow = false })

	-- 斗篷后片 + 三条参差下摆
	add("Acc_Robe", V3(1.96, 1.84, 0.08), CFrame.new(0, 0.02, 0.56), C.pale, SMOOTH, { transparency = bodyTrans })
	add("Acc_Tatter_1", V3(0.92, 0.52, 0.08), CFrame.new(-0.56, -1.26, 0.56), C.pale, SMOOTH, { transparency = bodyTrans })
	add("Acc_Tatter_2", V3(0.72, 0.64, 0.08), CFrame.new(0, -1.36, 0.56), C.pale, SMOOTH, { transparency = bodyTrans })
	add("Acc_Tatter_3", V3(0.92, 0.46, 0.08), CFrame.new(0.56, -1.24, 0.56), C.pale, SMOOTH, { transparency = bodyTrans })

	-- 手腕锁链（贴躯干表面）+ 双手鬼火
	add("Acc_Chain_1", V3(0.06, 0.34, 0.06), CFrame.new(0.84, -0.5, -0.56), C.silver, METAL)
	add("Acc_Chain_2", V3(0.06, 0.34, 0.06), CFrame.new(0.74, -0.82, -0.56), C.silver, METAL)
	add("Acc_Chain_3", V3(0.06, 0.3, 0.06), CFrame.new(-0.84, -0.64, -0.56), C.silver, METAL)
	add("Acc_Wisp_R", V3(0.28, 0.28, 0.28), CFrame.new(1.78, -1.14, 0), frameColor, NEON, { shape = Enum.PartType.Ball, transparency = 0.3, castShadow = false })
	add("Acc_Wisp_L", V3(0.28, 0.28, 0.28), CFrame.new(-1.78, -1.14, 0), frameColor, NEON, { shape = Enum.PartType.Ball, transparency = 0.3, castShadow = false })
end

-- ===================== 规格表 =====================
--[[ 躯干底色 = 主服装色（薄片缝隙只露出深一档，不会形成浅色边框）。
	带头发的模型（rich/butler）把头顶那层写在装饰件里。
]]

NpcModels.SPECS = {
	npc_rich = {
		torso = C.coatNavy, head = C.skin, arms = C.coatNavy, legs = C.coatNavy,
		material = SMOOTH,
		decorate = DECOR.npc_rich,
	},
	npc_dealer = {
		torso = rgb(150, 72, 58), head = C.skinTan, arms = rgb(150, 72, 58), legs = C.denim,
		material = SMOOTH,
		decorate = DECOR.npc_dealer,
	},
	npc_granny = {
		torso = rgb(96, 70, 100), head = C.skin, arms = rgb(96, 70, 100), legs = C.gray,
		material = SMOOTH,
		decorate = DECOR.npc_granny,
	},
	npc_nerd = {
		torso = rgb(52, 130, 138), head = C.skin, arms = rgb(52, 130, 138), legs = rgb(46, 52, 72),
		material = SMOOTH,
		decorate = DECOR.npc_nerd,
	},
	npc_brawler = {
		torso = C.wine, head = C.skinTan, arms = C.skinTan, legs = rgb(64, 64, 70),
		material = SMOOTH,
		decorate = DECOR.npc_brawler,
	},
	npc_butler = {
		torso = C.black, head = C.skin, arms = C.black, legs = C.black,
		material = SMOOTH,
		decorate = DECOR.npc_butler,
	},
	npc_kid = {
		torso = C.yellow, head = C.skin, arms = C.yellow, legs = C.skin,
		material = SMOOTH,
		decorate = DECOR.npc_kid,
	},
	npc_ghost = {
		torso = C.pale, head = C.pale, arms = C.pale, legs = C.pale,
		material = SMOOTH,
		transparency = 0.78,
		decorate = DECOR.npc_ghost,
	},
}

NpcModels.IDS = {
	"npc_rich", "npc_dealer", "npc_granny", "npc_nerd",
	"npc_brawler", "npc_butler", "npc_kid", "npc_ghost",
}

-- ===================== 自检 =====================

local BODY_NAMES = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }
local PART_MIN, PART_MAX = 25, 42
local FLOAT_TOL = 0.07

-- 部件在世界轴上的半投影。Head 要乘上 SpecialMesh 的 1.25，否则脸会全部误报悬空。
local function axisRadius(part, axis)
	local cf = part.CFrame
	local s = part.Size
	local mesh = part:FindFirstChildOfClass("SpecialMesh")
	if mesh ~= nil then
		s = s * mesh.Scale
	end
	return math.abs(cf.RightVector:Dot(axis)) * s.X * 0.5
		+ math.abs(cf.UpVector:Dot(axis)) * s.Y * 0.5
		+ math.abs(cf.LookVector:Dot(axis)) * s.Z * 0.5
end

-- 两个盒子在世界轴上的近似间隙（只用于抓「明显悬空」，容差 0.02）
local function boxGap(a, b)
	local d = b.Position - a.Position
	local gx = math.max(0, math.abs(d.X) - axisRadius(a, Vector3.xAxis) - axisRadius(b, Vector3.xAxis))
	local gy = math.max(0, math.abs(d.Y) - axisRadius(a, Vector3.yAxis) - axisRadius(b, Vector3.yAxis))
	local gz = math.max(0, math.abs(d.Z) - axisRadius(a, Vector3.zAxis) - axisRadius(b, Vector3.zAxis))
	return Vector3.new(gx, gy, gz).Magnitude
end

function NpcModels.audit(id)
	local model = Characters:FindFirstChild(id)
	assert(model ~= nil, "NpcModels.audit: missing " .. tostring(id))

	local bodies = {}
	for _, name in ipairs(BODY_NAMES) do
		bodies[name] = model:FindFirstChild(name)
	end
	local all = {}
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") then
			table.insert(all, part)
		end
	end

	local parts, decor, floaters, ownerMismatch, missingWeld = 0, 0, {}, {}, {}
	for _, part in ipairs(all) do
		parts = parts + 1
		local isBody = bodies[part.Name] ~= nil or part.Name == "HumanoidRootPart"
		if not isBody then
			decor = decor + 1
			local ownerName = part:GetAttribute("NpcOwner")
			if ownerName == nil then
				table.insert(ownerMismatch, part.Name .. "(no attr)")
			else
				local owner = bodies[ownerName]
				if owner == nil then
					table.insert(ownerMismatch, part.Name .. "(bad owner " .. tostring(ownerName) .. ")")
				else
					local welded = false
					for _, w in ipairs(owner:GetChildren()) do
						if w:IsA("Weld") and w.Part1 == part then
							welded = true
							break
						end
					end
					if not welded then
						table.insert(missingWeld, part.Name .. "->" .. ownerName)
					end
				end
			end
			-- 最近邻：身体件和别的装饰件都算（帽扣压在帽顶上、表盘压在表壳上都算接触）
			local best = math.huge
			for _, other in ipairs(all) do
				if other ~= part then
					best = math.min(best, boxGap(other, part))
				end
			end
			if best > FLOAT_TOL then
				table.insert(floaters, string.format("%s gap=%.2f", part.Name, best))
			end
		end
	end

	local _, bboxSize = model:GetBoundingBox()
	return {
		id = id,
		parts = parts,
		decor = decor,
		height = bboxSize.Y,
		floaters = floaters,
		ownerMismatch = ownerMismatch,
		missingWeld = missingWeld,
		okParts = parts >= PART_MIN and parts <= PART_MAX,
	}
end

function NpcModels.auditAll()
	local rows = {}
	for _, id in ipairs(NpcModels.IDS) do
		local a = NpcModels.audit(id)
		table.insert(rows, string.format(
			"%-12s parts=%2d decor=%2d h=%.2f %s floaters=%d ownerErr=%d weldErr=%d%s",
			a.id, a.parts, a.decor, a.height,
			a.okParts and "OK " or "BAD",
			#a.floaters, #a.ownerMismatch, #a.missingWeld,
			(#a.floaters > 0 and ("  [" .. table.concat(a.floaters, ", ") .. "]") or "")
		))
	end
	return table.concat(rows, "\n")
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
	model:SetAttribute("NpcRig", true)
	model:SetAttribute("NpcStyle", "v2")

	buildRig(model, spec)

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
		add(prefix .. "_L", size, CFrame.new(-pos.X, pos.Y, pos.Z), color, material, opts)
	end

	spec.decorate(add, addPair)

	model.Parent = Characters

	-- 统计 / 自检
	local parts, welds = 0, 0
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
		local row = report[id]
		print(string.format("  %-12s parts=%2d welds=%2d h=%.2f", row.id, row.parts, row.welds, row.height))
	end
	return report
end

-- ===================== QA 摆台 =====================

local QA_NAME = "__NpcQA"

function NpcModels.unstage()
	local old = game:GetService("Workspace"):FindFirstChild(QA_NAME)
	if old ~= nil then
		old:Destroy()
	end
end

--[[ 把模型摆到 Workspace 的台子上并把 Studio 相机摆好（屏幕截图用）。
	模型包围盒中心落在 (0, 30, 0)，相机在 (0, 30, -h*2.45)，FOV 26。
]]
function NpcModels.stage(id, backdrop)
	local ws = game:GetService("Workspace")
	NpcModels.unstage()

	local holder = Instance.new("Folder")
	holder.Name = QA_NAME
	holder.Parent = ws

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

	local bcf, bsz = model:GetBoundingBox()
	model:PivotTo(model:GetPivot() + (Vector3.new(0, 30, 0) - bcf.Position))
	bcf, bsz = model:GetBoundingBox()

	local base = Instance.new("Part")
	base.Name = "Base"
	base.Anchored = true
	base.CanCollide = false
	base.Size = V3(7, 0.2, 7)
	base.Position = V3(0, bcf.Position.Y - bsz.Y * 0.5 - 0.1, 0)
	base.Color = rgb(46, 50, 60)
	base.Material = Enum.Material.Slate
	base.Parent = holder

	-- backdrop=true：给半透明角色（ghost）加暗背景板，青边才看得清
	if backdrop then
		base.Color = rgb(16, 18, 26)
		base.Material = Enum.Material.SmoothPlastic
		local wall = Instance.new("Part")
		wall.Name = "Backdrop"
		wall.Anchored = true
		wall.CanCollide = false
		wall.Size = V3(16, 14, 0.4)
		wall.Position = V3(0, bcf.Position.Y + 2, 4)
		wall.Color = rgb(10, 12, 20)
		wall.Material = Enum.Material.SmoothPlastic
		wall.Parent = holder
	end

	local distance = bsz.Y * 2.45
	local cam = workspace.CurrentCamera
	if cam then
		cam.FieldOfView = 26
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 30, -distance), Vector3.new(0, 30, 0))
	end

	return model, distance, bsz
end

return NpcModels
