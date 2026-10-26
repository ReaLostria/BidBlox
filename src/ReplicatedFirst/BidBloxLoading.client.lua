--[[
	BidBloxLoading（ReplicatedFirst / LocalScript）
	《Bid Blox》开场加载动画。

	为什么放在 ReplicatedFirst：它在游戏内容复制之前就运行，能立刻接管屏幕，
	避免玩家看到默认天空盒或加载闪屏。

	表现：
	  * 全屏渐变背景
	  * "BID BLOX" 逐字母弹入 + 三条方块装饰（呼应"Blox"）
	  * 进度条 + 动态状态文案
	  * 可跳过（移动端友好）
	  * 超时保护：资源再慢也会在 MAX_DISPLAY_TIME 后进入游戏

	约束：这里不读取任何"权威游戏状态"，纯表现层。
	     用独立文本表是因为 Config/Loc 可能还没复制过来，
	     后续多语言接入时再统一（见文件末尾注释）。
]]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

ReplicatedFirst:RemoveDefaultLoadingScreen()

-- ===== 本地配置（与 Config.Loading 保持一致）=====
local SETTINGS = {
	MIN_DISPLAY_TIME = 2.0,
	MAX_DISPLAY_TIME = 14,
	FADE_TIME = 0.45,
	TITLE_IN_TIME = 0.9,
	BAR_TWEEN_TIME = 0.3,
	SKIP_AFTER = 1.0,
}

local TEXT = {
	TITLE_FIRST = "BID",
	TITLE_SECOND = "BLOX",
	TAGLINE = "Live auction. Outbid everyone.",
	PHASE_ROOMS = "Preparing auction rooms",
	PHASE_BIDDERS = "Waking up the bidders",
	PHASE_ASSETS = "Loading assets",
	PHASE_READY = "Ready",
	PHASE_TIMEOUT = "Still loading, entering anyway...",
	SKIP_HINT = "Tap anywhere to skip",
}

local COLORS = {
	BgTop = Color3.fromRGB(22, 26, 42),
	BgBottom = Color3.fromRGB(8, 9, 16),
	Accent = Color3.fromRGB(255, 190, 60),
	AccentAlt = Color3.fromRGB(90, 170, 255),
	Blox = Color3.fromRGB(80, 210, 130),
	Text = Color3.fromRGB(238, 242, 250),
	TextMuted = Color3.fromRGB(150, 160, 180),
	Bar = Color3.fromRGB(32, 38, 56),
}

local startedAt = os.clock()
local finished = false

-- ===== 容器 =====

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local loadingGui = playerGui:FindFirstChild("BidBloxLoadingUI")
if loadingGui ~= nil and not loadingGui:IsA("ScreenGui") then
	loadingGui:Destroy()
	loadingGui = nil
end
if loadingGui == nil then
	loadingGui = Instance.new("ScreenGui")
	loadingGui.Name = "BidBloxLoadingUI"
	loadingGui.ResetOnSpawn = false
	loadingGui.IgnoreGuiInset = true
	loadingGui.DisplayOrder = 1000
	loadingGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	loadingGui.Parent = playerGui
end

local function corner(instance, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = instance
	return c
end

local root = Instance.new("Frame")
root.Name = "LoadingRoot"
root.Size = UDim2.fromScale(1, 1)
root.BackgroundColor3 = COLORS.BgBottom
root.BackgroundTransparency = 1
root.BorderSizePixel = 0
root.ZIndex = 100
root.Parent = loadingGui

local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, COLORS.BgTop),
	ColorSequenceKeypoint.new(1, COLORS.BgBottom),
})
gradient.Rotation = 90
gradient.Parent = root

-- ===== 标题：逐字母 =====

local titleRow = Instance.new("Frame")
titleRow.Name = "TitleRow"
titleRow.BackgroundTransparency = 1
titleRow.Size = UDim2.fromScale(0.72, 0.16)
titleRow.Position = UDim2.fromScale(0.5, 0.42)
titleRow.AnchorPoint = Vector2.new(0.5, 0.5)
titleRow.ZIndex = 102
titleRow.Parent = root

local titleLetters = {}

