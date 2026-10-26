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
	faceFeat(add, "Face_Eye_L", 0.3, 0.12, -0.38, 1.64, C.ink)
	faceFeat(add, "Face_Brow_R", 0.36, 0.09, 0.38, 1.82, C.hairBrown, { rotZ = -8 })
	faceFeat(add, "Face_Brow_L", 0.36, 0.09, -0.38, 1.82, C.hairBrown, { rotZ = 8 })
	faceFeat(add, "Face_Mouth", 0.34, 0.08, 0, 1.28, C.ink)
	faceFeat(add, "Face_Mustache", 0.42, 0.1, 0, 1.38, C.hairBrown)
	nose(add, 0.16, 0.1)
	faceFeat(add, "Face_Wrinkle_R", 0.16, 0.05, 0.6, 1.46, C.skinShadow, { thickness = 0.03, rotZ = -12 })

	-- 单片眼镜（左眼）+ 金链垂到颧骨
	add("Acc_Monocle", V3(0.06, 0.4, 0.4), discCFrame(V3(-0.38, 1.64, -0.69), "z"), C.gold, METAL, { shape = Enum.PartType.Cylinder, owner = "Head" })
	add("Acc_MonocleLens", V3(0.04, 0.31, 0.31), discCFrame(V3(-0.38, 1.64, -0.72), "z"), C.white, GLASS, { shape = Enum.PartType.Cylinder, transparency = 0.6, owner = "Head" })
	add("Acc_MonocleChain", V3(0.04, 0.36, 0.04), CFrame.new(-0.26, 1.44, -0.68) * CFrame.Angles(0, 0, math.rad(20)), C.gold, METAL, { owner = "Head" })

	-- 三件套：外套前片留 0.18 门襟；门襟里是马甲（深一档）+ 白衬衫尖 + 酒红领带
	frontPlate(add, "Cloth_Coat_R", 0.88, 1.72, 0.52, -0.14, C.navy)
	frontPlate(add, "Cloth_Coat_L", 0.88, 1.72, -0.52, -0.14, C.navy)
	backPlate(add, "Cloth_CoatBack", 1.96, 1.72, 0, -0.14, C.navy)
	frontPlate(add, "Cloth_Lapel_R", 0.3, 0.62, 0.34, 0.46, C.charcoal, SMOOTH, { z = -0.6, rotZ = -8 })
	frontPlate(add, "Cloth_Lapel_L", 0.3, 0.62, -0.34, 0.46, C.charcoal, SMOOTH, { z = -0.6, rotZ = 8 })
	torsoHoop(add, "Cloth_Collar", 0.9, 0.16, C.charcoal)
	torsoHoop(add, "Cloth_Hem", -1.06, 0.18, C.navy)

	frontPlate(add, "Cloth_Vest", 0.34, 1.1, 0, -0.26, C.charcoal, SMOOTH, { z = -0.54, thickness = 0.04 })
	frontPlate(add, "Cloth_Shirt", 0.3, 0.34, 0, 0.66, C.white, SMOOTH, { z = -0.56, thickness = 0.04 })
	add("Acc_TieKnot", V3(0.2, 0.16, 0.1), CFrame.new(0, 0.82, -0.61), C.wine, SMOOTH)
	add("Acc_Tie", V3(0.18, 0.6, 0.06), CFrame.new(0, 0.44, -0.6), C.wine, SMOOTH)
	add("Acc_PocketSquare", V3(0.18, 0.14, 0.05), CFrame.new(-0.64, 0.62, -0.605), C.cream, SMOOTH)

	-- 怀表链：三段沿弧线接住表盘（每段端点相接，不悬空）
	add("Acc_Chain_1", V3(0.2, 0.05, 0.05), CFrame.new(0.38, 0.16, -0.63) * CFrame.Angles(0, 0, math.rad(-38)), C.gold, METAL)
	add("Acc_Chain_2", V3(0.2, 0.05, 0.05), CFrame.new(0.5, 0.0, -0.63) * CFrame.Angles(0, 0, math.rad(-52)), C.gold, METAL)
	add("Acc_Chain_3", V3(0.16, 0.05, 0.05), CFrame.new(0.59, -0.18, -0.63) * CFrame.Angles(0, 0, math.rad(-64)), C.gold, METAL)
	add("Acc_Watch", V3(0.06, 0.36, 0.36), discCFrame(V3(0.62, -0.42, -0.64), "z"), C.gold, METAL, { shape = Enum.PartType.Cylinder })
	add("Acc_WatchFace", V3(0.04, 0.28, 0.28), discCFrame(V3(0.62, -0.42, -0.67), "z"), C.white, SMOOTH, { shape = Enum.PartType.Cylinder })

	-- 袖口 / 手 / 皮鞋
	armHoop(addPair, "Acc_Cuff", -0.78, 0.16, C.white)
	addPair("Acc_Hand", V3(0.6, 0.46, 0.58), V3(1.5, -1.12, 0), C.skin, SMOOTH)
	addPair("Acc_Shoe", V3(0.98, 0.4, 1.46), V3(0.5, -2.86, -0.14), C.black, LEATHER)
