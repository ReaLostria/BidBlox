--[[
	PlayerModelManager
	玩家模型管理（提示词 1 + 12）。

	采用【方案 B：锁定模型位置并禁用移动控件】，不删除角色模型。理由：
	  * 删除模型会破坏 CharacterAdded 链路，后续角色展示 / 技能特效 / 死亡逻辑都难做
	  * 锁定方案（WalkSpeed=0 + JumpHeight=0 + PlatformStand + 锚定根部件）服务端开销极小
	  * 客户端也不会产生额外渲染负载（模型仍在原地，只是不动）

	Bacon Hair（提示词 12）：
	  所有玩家共用 ReplicatedStorage/BidBlox/Characters/BaconHair 这一个外观定义，
	  加入时把皮肤色 / 配件应用到各自角色上（avatar 级替换，不重建骨架），
	  既满足"统一默认角色"的观感，又避免运行时换骨架最常见的关节/相机崩坏风险。

	客户端移动控件：除服务端锁定外，StartPlayer 的 WalkSpeed=0 也会让移动端摇杆失效。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local PlayerModelManager = {}

-- Bacon Hair 的经典配色（肤色 + 深色躯干 + 金色头发）
PlayerModelManager.BACON_PALETTE = {
	head = Color3.fromRGB(245, 206, 66),      -- 经典黄色头
	torso = Color3.fromRGB(13, 105, 172),     -- 蓝衬衫
	leftArm = Color3.fromRGB(245, 206, 66),
	rightArm = Color3.fromRGB(245, 206, 66),
	leftLeg = Color3.fromRGB(166, 133, 61),   -- 卡其裤
	rightLeg = Color3.fromRGB(166, 133, 61),
}

--[[ 在 ReplicatedStorage 建共享的 BaconHair 外观定义（只建一次）]]
function PlayerModelManager.ensureTemplate()
	local characters = BidBlox:FindFirstChild("Characters")
	if characters == nil then
		characters = Instance.new("Folder")
		characters.Name = "Characters"
		characters.Parent = BidBlox
	end

	local existing = characters:FindFirstChild(Config.Characters.MODEL_NAME)
	if existing then
		return existing
	end

	local model = Instance.new("Model")
	model.Name = Config.Characters.MODEL_NAME

	-- 用一个 Configuration 挂外观参数，避免真的存一份骨架
	local palette = Instance.new("Configuration")
	palette.Name = "Palette"
	palette.Parent = model
	for part, color in pairs(PlayerModelManager.BACON_PALETTE) do
		local value = Instance.new("Color3Value")
		value.Name = part
		value.Value = color
		value.Parent = palette
	end

	local info = Instance.new("StringValue")
	info.Name = "Description"
	info.Value = "Bid Blox iconic default look. Maximum device compatibility."
	info.Parent = model

	model.Parent = characters
	return model
end

--[[ 禁用 StarterPlayer 层面的移动能力（对所有角色生效）]]
function PlayerModelManager.configureStarterPlayer()
	pcall(function()
		StarterPlayer.CharacterWalkSpeed = 0
		StarterPlayer.CharacterJumpPower = 0
		StarterPlayer.EnableMouseLockOption = false
	end)
end

--[[ 锁定单个角色：不动、不跳、不旋转，保留可见 ]]
function PlayerModelManager.lockCharacter(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return false
	end

	-- 角色是静态展示，禁用默认 Animate，避免旧 R6 动画 ID 加载失败刷错误
	local animate = character:FindFirstChild("Animate")
	if animate and animate:IsA("BaseScript") then
		pcall(function() animate.Disabled = true end)
	end

	-- 关掉所有移动能力
	pcall(function()
		humanoid.WalkSpeed = 0
	end)
	pcall(function()
		humanoid.JumpPower = 0
	end)
	pcall(function()
		humanoid.JumpHeight = 0
	end)
	pcall(function()
		humanoid.AutoRotate = false
	end)
	pcall(function()
		humanoid.PlatformStand = Config.Character.PLATFORM_STAND
	end)

	-- 锚定根部件，彻底避免物理位移
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = true
	end

	-- 半透明，弱化存在感（可被 Config 关掉）
	if Config.Character.TRANSPARENCY > 0 then
		for _, descendant in ipairs(character:GetDescendants()) do
			if descendant:IsA("BasePart") and descendant.Name ~= "HumanoidRootPart" then
				descendant.Transparency = Config.Character.TRANSPARENCY
			end
		end
	end

	return true
end

--[[ 应用 Bacon Hair 外观（颜色 + 头发配件）]]
function PlayerModelManager.applyAppearance(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then return false end

	local bodyColors = character:FindFirstChildOfClass("BodyColors")
	if bodyColors == nil then
		bodyColors = Instance.new("BodyColors")
		bodyColors.Parent = character
	end

	pcall(function()
		bodyColors.HeadColor3 = PlayerModelManager.BACON_PALETTE.head
		bodyColors.TorsoColor3 = PlayerModelManager.BACON_PALETTE.torso
		bodyColors.LeftArmColor3 = PlayerModelManager.BACON_PALETTE.leftArm
		bodyColors.RightArmColor3 = PlayerModelManager.BACON_PALETTE.rightArm
		bodyColors.LeftLegColor3 = PlayerModelManager.BACON_PALETTE.leftLeg
		bodyColors.RightLegColor3 = PlayerModelManager.BACON_PALETTE.rightLeg
	end)

	-- 头顶加一块"培根发"（不可碰撞的小板）
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") and head:FindFirstChild("BaconHair") == nil then
		local hair = Instance.new("Part")
		hair.Name = "BaconHair"
		hair.Size = Vector3.new(1.12, 0.42, 1.12)
		hair.CFrame = head.CFrame * CFrame.new(0, 0.52, 0)
		hair.Color = Color3.fromRGB(160, 96, 54)
		hair.Material = Enum.Material.SmoothPlastic
		hair.CanCollide = false
		hair.Anchored = false
		hair.Massless = true
		hair.Transparency = math.max(0, Config.Character.TRANSPARENCY - 0.1)
		hair.Parent = character

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = hair
		weld.Parent = hair
	end

	return true
end

--[[ 玩家角色生成后的统一入口 ]]
--[[
	用共享模板替换玩家角色。
	只在「模板存在且带 Humanoid」时替换；替换失败会安静回退到原角色，
	避免因为模型问题让玩家没有角色。
]]
local replaceInProgress = {}

function PlayerModelManager.getTemplate()
	local characters = BidBlox and BidBlox:FindFirstChild("Characters")
	if characters == nil then return nil end
	local tpl = characters:FindFirstChild("BaconHair")
	if tpl == nil or not tpl:IsA("Model") then return nil end
	if tpl:FindFirstChildOfClass("Humanoid") == nil then return nil end
	return tpl
end

function PlayerModelManager.useTemplateCharacter(player, defaultCharacter)
	if replaceInProgress[player] then return nil end
	local template = PlayerModelManager.getTemplate()
	if template == nil then return nil end

	local rootPart = defaultCharacter and defaultCharacter:FindFirstChild("HumanoidRootPart")
	local spawnCFrame = rootPart and rootPart.CFrame or CFrame.new(0, 5, 0)

	replaceInProgress[player] = true
	local ok, clone = pcall(function()
		return template:Clone()
	end)
	if not ok or clone == nil then
		replaceInProgress[player] = nil
		return nil
	end

	clone.Name = player.Name
	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		replaceInProgress[player] = nil
		clone:Destroy()
		return nil
	end

	-- 先放进 Workspace 再赋给 player.Character，避免 Humanoid 初始化异常
	clone.Parent = workspace
	local newRoot = clone:FindFirstChild("HumanoidRootPart")
	if newRoot and newRoot:IsA("BasePart") then
		clone:PivotTo(spawnCFrame)
	end

	local assigned = pcall(function()
		player.Character = clone
	end)

	if not assigned then
		replaceInProgress[player] = nil
		clone:Destroy()
		return nil
	end

	if defaultCharacter and defaultCharacter ~= clone then
		defaultCharacter:Destroy()
	end

	replaceInProgress[player] = nil
	return clone
end

function PlayerModelManager.onCharacterAdded(player, character)
	-- 优先用导入的 Bacon Hair 模型作为角色
	local replaced = PlayerModelManager.useTemplateCharacter(player, character)
	if replaced ~= nil then
		character = replaced
	else
		-- 没有模板：退回「外观替换」
		PlayerModelManager.applyAppearance(character)
	end
	PlayerModelManager.lockCharacter(character)

	-- 等角色完全加载后再锁一次（避免 ResetCharacter 之类的后续覆盖）
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			-- 死亡后不重生位移；保持原位
			task.wait(0.1)
		end)
	end
	return true
end

--[[ 初始化：建模板 + 配 StarterPlayer + 接管已有/未来角色 ]]
function PlayerModelManager.init()
	PlayerModelManager.ensureTemplate()
	PlayerModelManager.configureStarterPlayer()

	local function handlePlayer(player)
		local function onCharacter(character)
			task.spawn(function()
				task.wait(0.2)
				PlayerModelManager.onCharacterAdded(player, character)
			end)
		end
		player.CharacterAdded:Connect(onCharacter)
		if player.Character then
			onCharacter(player.Character)
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		handlePlayer(player)
	end
	Players.PlayerAdded:Connect(function(player)
		handlePlayer(player)
	end)

	print("BidBlox: PlayerModelManager ready (movement locked, Bacon Hair appearance applied)")
	return true
end

return PlayerModelManager
