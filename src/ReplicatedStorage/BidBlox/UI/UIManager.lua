--[[
	UIManager
	客户端页面管理器（V2）。

	职责：
	  * 注册 / 切换页面（串行队列，最后一次请求获胜）
	  * HUD 统一刷新：玩家名 / 等级 / XP 条 / 幸运 / 金币 / 物品栏占用
	  * 数据加载遮罩（等玩家数据就绪再进主界面）
	  * Toast 提示
	  * 窗口尺寸变化时通知页面重排（移动端横竖屏切换）
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local SoundManager = require(BidBlox:WaitForChild("Util"):WaitForChild("SoundManager"))

local UIManager = {}

--[[ 页面过渡：切换时先用黑色遮罩压暗，遮罩下完成内容替换，再揭示新页面。
     新页面同时做一次轻微放大（0.965 → 1），避免"瞬间换页"的生硬感。 ]]
local TRANSITION = {
	COVER = 0.45,
	IN_TIME = 0.12,
	OUT_TIME = 0.18,
	SCALE_FROM = 0.965,
}

local function pageScale(frame)
	local scale = frame:FindFirstChild("PageScale")
	if scale == nil then
		scale = Instance.new("UIScale")
		scale.Name = "PageScale"
		scale.Parent = frame
	end
	return scale
end

UIManager.screenGui = nil
UIManager.pages = {}
UIManager.currentPageName = nil
UIManager.pendingPageName = nil
UIManager.switching = false
UIManager.toastQueue = {}
UIManager.toastBusy = false
UIManager.connections = {}
UIManager.avatarLoaded = false
UIManager.dataReady = false
local wiredInventoryButtons = setmetatable({}, { __mode = "k" })

function UIManager.init(screenGui)
	assert(screenGui, "UIManager.init requires a ScreenGui")
	UIManager.screenGui = screenGui
	UIManager.pagesFolder = screenGui:FindFirstChild("Pages")
	UIManager.toast = screenGui:FindFirstChild("Toast")
	UIManager.dataOverlay = screenGui:FindFirstChild("DataOverlay")

	-- 结构自检：缺失时立刻报出，不要静默挂死
	if UIManager.pagesFolder == nil then
		error("BidBlox: UIManager.init - ScreenGui has no Pages folder")
	end
	if UIManager.toast == nil then
		error("BidBlox: UIManager.init - ScreenGui has no Toast frame")
	end
	local toastLabel = UIManager.toast:FindFirstChild("ToastLabel")
	if toastLabel == nil then
		error("BidBlox: UIManager.init - Toast frame has no ToastLabel child")
	end
	UIManager.toastLabel = toastLabel

	table.insert(UIManager.connections, PlayerState.subscribe("localPlayer", function()
		UIManager.refreshHud()
	end))

	-- 屏幕尺寸变化 → 通知当前页面重排（横竖屏切换）
	local camera = workspace.CurrentCamera
	if camera then
		local lastViewport = camera.ViewportSize
		table.insert(UIManager.connections, camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			local size = camera.ViewportSize
			if math.abs(size.X - lastViewport.X) < 40 and math.abs(size.Y - lastViewport.Y) < 40 then
				return
			end
			lastViewport = size
			UIManager.onViewportChanged(size)
		end))
	end

	UIManager.loadAvatar()
	return UIManager
end

--[[ 视口变化：交给当前页面控制器自行重排（若它实现了 onViewportChanged） ]]
function UIManager.onViewportChanged(size)
	local entry = UIManager.currentPageName and UIManager.pages[UIManager.currentPageName] or nil
	if entry and entry.controller and type(entry.controller.onViewportChanged) == "function" then
		task.spawn(entry.controller.onViewportChanged, size, entry.frame, entry.elements)
	end
end

--[[ 头像（Bacon Hair 角色头像或玩家缩略图）]]
function UIManager.loadAvatar()
	if UIManager.avatarLoaded then return end
	UIManager.avatarLoaded = true

	task.spawn(function()
		local localPlayer = Players.LocalPlayer
		if localPlayer == nil then return end
		local ok, url = pcall(function()
			return Players:GetUserThumbnailAsync(localPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		end)
		if ok and type(url) == "string" then
			for _, entry in pairs(UIManager.pages) do
				local avatar = entry.elements and entry.elements.avatar
				if avatar and avatar:IsA("ImageLabel") then
					avatar.Image = url
				end
			end
		end
	end)
end

function UIManager.registerPage(pageName, controller, elements)
	local frame = UIManager.pagesFolder:WaitForChild(pageName, 5)
	if frame == nil then
		warn(string.format("BidBlox: UIManager cannot find page [%s]", pageName))
		return nil
	end
	UIManager.pages[pageName] = { frame = frame, controller = controller, elements = elements or {} }
	if controller and type(controller.onRegistered) == "function" then
		controller.onRegistered(frame, elements or {})
	end
	local slotsButton = elements and elements.slotsButton
	if slotsButton and not wiredInventoryButtons[slotsButton] then
		wiredInventoryButtons[slotsButton] = true
		slotsButton.MouseButton1Click:Connect(function()
			PlayerState.requestView("Inventory")
		end)
	end
	UIManager.refreshHud()
	return frame
end

--[[ 统一刷新所有页面 HUD ]]
function UIManager.refreshHud()
	local state = PlayerState.localPlayer
	local inventory = state.inventory

	for _, entry in pairs(UIManager.pages) do
		local elements = entry.elements
		if elements then
			if elements.playerName then
				elements.playerName.Text = (state.name ~= "" and state.name) or "Player"
			end
			if elements.levelLabel then
				elements.levelLabel.Text = Loc.get("HUD_LEVEL", { tostring(state.level or 1) })
			end
			if elements.xpFill then
				elements.xpFill.Size = UDim2.fromScale(math.clamp(tonumber(state.xpPercent) or 0, 0, 1), 1)
			end
			if elements.luckLabel then
				elements.luckLabel.Text = Loc.get("HUD_LUCK", { tostring(state.luck or 0) })
			end
			if elements.coinsLabel then
				elements.coinsLabel.Text = Util.commaFormat(state.coins or 0)
			end
			if elements.slotsButton then
				elements.slotsButton.Text = Loc.get("HUD_SLOTS", {
					tostring(inventory and inventory.usedSlots or 0),
					tostring(inventory and inventory.maxSlots or Config.Inventory.BASE_SLOTS),
				})
			end
			if elements.inventoryButton and elements.inventoryButton ~= elements.slotsButton then
				elements.inventoryButton.Text = Loc.get("HUD_SLOTS", {
					tostring(inventory and inventory.usedSlots or 0),
					tostring(inventory and inventory.maxSlots or Config.Inventory.BASE_SLOTS),
				})
			end
		end
	end
end

-- ===== 数据加载遮罩 =====

function UIManager.setDataReady(ready)
	UIManager.dataReady = ready == true
	if UIManager.dataOverlay then
		UIManager.dataOverlay.Visible = not UIManager.dataReady
	end
end

function UIManager.isDataReady()
	return UIManager.dataReady
end

-- ===== 页面切换 =====

--[[ 全屏黑色遮罩：只在页面切换的瞬间出现，用来掩盖内容替换 ]]
function UIManager.ensureTransition()
	local existing = UIManager.transition
	if existing and existing.Parent then
		return existing
	end
	local layer = Instance.new("Frame")
	layer.Name = "Transition"
	layer.Size = UDim2.fromScale(1, 1)
	layer.Position = UDim2.fromScale(0, 0)
	layer.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	layer.BackgroundTransparency = 1
	layer.BorderSizePixel = 0
	layer.Visible = false
	layer.ZIndex = 500
	layer.Parent = UIManager.screenGui
	UIManager.transition = layer
	return layer
end

--[[ 新页面入场：轻微放大到 1，配合遮罩淡出形成"浮起"感 ]]
function UIManager.playPageEnter(frame)
	local scale = pageScale(frame)
	scale.Scale = TRANSITION.SCALE_FROM
	Util.tween(scale, { Scale = 1 }, TRANSITION.OUT_TIME + 0.06)
end

function UIManager.showPage(pageName)
	if UIManager.pages[pageName] == nil then
		warn(string.format("BidBlox: UIManager.showPage unknown page [%s]", tostring(pageName)))
		return false
	end
	UIManager.pendingPageName = pageName
	if not UIManager.switching then
		task.spawn(UIManager.processPageQueue)
	end
	return true
end

function UIManager.processPageQueue()
	UIManager.switching = true
	while UIManager.pendingPageName ~= nil do
		local target = UIManager.pendingPageName
		UIManager.pendingPageName = nil

		if target == UIManager.currentPageName then
			local current = UIManager.pages[target]
			if current and not current.frame.Visible then
				current.frame.Visible = true
				current.frame.BackgroundTransparency = 0
			end
			for otherName, other in pairs(UIManager.pages) do
				if otherName ~= target and other.frame.Visible then
					other.frame.Visible = false
					other.frame.BackgroundTransparency = 0
				end
			end
		else
			local previous = UIManager.currentPageName and UIManager.pages[UIManager.currentPageName] or nil
			UIManager.currentPageName = target

			local layer = UIManager.ensureTransition()

			-- 先压暗：内容替换发生在遮罩下，避免旧页面残留或硬切
			layer.Visible = true
			Util.tween(layer, { BackgroundTransparency = TRANSITION.COVER }, TRANSITION.IN_TIME)
			task.wait(TRANSITION.IN_TIME)

			if previous then
				SoundManager.play("PanelClose", 0.75)
				if previous.controller and type(previous.controller.onHide) == "function" then
					pcall(previous.controller.onHide, previous.frame, previous.elements)
				end
				previous.frame.Visible = false
				previous.frame.BackgroundTransparency = 0
			end

			-- 兜底：任何页面都不允许与目标页同时可见
			for otherName, other in pairs(UIManager.pages) do
				if otherName ~= target and other.frame.Visible then
					other.frame.Visible = false
					other.frame.BackgroundTransparency = 0
				end
			end

			local entry = UIManager.pages[target]
			entry.frame.Visible = true
			entry.frame.BackgroundTransparency = 0
			SoundManager.play("PanelOpen", 0.75)
			if entry.controller and type(entry.controller.onShow) == "function" then
				local showOk, showErr = pcall(entry.controller.onShow, entry.frame, entry.elements)
				if not showOk then warn("BidBlox: page onShow failed -", showErr) end
			end
			UIManager.playPageEnter(entry.frame)

			UIManager.refreshHud()

			-- 再揭示新页面
			Util.tween(layer, { BackgroundTransparency = 1 }, TRANSITION.OUT_TIME)
			task.wait(TRANSITION.OUT_TIME)
			layer.Visible = false
		end
	end
	UIManager.switching = false
end

function UIManager.getCurrentPage()
	return UIManager.currentPageName
end

-- ===== Toast =====

function UIManager.showToast(text, duration)
	if type(text) ~= "string" or text == "" then return end
	table.insert(UIManager.toastQueue, { text = text, duration = duration or 2.2 })
	if not UIManager.toastBusy then
		task.spawn(UIManager.processToastQueue)
	end
end

function UIManager.processToastQueue()
	UIManager.toastBusy = true
	local layout = nil
	while #UIManager.toastQueue > 0 do
		local item = table.remove(UIManager.toastQueue, 1)
		UIManager.toastLabel.Text = item.text

		-- 顶部居中，避开 HUD
		UIManager.toast.Position = UDim2.fromScale(0.5, 0.13)
		UIManager.toast.Visible = true

		Util.tween(UIManager.toast, {
			BackgroundTransparency = 0.02,
			Position = UDim2.fromScale(0.5, 0.155),
		}, 0.25)
		Util.tween(UIManager.toastLabel, { TextTransparency = 0 }, 0.25)

		task.wait(item.duration)

		Util.tween(UIManager.toast, {
			BackgroundTransparency = 1,
			Position = UDim2.fromScale(0.5, 0.13),
		}, 0.25)
		Util.tween(UIManager.toastLabel, { TextTransparency = 1 }, 0.25)
		task.wait(0.3)
	end
	UIManager.toast.Visible = false
	UIManager.toastBusy = false
end

-- ===== Hint（顶部细条提示，替代弹窗式 Toast；需求 #3 + Q25）=====
-- 设计要点：
--   * 不做队列，新提示直接顶掉旧的，避免积压
--   * 复用已存在的 HintBar（UIManager 可能被不同路径 require 成多个实例）
--   * 用 Attribute 存 token，避免多实例各自持有状态导致互相误关

local hintFrame, hintLabel, hintStroke

local function ensureHint()
	local gui = UIManager.screenGui
	if gui == nil then return end
	local existing = gui:FindFirstChild("HintBar")
	if existing ~= nil then
		hintFrame = existing
		hintLabel = existing:FindFirstChild("HintLabel")
		hintStroke = existing:FindFirstChildOfClass("UIStroke")
		return
	end
	hintFrame = Instance.new("Frame")
	hintFrame.Name = "HintBar"
	hintFrame.AnchorPoint = Vector2.new(0.5, 0)
	hintFrame.Position = UDim2.fromScale(0.5, 0.026)
	hintFrame.Size = UDim2.new(0.54, 0, 0, 32)
	hintFrame.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
	hintFrame.BackgroundTransparency = 1
	hintFrame.BorderSizePixel = 0
	hintFrame.ZIndex = 400
	hintFrame.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = hintFrame
	hintStroke = Instance.new("UIStroke")
	hintStroke.Thickness = 1
	hintStroke.Color = Color3.fromRGB(52, 58, 74)
	hintStroke.Transparency = 1
	hintStroke.Parent = hintFrame
	hintLabel = Instance.new("TextLabel")
	hintLabel.Name = "HintLabel"
	hintLabel.BackgroundTransparency = 1
	hintLabel.Size = UDim2.fromScale(1, 1)
	hintLabel.Font = Enum.Font.GothamMedium
	hintLabel.TextSize = 14
	hintLabel.TextColor3 = Color3.fromRGB(226, 231, 240)
	hintLabel.TextTransparency = 1
	hintLabel.Text = ""
	hintLabel.ZIndex = 401
	hintLabel.Parent = hintFrame
	hintFrame.Parent = gui
end

function UIManager.showHint(text, duration)
	if type(text) ~= "string" or text == "" then return end
	ensureHint()
	if hintFrame == nil or hintLabel == nil then return end
	local token = (hintFrame:GetAttribute("Token") or 0) + 1
	hintFrame:SetAttribute("Token", token)
	hintFrame.Visible = true
	hintLabel.Text = text
	Util.tween(hintFrame, { BackgroundTransparency = 0.02 }, 0.18)
	if hintStroke then Util.tween(hintStroke, { Transparency = 0.35 }, 0.18) end
	Util.tween(hintLabel, { TextTransparency = 0 }, 0.18)
	task.delay(duration or 1.8, function()
		if hintFrame == nil or hintFrame.Parent == nil then return end
		if hintFrame:GetAttribute("Token") ~= token then return end
		Util.tween(hintFrame, { BackgroundTransparency = 1 }, 0.25)
		if hintStroke then Util.tween(hintStroke, { Transparency = 1 }, 0.25) end
		Util.tween(hintLabel, { TextTransparency = 1 }, 0.25)
		task.delay(0.32, function()
			if hintFrame == nil or hintFrame.Parent == nil then return end
			if hintFrame:GetAttribute("Token") ~= token then return end
			hintFrame.Visible = false
		end)
	end)
end

function UIManager.setVisible(visible)
	if UIManager.screenGui then
		UIManager.screenGui.Enabled = visible
	end
end

function UIManager.destroy()
	for _, connection in ipairs(UIManager.connections) do
		if connection and connection.Disconnect then
			connection:Disconnect()
		end
	end
	UIManager.connections = {}
end

return UIManager