end

-- 二手商贩：鸭舌帽 + 格子衬衫 + 卷袖 + 腰包 + 斜挎带
function DECOR.npc_dealer(add, addPair)
	add("Cap_Crown", V3(1.22, 0.44, 1.22), CFrame.new(0, 2.24, 0), C.green, SMOOTH, { owner = "Head" })
	add("Cap_Brim", V3(1.36, 0.09, 0.6), CFrame.new(0, 2.06, -0.62) * CFrame.Angles(math.rad(-10), 0, 0), C.green, SMOOTH, { owner = "Head" })
	add("Cap_Button", V3(0.14, 0.06, 0.14), CFrame.new(0, 2.46, 0), C.green, SMOOTH, { owner = "Head" })

	-- 脸：笑眼 + 大眼睛 + 咧嘴 + 络腮胡茬
	faceFeat(add, "Face_Eye_R", 0.28, 0.18, 0.37, 1.64, C.ink)
	faceFeat(add, "Face_Eye_L", 0.28, 0.18, -0.37, 1.64, C.ink)
	faceFeat(add, "Face_Brow_R", 0.34, 0.08, 0.38, 1.82, C.hairBrown, { rotZ = -5 })
	faceFeat(add, "Face_Brow_L", 0.34, 0.08, -0.38, 1.82, C.hairBrown, { rotZ = 5 })
	faceFeat(add, "Face_Mouth", 0.44, 0.09, 0, 1.28, C.ink)
	faceFeat(add, "Face_Smile_R", 0.06, 0.12, 0.24, 1.33, C.ink, { rotZ = 28 })
	faceFeat(add, "Face_Smile_L", 0.06, 0.12, -0.24, 1.33, C.ink, { rotZ = -28 })
	nose(add, 0.16, 0.1)
	faceFeat(add, "Face_Stubble_R", 0.28, 0.24, 0.62, 1.2, C.stubble, { thickness = 0.04 })
	faceFeat(add, "Face_Stubble_L", 0.28, 0.24, -0.62, 1.2, C.stubble, { thickness = 0.04 })

	-- 格子衬衫：整片前片 + 2 竖 2 横压在片上 0.035
	frontPlate(add, "Cloth_Shirt", 1.96, 1.74, 0, -0.08, rgb(178, 98, 76))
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
	add("Acc_Satchel", V3(0.74, 0.54, 0.36), CFrame.new(0.62, -0.66, -0.62), C.brown, LEATHER)
	add("Acc_SatchelFlap", V3(0.76, 0.18, 0.38), CFrame.new(0.62, -0.46, -0.62), C.darkBrown, LEATHER)
	add("Acc_SatchelBuckle", V3(0.14, 0.14, 0.05), CFrame.new(0.62, -0.53, -0.82), C.gold, METAL)
	add("Acc_Strap", V3(0.16, 1.9, 0.06), CFrame.new(0, 0.16, -0.6) * CFrame.Angles(0, 0, math.rad(42)), C.darkBrown, LEATHER)

	-- 卷袖：小臂露皮肤 0.68，卷边压在皮肤上
	addPair("Acc_Forearm", V3(0.98, 0.7, 0.98), V3(1.5, -0.68, 0), C.skinTan, SMOOTH)
	armHoop(addPair, "Acc_RolledCuff", -0.34, 0.18, C.cream)
	addPair("Acc_Boot", V3(0.98, 0.46, 1.44), V3(0.5, -2.84, -0.12), C.darkBrown, LEATHER)