local function addLetter(parent, character, color, order, total)
	local label = Instance.new("TextLabel")
	label.Name = "Letter" .. character .. order
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.Text = character
	label.TextColor3 = color
	label.TextScaled = true
	label.TextTransparency = 1
	label.TextSize = 64
	label.Size = UDim2.fromScale(1 / total, 1)
	label.Position = UDim2.fromScale((order - 1) / total, 0)
	label.ZIndex = 103
	label.Parent = parent

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.AccentAlt
	stroke.Thickness = 2
	stroke.Transparency = 1
	stroke.Parent = label

	table.insert(titleLetters, { label = label, stroke = stroke, order = order })
	return label
end

-- "BID BLOX" = 8 个字符（含空格占位）
local titleText = TEXT.TITLE_FIRST .. " " .. TEXT.TITLE_SECOND
local total = #titleText
for index = 1, total do
	local character = string.sub(titleText, index, index)
	if character == " " then
		-- 空格：建一个透明占位，保持字母宽度一致
		local spacer = Instance.new("Frame")
		spacer.Name = "Spacer" .. index
		spacer.BackgroundTransparency = 1
		spacer.Size = UDim2.fromScale(1 / total, 1)
		spacer.Position = UDim2.fromScale((index - 1) / total, 0)
		spacer.ZIndex = 102
		spacer.Parent = titleRow
	else
		local isSecondWord = index > #TEXT.TITLE_FIRST
		addLetter(titleRow, character, isSecondWord and COLORS.Accent or COLORS.Text, index, total)
	end
end

-- 标语
local tagline = Instance.new("TextLabel")
tagline.Name = "Tagline"
tagline.BackgroundTransparency = 1
tagline.Font = Enum.Font.GothamMedium
tagline.Text = TEXT.TAGLINE
tagline.TextColor3 = COLORS.TextMuted
tagline.TextScaled = true
tagline.TextTransparency = 1
tagline.TextSize = 24
tagline.Size = UDim2.fromScale(0.6, 0.05)
tagline.Position = UDim2.fromScale(0.5, 0.52)
tagline.AnchorPoint = Vector2.new(0.5, 0.5)
tagline.ZIndex = 102
tagline.Parent = root

-- 三条方块装饰（呼应 "Blox"）
local bloxRow = Instance.new("Frame")
bloxRow.Name = "BloxRow"
bloxRow.BackgroundTransparency = 1
bloxRow.Size = UDim2.fromScale(0.14, 0.035)
bloxRow.Position = UDim2.fromScale(0.5, 0.34)
bloxRow.AnchorPoint = Vector2.new(0.5, 0.5)
bloxRow.ZIndex = 102
bloxRow.Parent = root

local bloxes = {}
for index = 1, 3 do
	local blox = Instance.new("Frame")
	blox.Name = "Blox" .. index
	blox.BackgroundColor3 = (index == 2) and COLORS.Accent or ((index == 1) and COLORS.Blox or COLORS.AccentAlt)
	blox.BackgroundTransparency = 1
	blox.BorderSizePixel = 0
	blox.Size = UDim2.fromScale(0.24, 0.7)
	blox.Position = UDim2.fromScale((index - 1) * 0.38, 0.15)
	blox.ZIndex = 103
	blox.Parent = bloxRow
	corner(blox, 4)
	table.insert(bloxes, blox)
end

-- ===== 进度条 =====

local barBackground = Instance.new("Frame")
barBackground.Name = "BarBackground"
barBackground.Size = UDim2.fromScale(0.46, 0.02)
barBackground.Position = UDim2.fromScale(0.5, 0.62)
barBackground.AnchorPoint = Vector2.new(0.5, 0.5)
barBackground.BackgroundColor3 = COLORS.Bar
barBackground.BackgroundTransparency = 1
barBackground.BorderSizePixel = 0
barBackground.ZIndex = 102
barBackground.Parent = root
corner(barBackground, 999)

local barFill = Instance.new("Frame")
barFill.Name = "BarFill"
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = COLORS.Accent
barFill.BackgroundTransparency = 1
barFill.BorderSizePixel = 0
barFill.ZIndex = 103
barFill.Parent = barBackground
corner(barFill, 999)