end

-- 拾荒老太太：头巾 + 披肩 + 围裙 + 手杖（穿手落地）
function DECOR.npc_granny(add, addPair)
	add("Cap_Scarf", V3(1.34, 0.52, 1.34), CFrame.new(0, 2.12, 0), C.wine, SMOOTH, { owner = "Head" })
	add("Cap_ScarfBand", V3(1.38, 0.22, 1.38), CFrame.new(0, 1.9, 0), C.wineDark, SMOOTH, { owner = "Head" })
	add("Acc_ScarfKnot", V3(0.34, 0.3, 0.34), CFrame.new(0.46, 1.74, 0.44), C.wine, SMOOTH, { owner = "Head" })
	add("Acc_ScarfTail_1", V3(0.28, 0.5, 0.12), CFrame.new(0.54, 1.38, 0.5), C.wine, SMOOTH, { owner = "Head" })
	add("Acc_ScarfTail_2", V3(0.22, 0.38, 0.1), CFrame.new(0.24, 1.22, 0.56), C.wineDark, SMOOTH, { owner = "Head" })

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
	faceFeat(add, "Face_Wrinkle_R", 0.18, 0.04, 0.6, 1.44, C.skinShadow, { thickness = 0.03, rotZ = -14 })

	-- 披肩：盖肩 + 前襟 + 胸针
	add("Acc_Shawl", V3(2.04, 0.52, 1.1), CFrame.new(0, 0.6, 0.02), C.brown, SMOOTH)
	add("Acc_ShawlCollar", V3(1.5, 0.14, 1.12), CFrame.new(0, 0.88, 0.02), C.darkBrown, SMOOTH)
	add("Acc_ShawlPin", V3(0.14, 0.14, 0.06), CFrame.new(-0.62, 0.74, -0.6), C.gold, METAL)

	-- 围裙（前片压住下摆，口袋再压围裙 0.03）
	frontPlate(add, "Acc_Apron", 1.4, 1.24, 0, -0.52, C.cream)
	frontPlate(add, "Acc_ApronPocket", 0.66, 0.4, 0, -0.66, C.beige, SMOOTH, { thickness = 0.08, z = -0.6 })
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
	add("Acc_Hood", V3(1.66, 0.92, 0.62), CFrame.new(0, 1.5, 0.54), C.tealDark, SMOOTH, { owner = "Head" })
	add("Acc_HoodRim", V3(1.72, 0.16, 0.68), CFrame.new(0, 1.95, 0.5), C.teal, SMOOTH, { owner = "Head" })

	-- 脸：大黑框 + 反光 + 抬眉 + 露齿笑
	faceFeat(add, "Face_Eye_R", 0.2, 0.2, 0.36, 1.63, C.ink)
	faceFeat(add, "Face_Eye_L", 0.2, 0.2, -0.36, 1.63, C.ink)
	faceFeat(add, "Acc_Glasses_R", 0.5, 0.38, 0.38, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_Glasses_L", 0.5, 0.38, -0.38, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Acc_GlassesBridge", 0.18, 0.07, 0, 1.63, C.black, { thickness = 0.05, z = -0.7 })
	faceFeat(add, "Face_Glint", 0.12, 0.05, 0.26, 1.74, C.white, { thickness = 0.03, z = -0.73 })
	faceFeat(add, "Face_Brow_R", 0.28, 0.07, 0.38, 1.87, C.hairBrown, { rotZ = -6 })
	faceFeat(add, "Face_Brow_L", 0.28, 0.07, -0.38, 1.87, C.hairBrown, { rotZ = 6 })
	faceFeat(add, "Face_Mouth", 0.34, 0.09, 0, 1.27, C.ink)
	faceFeat(add, "Face_Teeth", 0.2, 0.05, 0, 1.27, C.white, { thickness = 0.03, z = -0.7 })
	nose(add, 0.16, 0.1)

	-- 连帽衫：口袋 / 拉链 / 抽绳 / 领口 / 下摆
	frontPlate(add, "Cloth_Pocket", 1.24, 0.44, 0, -0.56, C.tealDark)
	frontPlate(add, "Cloth_Zipper", 0.06, 1.34, 0, 0.3, C.gray, SMOOTH, { thickness = 0.03, z = -0.59 })
	add("Acc_Drawstring_R", V3(0.06, 0.44, 0.06), CFrame.new(0.2, 1.0, -0.56), C.white, SMOOTH)
	add("Acc_Drawstring_L", V3(0.06, 0.44, 0.06), CFrame.new(-0.2, 1.0, -0.56), C.white, SMOOTH)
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
	faceFeat(add, "Face_Scar", 0.06, 0.4, 0.62, 1.54, C.skinShadow, { thickness = 0.04, rotZ = 16 })
	faceFeat(add, "Face_Stubble_R", 0.28, 0.24, 0.62, 1.16, C.stubble, { thickness = 0.04 })
	faceFeat(add, "Face_Stubble_L", 0.28, 0.24, -0.62, 1.16, C.stubble, { thickness = 0.04 })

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
	faceFeat(add, "Face_Sideburn_R", 0.16, 0.44, 0.72, 1.56, C.coatNavy, { thickness = 0.05, rotZ = -6 })
	faceFeat(add, "Face_Sideburn_L", 0.16, 0.44, -0.72, 1.56, C.coatNavy, { thickness = 0.05, rotZ = 6 })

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
	frontPlate(add, "Acc_Shirt", 0.42, 0.72, 0, 0.5, C.white, SMOOTH, { z = -0.56, thickness = 0.04 })
	frontPlate(add, "Acc_Vest", 1.02, 0.9, 0, -0.24, C.black, SMOOTH, { z = -0.6, thickness = 0.04 })
	add("Acc_BowtieKnot", V3(0.14, 0.16, 0.1), CFrame.new(0, 0.86, -0.63), C.wine, SMOOTH)
	addPair("Acc_BowtieWing", V3(0.28, 0.22, 0.08), V3(0.19, 0.86, -0.61), C.wine, SMOOTH)

	-- 袖口 / 白手套 / 皮鞋
	armHoop(addPair, "Acc_Cuff", -0.5, 0.14, C.white)
	addPair("Acc_Glove", V3(0.6, 0.6, 0.62), V3(1.5, -0.86, 0), C.white, SMOOTH)
	addPair("Acc_Shoe", V3(0.98, 0.4, 1.48), V3(0.5, -2.84, -0.16), C.black, LEATHER)

	-- 托盘：压在右手套顶上，杯子和垫布落在盘里
	add("Acc_Tray", V3(0.88, 0.05, 0.58), CFrame.new(1.5, -0.54, -0.06), C.silver, METAL)
	add("Acc_TrayCloth", V3(0.52, 0.04, 0.34), CFrame.new(1.5, -0.51, -0.07), C.white, SMOOTH)
	add("Acc_TrayCup", V3(0.14, 0.18, 0.14), CFrame.new(1.62, -0.4, 0.04), C.white, SMOOTH)