local fillGradient = Instance.new("UIGradient")
fillGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, COLORS.Accent),
	ColorSequenceKeypoint.new(1, COLORS.AccentAlt),
})
fillGradient.Parent = barFill

local percentLabel = Instance.new("TextLabel")
percentLabel.Name = "Percent"
percentLabel.BackgroundTransparency = 1
percentLabel.Font = Enum.Font.GothamBold
percentLabel.Text = "0%"
percentLabel.TextColor3 = COLORS.AccentAlt
percentLabel.TextScaled = true
percentLabel.TextTransparency = 1
percentLabel.TextSize = 24
percentLabel.Size = UDim2.fromScale(0.2, 0.035)
percentLabel.Position = UDim2.fromScale(0.5, 0.575)
percentLabel.AnchorPoint = Vector2.new(0.5, 0.5)
percentLabel.ZIndex = 102
percentLabel.Parent = root

local phaseLabel = Instance.new("TextLabel")
phaseLabel.Name = "Phase"
phaseLabel.BackgroundTransparency = 1
phaseLabel.Font = Enum.Font.GothamMedium
phaseLabel.Text = TEXT.PHASE_ROOMS
phaseLabel.TextColor3 = COLORS.Text
phaseLabel.TextScaled = true
phaseLabel.TextTransparency = 1
phaseLabel.TextSize = 24
phaseLabel.Size = UDim2.fromScale(0.5, 0.04)
phaseLabel.Position = UDim2.fromScale(0.5, 0.665)
phaseLabel.AnchorPoint = Vector2.new(0.5, 0.5)
phaseLabel.ZIndex = 102
phaseLabel.Parent = root

local skipLabel = Instance.new("TextLabel")
skipLabel.Name = "SkipHint"
skipLabel.BackgroundTransparency = 1
skipLabel.Font = Enum.Font.Gotham
skipLabel.Text = TEXT.SKIP_HINT
skipLabel.TextColor3 = COLORS.TextMuted
skipLabel.TextScaled = true
skipLabel.TextTransparency = 1
skipLabel.TextSize = 24
skipLabel.Size = UDim2.fromScale(0.4, 0.03)
skipLabel.Position = UDim2.fromScale(0.5, 0.93)
skipLabel.AnchorPoint = Vector2.new(0.5, 0.5)
skipLabel.ZIndex = 102
skipLabel.Parent = root

local skipButton = Instance.new("TextButton")
skipButton.Name = "SkipArea"
skipButton.Text = ""
skipButton.TextTransparency = 1
skipButton.BackgroundTransparency = 1
skipButton.Size = UDim2.fromScale(1, 1)
skipButton.ZIndex = 101
skipButton.Parent = root

-- ===== 动画 =====

local function fadeIn()
	TweenService:Create(root, TweenInfo.new(SETTINGS.FADE_TIME), { BackgroundTransparency = 0 }):Play()

	-- 逐字母弹入
	for _, item in ipairs(titleLetters) do
		task.delay((item.order - 1) * 0.06, function()
			TweenService:Create(item.label, TweenInfo.new(SETTINGS.TITLE_IN_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				TextTransparency = 0,
			}):Play()
			TweenService:Create(item.stroke, TweenInfo.new(SETTINGS.TITLE_IN_TIME), { Transparency = 0.55 }):Play()
		end)
	end

	-- 方块装饰依次亮起
	for index, blox in ipairs(bloxes) do
		task.delay(0.35 + index * 0.08, function()
			TweenService:Create(blox, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				BackgroundTransparency = 0,
			}):Play()
		end)
	end

	for _, instance in ipairs({ tagline, percentLabel, phaseLabel }) do
		TweenService:Create(instance, TweenInfo.new(SETTINGS.FADE_TIME), { TextTransparency = 0 }):Play()
	end
	for _, instance in ipairs({ barBackground, barFill }) do
		TweenService:Create(instance, TweenInfo.new(SETTINGS.FADE_TIME), { BackgroundTransparency = 0 }):Play()
	end
	task.delay(1.2, function()
		if not finished then
			TweenService:Create(skipLabel, TweenInfo.new(0.4), { TextTransparency = 0.5 }):Play()
		end
	end)
end

local function setProgress(alpha, phaseText)
	local clamped = math.clamp(alpha, 0, 1)
	TweenService:Create(barFill, TweenInfo.new(SETTINGS.BAR_TWEEN_TIME), {
		Size = UDim2.fromScale(clamped, 1),
	}):Play()
	percentLabel.Text = string.format("%d%%", math.floor(clamped * 100 + 0.5))
	if phaseText then
		phaseLabel.Text = phaseText
	end
end

local function finish(reason)
	if finished then return end
	finished = true

	phaseLabel.Text = (reason == "Timeout") and TEXT.PHASE_TIMEOUT or TEXT.PHASE_READY
	setProgress(1, nil)
	TweenService:Create(skipLabel, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()

	task.wait(SETTINGS.BAR_TWEEN_TIME + 0.1)

	TweenService:Create(root, TweenInfo.new(SETTINGS.FADE_TIME), { BackgroundTransparency = 1 }):Play()
	for _, item in ipairs(titleLetters) do
		TweenService:Create(item.label, TweenInfo.new(SETTINGS.FADE_TIME), { TextTransparency = 1 }):Play()
		TweenService:Create(item.stroke, TweenInfo.new(SETTINGS.FADE_TIME), { Transparency = 1 }):Play()
	end
	for _, blox in ipairs(bloxes) do
		TweenService:Create(blox, TweenInfo.new(SETTINGS.FADE_TIME), { BackgroundTransparency = 1 }):Play()
	end
	-- 文本类只能补间 TextTransparency，容器类只能补间 BackgroundTransparency
	for _, instance in ipairs({ tagline, percentLabel, phaseLabel }) do
		TweenService:Create(instance, TweenInfo.new(SETTINGS.FADE_TIME), { TextTransparency = 1 }):Play()
	end
	for _, instance in ipairs({ barBackground, barFill }) do
		TweenService:Create(instance, TweenInfo.new(SETTINGS.FADE_TIME), { BackgroundTransparency = 1 }):Play()
	end

	task.wait(SETTINGS.FADE_TIME + 0.05)

	-- 销毁加载界面：同时解除 ReplicatedFirst 对游戏加载的阻塞
	loadingGui:Destroy()
	print(string.format("BidBlox: Loading screen finished (%s) in %.2fs", tostring(reason), os.clock() - startedAt))
end

-- ===== 主流程 =====

fadeIn()

-- 基线爬升：真实加载完成前缓慢推进到 75%，避免"卡住"的观感
task.spawn(function()
	local fake = 0
	local phases = { TEXT.PHASE_ROOMS, TEXT.PHASE_BIDDERS, TEXT.PHASE_ASSETS }
	while not finished and fake < 0.75 do
		task.wait(0.22)
		fake = math.min(0.75, fake + 0.045)
		local phaseIndex = math.min(#phases, math.floor(fake / 0.25) + 1)
		setProgress(fake, phases[phaseIndex])
	end
end)

-- 可跳过（纯表现层，不影响任何权威状态）
skipButton.MouseButton1Click:Connect(function()
	if os.clock() - startedAt >= SETTINGS.SKIP_AFTER then
		task.spawn(finish, "Skipped")
	end
end)

-- 超时保护
task.delay(SETTINGS.MAX_DISPLAY_TIME, function()
	if not finished then
		warn("BidBlox: Loading timeout reached, entering main UI")
		task.spawn(finish, "Timeout")
	end
end)

-- 预加载资源：后续新增图片 / 音效在这里登记 rbxassetid
local preloadAssets = {}

local success, err = pcall(function()
	ContentProvider:PreloadAsync(preloadAssets)
end)
if not success then
	warn(string.format("BidBlox: PreloadAsync failed - %s", tostring(err)))
end

-- 保证最短展示时间，让品牌动画播完
local elapsed = os.clock() - startedAt
task.wait(math.max(SETTINGS.MIN_DISPLAY_TIME - elapsed, 0.2))

setProgress(1, TEXT.PHASE_READY)
finish("AssetsReady")

if Players.LocalPlayer == nil then
	Players:GetPlayers()
end

print("BidBlox: ReplicatedFirst loading phase complete")