end

-- 小孩：反戴棒球帽 + 短袖 + 短裤 + 创可贴 + 雀斑
function DECOR.npc_kid(add, addPair)
	add("Cap_Crown", V3(1.18, 0.44, 1.18), CFrame.new(0, 2.22, 0), C.red, SMOOTH, { owner = "Head" })
	add("Cap_Brim", V3(1.32, 0.09, 0.64), CFrame.new(0, 2.02, 0.6) * CFrame.Angles(math.rad(12), 0, 0), C.red, SMOOTH, { owner = "Head" })
	add("Cap_Button", V3(0.12, 0.06, 0.12), CFrame.new(0, 2.45, 0), C.red, SMOOTH, { owner = "Head" })

	-- 脸：大眼 + 张嘴笑 + 雀斑 + 创可贴
	faceFeat(add, "Face_Sclera_R", 0.3, 0.26, 0.36, 1.64, C.white, { thickness = 0.04, z = -0.665 })
	faceFeat(add, "Face_Sclera_L", 0.3, 0.26, -0.36, 1.64, C.white, { thickness = 0.04, z = -0.665 })
	faceFeat(add, "Face_Pupil_R", 0.14, 0.16, 0.34, 1.63, C.ink, { thickness = 0.04, z = -0.7 })
	faceFeat(add, "Face_Pupil_L", 0.14, 0.16, -0.34, 1.63, C.ink, { thickness = 0.04, z = -0.7 })
	faceFeat(add, "Face_Brow_R", 0.24, 0.06, 0.36, 1.83, C.hairBrown, { rotZ = -8 })
	faceFeat(add, "Face_Brow_L", 0.24, 0.06, -0.36, 1.83, C.hairBrown, { rotZ = 8 })
	faceFeat(add, "Face_Mouth", 0.4, 0.09, 0, 1.28, C.ink)
	faceFeat(add, "Face_Smile_R", 0.06, 0.1, 0.22, 1.32, C.ink, { rotZ = 26 })
	faceFeat(add, "Face_Smile_L", 0.06, 0.1, -0.22, 1.32, C.ink, { rotZ = -26 })
	nose(add, 0.14, 0.09)
	faceFeat(add, "Face_Freckle_R", 0.14, 0.06, 0.58, 1.5, C.skinShadow, { thickness = 0.03, z = -0.66 })
	faceFeat(add, "Face_Freckle_L", 0.14, 0.06, -0.58, 1.5, C.skinShadow, { thickness = 0.03, z = -0.66 })
	faceFeat(add, "Face_BandAid", 0.26, 0.09, -0.66, 1.42, C.beige, { thickness = 0.03, z = -0.67, rotZ = 32 })

	-- 短袖 T 恤：袖管 + 下摆 + 胸口徽章
	addPair("Acc_Sleeve", V3(1.06, 0.72, 1.06), V3(1.5, 0.6, 0), C.yellow, SMOOTH)
	torsoHoop(add, "Cloth_Hem", -0.96, 0.14, C.yellowDark)
	frontPlate(add, "Acc_Logo", 0.56, 0.56, 0, 0.18, C.red)
	frontPlate(add, "Acc_LogoStar", 0.26, 0.26, 0, 0.18, C.yellow, SMOOTH, { thickness = 0.04, z = -0.6, rotZ = 45 })

	-- 短裤 / 袜子 / 球鞋 / 膝盖创可贴
	addPair("Acc_Shorts", V3(1.04, 0.82, 1.06), V3(0.5, -1.36, 0), C.denim, SMOOTH)
	torsoHoop(add, "Acc_ShortsBelt", -0.98, 0.1, C.denimDark, SMOOTH)
	addPair("Acc_Sock", V3(1.0, 0.26, 1.0), V3(0.5, -2.62, 0), C.white, SMOOTH)
	addPair("Acc_Sneaker", V3(1.0, 0.4, 1.46), V3(0.5, -2.86, -0.12), C.white, SMOOTH)
	addPair("Acc_Sole", V3(1.02, 0.1, 1.48), V3(0.5, -3.06, -0.12), C.gray, SMOOTH)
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
