local TweenService = game:GetService("TweenService")
-- UIBuilder V4（重建版）
-- 原则：
--   1) 卡片内部全部用 Cursor 槽位推进（nextY/nextX），尺寸之和 <= 1 即不会重叠
--   2) 关键元素用 UDim2.fromScale；硬币等需要正圆的允许少量 Offset
--   3) 只用单行注释，绝不用块注释（上一版块注释失衡吞掉过代码）
--   4) 每次只做追加（m.Source = m.Source .. part），不做字符串切割

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local UITheme = require(BidBlox:WaitForChild("Util"):WaitForChild("UITheme"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))
local ConfigAssets = require(BidBlox:WaitForChild("ConfigAssets"))

local RunService = game:GetService("RunService")
local UIBuilder = {}

local ItemViewport = require(script.Parent.ItemViewport)
local C = Config.UI.COLORS

-- ================= Cursor =================
local Cursor = {}
Cursor.__index = Cursor

function Cursor.new(x, y)
	return setmetatable({ x = x or 0, y = y or 0, ox = x or 0 }, Cursor)
end

function Cursor:nextY(height, gap)
	local y = self.y
	self.y = self.y + height + (gap or 0)
	return y
end

function Cursor:nextX(width, gap)
	local x = self.x
	self.x = self.x + width + (gap or 0)
	return x
end

function Cursor:resetX(x)
	self.x = x or 0
end

UIBuilder.Cursor = Cursor

-- ================= 图标磁贴 =================
--[[ 统一的模块/功能图标底座：渐变底 + 细描边 + Fit 图标 ]]
function UIBuilder.iconTile(parent, image, props)
	props = props or {}
	local z = props.zIndex or 4
	local tile = UITheme.frame({
		name = props.name or "IconTile",
		color = props.color or C.SurfaceHi,
		size = props.size or UDim2.fromOffset(56, 56),
		position = props.position or UDim2.fromScale(0, 0),
		anchorPoint = props.anchorPoint,
		cornerRadius = props.cornerRadius or UDim.new(0, 14),
		stroke = true,
		strokeColor = props.strokeColor or C.Outline,
		strokeThickness = 1,
		zIndex = z,
	})
	tile.Parent = parent
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(44, 52, 74)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 20, 30)),
	})
	gradient.Rotation = 90
	gradient.Parent = tile
	local img = Instance.new("ImageLabel")
	img.Name = "Glyph"
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.Image = image or ""
	img.ImageColor3 = props.imageColor or Color3.fromRGB(255, 255, 255)
	img.ScaleType = Enum.ScaleType.Fit
	img.Size = props.imageSize or UDim2.fromScale(0.72, 0.72)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.ZIndex = z + 1
	img.Parent = tile

	-- 新 UI 图标同样做旧素材回退，避免资产投递延迟时出现空底座
	local fallback = props.fallback
	if fallback == nil then
		if image == ConfigAssets.UI.Coin then fallback = ConfigAssets.MENU.Redeem
		elseif image == ConfigAssets.UI.Garage then fallback = ConfigAssets.MENU.Play
		elseif image == ConfigAssets.UI.Gavel then fallback = ConfigAssets.MENU.Trade
		elseif image == ConfigAssets.UI.Crate then fallback = ConfigAssets.MENU.Inventory
		elseif image == ConfigAssets.UI.Trophy then fallback = ConfigAssets.MENU.Redeem
		end
	end
	if fallback and fallback ~= image then
		task.spawn(function()
			local deadline = os.clock() + 6
			while os.clock() < deadline do
				if img.Image ~= image then return end
				if img.IsLoaded then return end
				task.wait(0.25)
			end
			if img.Image == image and not img.IsLoaded then
				img.Image = fallback
			end
		end)
	end
	return tile, img
end

-- ================= 响应式 =================
function UIBuilder.getLayout()
	local camera = workspace.CurrentCamera
	local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
	if viewport.X <= 1 or viewport.Y <= 1 then
		viewport = Vector2.new(1280, 720)
	end
	local aspect = viewport.X / math.max(1, viewport.Y)
	local isPortrait = aspect < Config.UI.MOBILE_ASPECT_THRESHOLD
	return {
		viewport = viewport,
		aspect = aspect,
		isPortrait = isPortrait,
		isSmall = viewport.X < 900,
		margin = 0.022,
		hudHeight = isPortrait and 0.105 or 0.092,
	}
end

function UIBuilder.qualityColor(quality)
	return Quality.color(quality)
end
UIBuilder.rarityColor = UIBuilder.qualityColor

function UIBuilder.themeColor(theme)
	if theme == "gold" then return C.Gold end
	if theme == "silver" then return C.Silver end
	return C.Bronze
end

-- ================= 基础部件 =================
--[[ 九宫格底板缓存：避免每张卡都 require 一次 ]]
local nineSliceCache = nil

local function nineSliceImage(key)
	if nineSliceCache == nil then
		nineSliceCache = false
		local assetsModule = ReplicatedStorage:FindFirstChild("BidBlox")
			and ReplicatedStorage.BidBlox:FindFirstChild("ConfigAssets")
		if assetsModule then
			local ok, mod = pcall(require, assetsModule)
			if ok and mod then nineSliceCache = mod end
		end
	end
	if nineSliceCache and nineSliceCache.NINE_SLICE then
		return nineSliceCache.NINE_SLICE[key]
	end
	return nil
end

--[[ 给任意 Frame 贴一张九宫格底板（不改变布局，只换皮）]]
function UIBuilder.applyNineSlice(frame, key, sliceCenter)
	local image = nineSliceImage(key or "card")
	if image == nil then return nil end

	frame.BackgroundTransparency = 1

	local bg = Instance.new("ImageLabel")
	bg.Name = "NineSlice"
	bg.BackgroundTransparency = 1
	bg.BorderSizePixel = 0
	bg.Size = UDim2.fromScale(1, 1)
	bg.Position = UDim2.fromScale(0, 0)
	bg.Image = image
	bg.ScaleType = Enum.ScaleType.Slice
	bg.SliceCenter = sliceCenter or Rect.new(24, 24, 72, 72)
	bg.ZIndex = frame.ZIndex
	bg.Parent = frame
	return bg
end

function UIBuilder.card(props)
	local card = UITheme.frame({
		name = props.name or "Card",
		color = props.color or C.Surface,
		size = props.size or UDim2.fromScale(1, 1),
		position = props.position or UDim2.fromScale(0, 0),
		anchorPoint = props.anchorPoint,
		-- 有九宫格底板时不再需要程序化描边；只有显式指定 strokeColor 才保留强调描边
		stroke = (props.strokeColor ~= nil),
		strokeColor = props.strokeColor or C.Outline,
		zIndex = props.zIndex or 3,
		transparency = props.transparency,
	})
	UIBuilder.applyNineSlice(card, props.nineSlice or "card")
	card.Parent = props.parent

	if props.accent then
		local bar = UITheme.frame({
			name = "Accent", color = props.accent,
			size = UDim2.new(0, 4, 0.84, 0),
			position = UDim2.new(0, 0, 0.08, 0),
			corner = false, zIndex = (props.zIndex or 3) + 1,
		})
		bar.Parent = card
	end
	return card
end

function UIBuilder.pill(parent, props)
	local frame = UITheme.frame({
		name = props.name or "Pill",
		color = props.color or C.SurfaceHi,
		size = props.size or UDim2.fromScale(0.2, 0.06),
		position = props.position or UDim2.fromScale(0, 0),
		anchorPoint = props.anchorPoint,
		cornerRadius = UDim.new(1, 0),
		zIndex = props.zIndex or 4,
	})
	frame.Parent = parent

	local label = UITheme.label({
		name = "Text", text = props.text or "",
		color = props.textColor or C.Text,
		size = UDim2.fromScale(0.84, 0.74),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		maxTextSize = 16,
		zIndex = (props.zIndex or 4) + 1,
	})
	label.Parent = frame
	return frame, label
end

function UIBuilder.coinBadge(parent, props)
	local band = UITheme.frame({
		name = props.name or "Coins",
		color = C.SurfaceHi,
		size = props.size or UDim2.fromScale(0.2, 0.6),
		position = props.position or UDim2.fromScale(0, 0.2),
		anchorPoint = props.anchorPoint,
		cornerRadius = UDim.new(1, 0),
		zIndex = props.zIndex or 11,
	})
	band.Parent = parent

	local coin = Instance.new("ImageLabel")
	coin.Name = "CoinIcon"
	coin.BackgroundTransparency = 1
	coin.BorderSizePixel = 0
	coin.Image = ConfigAssets.UI.Coin or ""
	coin.ScaleType = Enum.ScaleType.Fit
	coin.Size = UDim2.fromOffset(26, 26)
	coin.Position = UDim2.new(0, 8, 0.5, 0)
	coin.AnchorPoint = Vector2.new(0, 0.5)
	coin.ZIndex = (props.zIndex or 11) + 1
	coin.Parent = band

	-- 数字区独占硬币右侧，右边界留足，避免被其它元素压住
	local amount = UITheme.label({
		name = "Amount", text = "0", color = C.Accent,
		size = UDim2.new(1, -46, 0.64, 0),
		position = UDim2.new(0, 38, 0.5, 0),
		anchorPoint = Vector2.new(0, 0.5),
		xAlign = Enum.TextXAlignment.Left,
		maxTextSize = 22,
		zIndex = (props.zIndex or 11) + 1,
	})
	amount.Parent = band
	return band, amount
end

function UIBuilder.scrollList(parent, props)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = props.name or "Scroll"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Size = props.size or UDim2.fromScale(0.96, 0.6)
	scroll.Position = props.position or UDim2.fromScale(0.5, 0.5)
	scroll.AnchorPoint = props.anchorPoint or Vector2.new(0.5, 0.5)
	scroll.ZIndex = props.zIndex or 2
	scroll.ScrollBarThickness = 4
	scroll.ScrollBarImageColor3 = C.Outline
	scroll.CanvasSize = UDim2.fromScale(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = scroll

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.PaddingLeft = UDim.new(0, 2)
	pad.PaddingRight = UDim.new(0, 4)
	pad.Parent = scroll

	return scroll
end

function UIBuilder.gridList(parent, props)
	local scroll = UIBuilder.scrollList(parent, props)
	local layout = scroll:FindFirstChildOfClass("UIListLayout")
	if layout then layout:Destroy() end

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = props.cellSize or UDim2.fromScale(0.48, 0.26)
	grid.CellPadding = props.cellPadding or UDim2.fromScale(0.02, 0.02)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.FillDirectionMaxCells = props.columns or 2
	grid.Parent = scroll

	--[[
		自适应格子：格子宽 = (容器宽 - 左右内边距 - 间隙) / 列数。
		容器宽是 Scale，而格子宽要像素精度才不会右侧留一条空带，
		所以按 AbsoluteSize 反算成 Offset，窗口缩放时重算。
	]]
	if props.adaptive then
		local columns = math.max(1, props.columns or 2)
		local aspect = props.aspect or 1
		local gap = props.gapPx or 6
		local paddingX = 2 + 4 -- 与 scrollList 的 UIPadding 左右值保持一致

		local function applyCellSize()
			local width = scroll.AbsoluteSize.X - paddingX - gap * (columns - 1)
			if width <= 0 then return end
			local cell = math.max(24, math.floor(width / columns))
			-- 高度封顶：格子宽约 280 px 时若按 aspect 算会到 300+，一屏只放得下 2 行
			grid.CellSize = UDim2.fromOffset(cell, math.min(math.floor(cell * aspect), props.maxCellHeight or 196))
			grid.CellPadding = UDim2.fromOffset(gap, gap)
		end

		applyCellSize()
		scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyCellSize)
	end

	return scroll
end

-- ================= HUD =================
function UIBuilder.buildHud(parent, layout)
	layout = layout or UIBuilder.getLayout()

	local bar = UITheme.frame({
		name = "Hud", color = C.Surface,
		size = UDim2.fromScale(0.956, layout.hudHeight),
		position = UDim2.fromScale(0.5, layout.margin),
		anchorPoint = Vector2.new(0.5, 0),
		transparency = 0.02, stroke = true, strokeColor = C.Outline,
		zIndex = 10,
	})
	bar.Parent = parent

	local avatar = Instance.new("ImageLabel")
	avatar.Name = "Avatar"
	avatar.BackgroundColor3 = C.SurfaceHi
	avatar.BorderSizePixel = 0
	avatar.Size = UDim2.new(0, 34, 0, 34)
	avatar.Position = UDim2.new(0.010, 0, 0.5, 0)
	avatar.AnchorPoint = Vector2.new(0, 0.5)
	avatar.ZIndex = 11
	avatar.Parent = bar
	local avatarCorner = Instance.new("UICorner")
	avatarCorner.CornerRadius = UDim.new(1, 0)
	avatarCorner.Parent = avatar

	local identity = UITheme.frame({
		name = "Identity", color = C.Surface,
		-- #19：x 用 offset 贴在头像右侧（34px + 4px 间距），不再压到头像上
		size = UDim2.new(0.290, -44, 0.92, 0),
		position = UDim2.new(0.010, 38, 0.5, 0),
		anchorPoint = Vector2.new(0, 0.5),
		corner = false, zIndex = 11,
	})
	identity.Parent = bar

	local idCursor = Cursor.new(0.02, 0.03)
	local nameY = idCursor:nextY(0.28, 0.02)
	local playerName = UITheme.label({
		name = "PlayerName", text = Loc.get("HUD_PLAYER"), color = C.Text,
		size = UDim2.new(0.98, 0, 0.28, 0),
		position = UDim2.new(idCursor.ox, 0, nameY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 12,
	})
	playerName.Parent = identity

	local rowY = idCursor:nextY(0.26, 0.02)
	local levelLabel = UITheme.label({
		name = "LevelLabel", text = Loc.get("HUD_LEVEL", { "1" }), color = C.Accent,
		size = UDim2.new(0.28, 0, 0.26, 0),
		position = UDim2.new(idCursor.ox, 0, rowY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 12,
	})
	levelLabel.Parent = identity

	local xpTrack = UITheme.frame({
		name = "XpTrack", color = C.SurfaceHi,
		size = UDim2.new(0.64, 0, 0.1, 0),
		position = UDim2.new(0.30, 0, rowY + 0.08, 0),
		cornerRadius = UDim.new(1, 0), zIndex = 12,
	})
	xpTrack.Parent = identity

	local xpFill = UITheme.frame({
		name = "XpFill", color = C.AccentAlt,
		size = UDim2.fromScale(0, 1),
		cornerRadius = UDim.new(1, 0), zIndex = 13,
	})
	xpFill.Parent = xpTrack

	local luckY = idCursor:nextY(0.24, 0)
	local luckLabel = UITheme.label({
		name = "LuckLabel", text = Loc.get("HUD_LUCK", { "2" }), color = C.Positive,
		size = UDim2.new(0.98, 0, 0.24, 0),
		position = UDim2.new(idCursor.ox, 0, luckY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 12,
	})
	luckLabel.Parent = identity

	local coinBand, coinAmount = UIBuilder.coinBadge(bar, {
		name = "Coins",
		size = UDim2.new(0.20, 0, 0.56, 0),
		position = UDim2.new(0.300, 0, 0.5, 0),
		anchorPoint = Vector2.new(0, 0.5), zIndex = 11,
	})

	local slotsButton = UITheme.button({
		name = "SlotsButton", text = Loc.get("HUD_SLOTS", { "0", "20" }),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.13, 0, 0.56, 0),
		position = UDim2.new(0.520, 0, 0.5, 0),
		anchorPoint = Vector2.new(0, 0.5), maxTextSize = 20, zIndex = 11,
	})
	slotsButton.Parent = bar

	local version = UITheme.label({
		name = "VersionLabel", text = string.format("v%s", Config.VERSION),
		color = C.TextDim,
		size = UDim2.new(0.145, 0, 0.4, 0),
		position = UDim2.new(0.988, 0, 0.5, 0),
		anchorPoint = Vector2.new(1, 0.5),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 14, zIndex = 11,
	})
	version.Parent = bar

	return bar, {
		avatar = avatar, playerName = playerName, levelLabel = levelLabel,
		xpFill = xpFill, luckLabel = luckLabel, coinsLabel = coinAmount,
		slotsButton = slotsButton, inventoryButton = slotsButton, versionLabel = version,
	}
end

local function mergeHud(elements, hudElements)
	elements.avatar = hudElements.avatar
	elements.playerName = hudElements.playerName
	elements.levelLabel = hudElements.levelLabel
	elements.xpFill = hudElements.xpFill
	elements.luckLabel = hudElements.luckLabel
	elements.coinsLabel = hudElements.coinsLabel
	elements.slotsButton = hudElements.slotsButton
	elements.inventoryButton = hudElements.slotsButton
	return elements
end
UIBuilder.mergeHud = mergeHud

-- 页面骨架：HUD + 标题 + 副标题 + 可选返回按钮
local function pageSkeleton(name, parent, opts)
	opts = opts or {}
	local layout = UIBuilder.getLayout()
	local page = UITheme.page(name, parent)
	local hud, hudElements = UIBuilder.buildHud(page, layout)

	local margin = layout.margin
	local cursor = Cursor.new(margin, layout.margin + layout.hudHeight + 0.014)

	if opts.title then
		local titleY = cursor:nextY(0.046, 0.004)
		local titleX = margin
		if opts.icon then
			UIBuilder.iconTile(page, opts.icon, {
				name = "PageIcon", size = UDim2.fromOffset(30, 30),
				position = UDim2.new(margin, 0, titleY, 0),
				strokeColor = opts.titleColor or C.Outline, zIndex = 3,
			})
			titleX = margin + 0.028
		end
		local title = UITheme.label({
			name = "Title", text = opts.title,
			color = opts.titleColor or C.Text,
			size = UDim2.new(0.6 - (opts.icon and 0.028 or 0), 0, 0.046, 0),
			position = UDim2.new(titleX, 0, titleY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 26, zIndex = 3,
		})
		title.Parent = page
	end

	if opts.subtitle then
		local subY = cursor:nextY(0.028, 0)
		local subtitle = UITheme.label({
			name = "Subtitle", text = opts.subtitle,
			color = C.TextMuted,
			size = UDim2.new(0.7, 0, 0.028, 0),
			position = UDim2.new(margin, 0, subY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 3,
		})
		subtitle.Parent = page
	end

	local elements = {}
	mergeHud(elements, hudElements)
	elements.hud = hud
	elements.layout = layout
	elements.page = page

	local contentTop = cursor.y + (opts.contentGap or 0.02)
	local contentBottom = 0.978

	if opts.backText then
		local backHeight = 0.055
		local backY = 0.972
		local backButton = UITheme.button({
			name = "BackButton", text = opts.backText,
			color = C.SurfaceHi, textColor = C.Text,
			size = UDim2.new(0.18, 0, backHeight, 0),
			position = UDim2.new(0.5, 0, backY, 0),
			anchorPoint = Vector2.new(0.5, 1),
			maxTextSize = 18, zIndex = 4,
		})
		backButton.Parent = page
		elements.backButton = backButton
		contentBottom = backY - backHeight - 0.014
	end

	--[[ 物品详情弹窗：与清点页共用 UIBuilder.createItemPopup（左侧 PopupPreview 为 3D 展示位预留） ]]
	if opts.withPopups then
	local itemPopup = UIBuilder.createItemPopup(page, { zIndex = 70 })
	elements.itemPopup = itemPopup
	itemPopup.action.Name = "PopupSellButton"
	-- 控制器沿用旧元素名，这里建别名，避免改动控制器
	local popupOverlay = itemPopup.overlay
	local popupCard = itemPopup.dialog
	local popupClose = itemPopup.close
	local popupPreview = itemPopup.preview
	local popupPreviewIcon = itemPopup.previewIcon
	local popupName = itemPopup.name
	local popupQualityIcon = itemPopup.qualityIcon
	local popupQuality = itemPopup.quality
	local popupIntegrity = itemPopup.integrity
	local popupSlots = itemPopup.slots
	local popupPaid = itemPopup.paid
	local popupWorth = itemPopup.worth
	local popupDesc = itemPopup.desc
	local popupSellButton = itemPopup.action
	local popupLockButton = itemPopup.lockAction
	--[[ 批量售卖独立面板 ]]
	local bulkOverlay = UITheme.frame({
		name = "BulkOverlay", color = Color3.fromRGB(0, 0, 0),
		size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0, 0),
		transparency = 0.5, corner = false, zIndex = 50,
	})
	bulkOverlay.Visible = false
	bulkOverlay.Parent = page
	bulkOverlay.Active = true
	-- 全屏挡板：确保面板内任何位置（含行间空隙、裁切区）都不会把点击漏给下层物品卡
	local bulkBlocker = Instance.new("TextButton")
	bulkBlocker.Name = "BulkBlocker"
	bulkBlocker.Text = ""
	bulkBlocker.AutoButtonColor = false
	bulkBlocker.BackgroundTransparency = 1
	bulkBlocker.BorderSizePixel = 0
	bulkBlocker.Size = UDim2.fromScale(1, 1)
	bulkBlocker.ZIndex = 50
	bulkBlocker.Parent = bulkOverlay
	local bulkCard = UIBuilder.card({
		name = "BulkCard", parent = bulkOverlay,
		size = UDim2.new(0.72, 0, 0.80, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5), accent = C.Positive, zIndex = 51,
	})
	bulkCard.Active = true
	local bulkTitle = UITheme.label({
		name = "BulkTitle", text = Loc.get("INV_BULK_TITLE"), color = C.Text,
		size = UDim2.new(0.5, 0, 0.07, 0),
		position = UDim2.new(0.05, 0, 0.05, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 24, zIndex = 52,
	})
	bulkTitle.Parent = bulkCard
	local bulkSummary = UITheme.label({
		name = "BulkSummary", text = "", color = C.TextMuted,
		size = UDim2.new(0.6, 0, 0.05, 0),
		position = UDim2.new(0.05, 0, 0.135, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 52,
	})
	bulkSummary.Parent = bulkCard
	local bulkScroll = UIBuilder.scrollList(bulkCard, {
		name = "BulkScroll",
		size = UDim2.new(0.90, 0, 0.56, 0),
		position = UDim2.new(0.5, 0, 0.21, 0),
		anchorPoint = Vector2.new(0.5, 0), zIndex = 52,
	})
	local bulkEmpty = UITheme.label({
		name = "BulkEmpty", text = Loc.get("INV_BULK_EMPTY"), color = C.TextMuted,
		size = UDim2.new(0.9, 0, 0.20, 0),
		position = UDim2.new(0.5, 0, 0.22, 0),
		anchorPoint = Vector2.new(0.5, 0), wrapped = true, maxTextSize = 17, zIndex = 53,
	})
	bulkEmpty.Parent = bulkCard
	bulkEmpty.Visible = false
	local bulkSelectAll = UITheme.button({
		name = "BulkSelectAll", text = Loc.get("INV_SELECT_ALL"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.24, 0, 0.08, 0),
		position = UDim2.new(0.05, 0, 0.87, 0), maxTextSize = 14, zIndex = 53,
	})
	bulkSelectAll.Parent = bulkCard
	local bulkClear = UITheme.button({
		name = "BulkClear", text = Loc.get("INV_CLEAR"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.16, 0, 0.08, 0),
		position = UDim2.new(0.31, 0, 0.87, 0), maxTextSize = 14, zIndex = 53,
	})
	bulkClear.Parent = bulkCard
	local bulkCancel = UITheme.button({
		name = "BulkCancel", text = Loc.get("INV_CONFIRM_NO"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.20, 0, 0.08, 0),
		position = UDim2.new(0.55, 0, 0.87, 0), maxTextSize = 14, zIndex = 53,
	})
	bulkCancel.Parent = bulkCard
	local bulkSell = UITheme.button({
		name = "BulkSell", text = Loc.get("INV_SELL_SELECTED", { "0" }),
		color = C.Positive, textColor = C.Background,
		size = UDim2.new(0.20, 0, 0.08, 0),
		position = UDim2.new(0.76, 0, 0.87, 0), maxTextSize = 14, zIndex = 53,
	})
	bulkSell.Parent = bulkCard
	elements.popupOverlay = popupOverlay
	elements.popupCard = popupCard
	elements.popupClose = popupClose
	elements.popupPreview = popupPreview
	elements.popupPreviewIcon = popupPreviewIcon
	elements.popupName = popupName
	elements.popupQualityIcon = popupQualityIcon
	elements.popupQuality = popupQuality
	elements.popupIntegrity = popupIntegrity
	elements.popupSlots = popupSlots
	elements.popupPaid = popupPaid
	elements.popupWorth = popupWorth
	elements.popupDesc = popupDesc
	elements.popupSellButton = popupSellButton
	elements.popupLockButton = popupLockButton
	-- 唯一的一个物品弹窗实例就建在这里：各页统一从 elements.itemPopup 取，不要再建第二个
	elements.bulkOverlay = bulkOverlay
	elements.bulkCard = bulkCard
	elements.bulkTitle = bulkTitle
	elements.bulkSummary = bulkSummary
	elements.bulkScroll = bulkScroll
	bulkScroll.Active = true
	elements.bulkEmpty = bulkEmpty
	elements.bulkSelectAll = bulkSelectAll
	elements.bulkClear = bulkClear
	elements.bulkCancel = bulkCancel
	elements.bulkSell = bulkSell
	end
	return page, elements, contentTop, contentBottom
end
UIBuilder.pageSkeleton = pageSkeleton

-- ================= 主菜单 =================
function UIBuilder.buildMenuPage(parent)
	local layout = UIBuilder.getLayout()
	local page = UITheme.page("MenuPage", parent)
	local hud, hudElements = UIBuilder.buildHud(page, layout)

	local margin = layout.margin
	local cursor = Cursor.new(margin, layout.margin + layout.hudHeight + 0.014)

	local titleY = cursor:nextY(0.052, 0.003)
	local title = UITheme.label({
		name = "Title", text = Loc.get("MENU_TITLE"), color = C.Accent,
		size = UDim2.new(0.5, 0, 0.052, 0),
		position = UDim2.new(margin, 0, titleY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 30, zIndex = 3,
	})
	title.Parent = page
	UIBuilder.iconTile(page, ConfigAssets.UI.Coin, {
		name = "BrandCoin", size = UDim2.fromOffset(36, 36),
		position = UDim2.new(0.90, 0, titleY, 0), anchorPoint = Vector2.new(0.5, 0),
		strokeColor = C.Accent, zIndex = 3,
	})

	local subY = cursor:nextY(0.03, 0)
	local subtitle = UITheme.label({
		name = "Subtitle", text = Loc.get("MENU_SUBTITLE"), color = C.TextMuted,
		size = UDim2.new(0.7, 0, 0.03, 0),
		position = UDim2.new(margin, 0, subY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 3,
	})
	subtitle.Parent = page

	local function menuCard(props)
		local card = UIBuilder.card({
			name = props.name, parent = props.parent or page, size = props.size,
			position = props.position, accent = props.accent, zIndex = 3,
		})
		local hit = Instance.new("TextButton")
		hit.Name = "Hit"
		hit.Text = ""
		hit.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.fromScale(1, 1)
		hit.ZIndex = 6
		hit.AutoButtonColor = false
		hit.Parent = card
		hit.MouseEnter:Connect(function()
			Util.tween(hit, { BackgroundTransparency = 0.94 }, 0.12)
		end)
		hit.MouseLeave:Connect(function()
			Util.tween(hit, { BackgroundTransparency = 1 }, 0.16)
		end)

		local textWidth = props.textWidth or (props.icon and 0.66 or 0.85)
		if props.icon then
			UIBuilder.iconTile(card, props.icon, {
				name = "ModuleIcon",
				size = UDim2.fromOffset(props.iconPx or 56, props.iconPx or 56),
				position = UDim2.new(props.iconX or 0.86, 0, props.iconY or 0.5, 0),
				anchorPoint = Vector2.new(0.5, 0.5),
				strokeColor = props.accent or C.Outline,
				zIndex = 4,
			})
		end

		local c = Cursor.new(0.065, props.titleY or 0.16)
		local tY = c:nextY(props.titleH or 0.26, 0.02)
		local titleLabel = UITheme.label({
			name = "CardTitle", text = props.title or "", color = C.Text,
			size = UDim2.new(textWidth, 0, props.titleH or 0.26, 0),
			position = UDim2.new(c.ox, 0, tY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = props.maxTextSize or 22, zIndex = 5,
		})
		titleLabel.Parent = card

		local dY = c:nextY(props.descH or 0.18, 0)
		local descLabel = UITheme.label({
			name = "CardDesc", text = props.desc or "",
			color = props.descColor or C.TextMuted,
			size = UDim2.new(textWidth, 0, props.descH or 0.18, 0),
			position = UDim2.new(c.ox, 0, dY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 5,
		})
		descLabel.Parent = card

		local hintLabel = nil
		if props.hint then
			hintLabel = UITheme.label({
				name = "CardHint", text = props.hint,
				color = props.hintColor or C.TextDim,
				size = UDim2.new(props.hintWidth or textWidth, 0, 0.10, 0),
				position = UDim2.new(c.ox, 0, 0.80, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 5,
			})
			hintLabel.Parent = card
		end

		return card, { card = card, hit = hit, titleLabel = titleLabel, descLabel = descLabel, hintLabel = hintLabel }
	end

	local cards = {}
	local top = cursor.y + 0.022

	if layout.isPortrait then
		local listTop = top + 0.30
		local scroll = UIBuilder.scrollList(page, {
			name = "MenuScroll", size = UDim2.new(0.956, 0, math.max(0.2, 0.96 - listTop), 0),
			position = UDim2.new(0.5, 0, listTop, 0), anchorPoint = Vector2.new(0.5, 0), zIndex = 2,
		})
		local defs = {
			{ id = "Play", title = Loc.get("MENU_PLAY"), desc = "", accent = C.Accent, icon = ConfigAssets.MENU.Play },
			{ id = "Inventory", title = Loc.get("MENU_INVENTORY"), desc = "", accent = C.AccentAlt, icon = ConfigAssets.MENU.Inventory },
			{ id = "Shop", title = Loc.get("MENU_SHOP"), desc = Loc.get("SHOP_SUBTITLE"), accent = C.Gold, icon = ConfigAssets.MENU.Shop },
			{ id = "Character", title = Loc.get("MENU_CHARACTER"), desc = Loc.get("MENU_SOON"), accent = C.Npc, soon = true, icon = ConfigAssets.MENU.Character },
			{ id = "Settings", title = Loc.get("MENU_SETTINGS"), desc = Loc.get("SETTINGS_SFX"), accent = C.Silver, icon = ConfigAssets.MENU.Settings },
			{ id = "Trade", title = Loc.get("MENU_TRADE"), desc = Loc.get("MENU_SOON"), accent = C.Bronze, soon = true, icon = ConfigAssets.MENU.Trade },
			{ id = "Redeem", title = Loc.get("MENU_REDEEM"), desc = Loc.get("REDEEM_EMPTY"), accent = C.Positive, soon = true, icon = ConfigAssets.MENU.Redeem },
		}
		for index, def in ipairs(defs) do
			local card, elements = menuCard({
				name = def.id .. "Card", title = def.title, desc = def.desc,
				accent = def.accent, descColor = def.soon and C.TextDim or C.TextMuted,
				size = UDim2.new(1, 0, 0.11, 0), position = UDim2.fromScale(0, 0),
				parent = scroll, icon = def.icon, iconPx = 52, iconX = 0.86, iconY = 0.5,
				textWidth = 0.66, titleY = 0.14, titleH = 0.3, descH = 0.2,
			})
			card.LayoutOrder = index
			cards[def.id] = elements
		end
	else
		local playCard, playElements = menuCard({
			name = "PlayCard", title = Loc.get("MENU_PLAY"),
			-- #29：不再写死 10，用 Config.Rooms.ROOM_COUNT（运行时 MenuPage 会用实时房间数覆盖）
			desc = Loc.get("MENU_PLAY_DESC", { tostring((Config.Rooms and Config.Rooms.ROOM_COUNT) or 10) }), accent = C.Accent,
			descColor = C.Text, size = UDim2.new(0.468, 0, 0.43, 0),
			position = UDim2.new(margin, 0, top, 0),
			icon = ConfigAssets.MENU.Play, iconPx = 116, iconX = 0.795, iconY = 0.50,
			textWidth = 0.56, hintWidth = 0.56,
			titleY = 0.20, titleH = 0.28, descH = 0.16, maxTextSize = 34,
			hint = Loc.get("MENU_PLAY_HINT"),
		})
		cards.Play = playElements

		-- 右侧主视觉由 ModuleIcon 承担，不再叠加 chevron

		local rightX = 0.512
		local rightW = 0.978 - rightX
		local rightGap = 0.014
		local rightH = 0.134

		local invCard, invElements = menuCard({
			name = "InventoryCard", title = Loc.get("MENU_INVENTORY"), desc = "",
			accent = C.AccentAlt, size = UDim2.new(rightW, 0, rightH, 0),
			position = UDim2.new(rightX, 0, top, 0),
			icon = ConfigAssets.MENU.Inventory, iconPx = 46, iconX = 0.86, iconY = 0.5,
			textWidth = 0.66, titleY = 0.14, titleH = 0.32, descH = 0.3,
		})
		cards.Inventory = invElements

		local shopCard, shopElements = menuCard({
			name = "ShopCard", title = Loc.get("MENU_SHOP"), desc = Loc.get("SHOP_SUBTITLE"),
			accent = C.Gold, size = UDim2.new(rightW, 0, rightH, 0),
			position = UDim2.new(rightX, 0, top + rightH + rightGap, 0),
			icon = ConfigAssets.MENU.Shop, iconPx = 46, iconX = 0.86, iconY = 0.5,
			textWidth = 0.66, titleY = 0.14, titleH = 0.32, descH = 0.3,
		})
		cards.Shop = shopElements

		local lbCard = UIBuilder.card({
			name = "LeaderboardCard", parent = page,
			size = UDim2.new(rightW, 0, rightH, 0),
			position = UDim2.new(rightX, 0, top + (rightH + rightGap) * 2, 0),
			accent = C.Silver, zIndex = 3,
		})
		UIBuilder.iconTile(lbCard, ConfigAssets.UI.Trophy, {
			name = "TrophyIcon", size = UDim2.fromOffset(44, 44),
			position = UDim2.new(0.87, 0, 0.5, 0), anchorPoint = Vector2.new(0.5, 0.5),
			strokeColor = C.Silver, zIndex = 4,
		})

		local lbTitle = UITheme.label({
			name = "CardTitle", text = Loc.get("MENU_LEADERBOARD"), color = C.Text,
			size = UDim2.new(0.60, 0, 0.26, 0),
			position = UDim2.new(0.06, 0, 0.10, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 4,
		})
		lbTitle.Parent = lbCard

		local lbRows = {}
		for index = 1, 3 do
			local row = UITheme.label({
				name = "Row" .. index, text = "", color = C.TextMuted,
				size = UDim2.new(0.60, 0, 0.18, 0),
				position = UDim2.new(0.06, 0, 0.36 + (index - 1) * 0.19, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
			})
			row.Parent = lbCard
			table.insert(lbRows, row)
		end
		cards.Leaderboard = { card = lbCard, titleLabel = lbTitle, rows = lbRows }

		local bottomY = top + 0.465
		local bottomW = 0.232
		local bottomGap = 0.012
		local bottomDefs = {
			{ id = "Character", title = Loc.get("MENU_CHARACTER"), desc = Loc.get("MENU_SOON"), accent = C.Npc, soon = true, icon = ConfigAssets.MENU.Character },
			{ id = "Settings", title = Loc.get("MENU_SETTINGS"), desc = Loc.get("SETTINGS_SFX"), accent = C.Silver, icon = ConfigAssets.MENU.Settings },
			{ id = "Trade", title = Loc.get("MENU_TRADE"), desc = Loc.get("MENU_SOON"), accent = C.Bronze, soon = true, icon = ConfigAssets.MENU.Trade },
			{ id = "Redeem", title = Loc.get("MENU_REDEEM"), desc = Loc.get("REDEEM_EMPTY"), accent = C.Positive, soon = true, icon = ConfigAssets.MENU.Redeem },
		}
		for index, def in ipairs(bottomDefs) do
			local card, elements = menuCard({
				name = def.id .. "Card", title = def.title, desc = def.desc,
				accent = def.accent, descColor = def.soon and C.TextDim or C.TextMuted,
				size = UDim2.new(bottomW, 0, 0.225, 0),
				position = UDim2.new(0.023 + (index - 1) * (bottomW + bottomGap), 0, bottomY, 0),
				icon = def.icon, iconPx = 50, iconX = 0.80, iconY = 0.46,
				textWidth = 0.64, titleY = 0.17, titleH = 0.3, descH = 0.26,
			})
			cards[def.id] = elements
		end
	end

	local elements = { hud = hud, cards = cards, layout = layout }
	return page, mergeHud(elements, hudElements)
end

-- ================= 房间卡 =================
function UIBuilder.createRoomCard(parent, layoutOrder)
	local card = UIBuilder.card({
		name = "RoomCard", parent = parent,
		size = UDim2.new(1, 0, 0.155, 0), accent = C.Bronze, zIndex = 3,
	})
	card.LayoutOrder = layoutOrder or 1
	local accent = card:FindFirstChild("Accent")

	local leftCursor = Cursor.new(0.048, 0.09)
	local nameY = leftCursor:nextY(0.28, 0.02)
	local roomName = UITheme.label({
		name = "RoomName", text = "Garage", color = C.Text,
		size = UDim2.new(0.30, 0, 0.28, 0),
		position = UDim2.new(leftCursor.ox, 0, nameY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 20, zIndex = 4,
	})
	roomName.Parent = card

	local tierRowY = leftCursor:nextY(0.22, 0.02)
	local tierPill, tierText = UIBuilder.pill(card, {
		name = "TierPill", text = Loc.get("ROOM_TIER_BADGE", { "1" }),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.082, 0, 0.2, 0),
		position = UDim2.new(leftCursor.ox, 0, tierRowY, 0), zIndex = 4,
	})

	-- 需求 #4：仓库格数隐藏（房间卡其余信息保留）
	tierPill.Visible = false

	local feeText = UITheme.label({
		name = "FeeText", text = Loc.get("ROOMS_FREE"), color = C.Positive,
		size = UDim2.new(0.19, 0, 0.22, 0),
		position = UDim2.new(leftCursor.ox, 0, tierRowY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 4,
	})
	feeText.Parent = card

	local itemsY = leftCursor:nextY(0.2, 0)
	local itemsText = UITheme.label({
		name = "ItemsText", text = "", color = C.TextMuted,
		size = UDim2.new(0.32, 0, 0.2, 0),
		position = UDim2.new(leftCursor.ox, 0, itemsY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	itemsText.Parent = card

	local midCursor = Cursor.new(0.385, 0.15)
	local startY = midCursor:nextY(0.26, 0.04)
	local startText = UITheme.label({
		name = "StartText", text = "", color = C.Accent,
		size = UDim2.new(0.23, 0, 0.26, 0),
		position = UDim2.new(midCursor.ox, 0, startY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 4,
	})
	-- 需求 #2：起拍价不展示，避免玩家凭起拍价挑房
	startText.Visible = false
	startText.Parent = card

	local npcText = UITheme.label({
		name = "NpcText", text = "", color = C.Npc,
		-- #19：以 TierIcon 的 x(0.345) 为锚 + 38px 偏移，避免 30px 图标压住文字
		size = UDim2.new(0.2, 0, 0.22, 0),
		position = UDim2.new(0.345, 38, 0, startY),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	npcText.Parent = card

	local closesY = midCursor:nextY(0.22, 0)
	local closesText = UITheme.label({
		name = "ClosesText", text = "", color = C.Warning,
		size = UDim2.new(0.30, 0, 0.22, 0),
		position = UDim2.new(0.345, 38, 0, closesY),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	closesText.Parent = card

	local tierIconTile, tierIcon = UIBuilder.iconTile(card, ConfigAssets.UI.Garage, {
		name = "TierIcon", size = UDim2.fromOffset(30, 30),
		position = UDim2.new(0.345, 0, 0.5, 0), anchorPoint = Vector2.new(0, 0.5),
		strokeColor = C.Bronze, zIndex = 4,
	})

	local enterButton = UITheme.button({
		name = "EnterButton", text = Loc.get("ROOMS_ENTER"),
		color = C.AccentAlt, size = UDim2.new(0.15, 0, 0.5, 0),
		position = UDim2.new(0.985, 0, 0.5, 0),
		anchorPoint = Vector2.new(1, 0.5), maxTextSize = 18, zIndex = 5,
	})
	enterButton.Parent = card

	return card, {
		card = card, accent = accent, roomName = roomName,
		tierIcon = tierIcon, tierPill = tierPill, tierText = tierText, feeText = feeText,
		itemsText = itemsText, startText = startText, npcText = npcText,
		closesText = closesText, enterButton = enterButton, roomId = nil,
	}
end

-- ================= 物品图标（程序化剪影）=================
-- 本机访问不了资源 CDN（rbxassetid 全部 SslConnectFail），
-- 所以用 Frames 画 6 种剪影代替位图，再叠首字母。
function UIBuilder.shapeForCapacity(capacity)
	capacity = tonumber(capacity) or 1
	if capacity <= 1 then return "circle" end
	if capacity == 2 then return "ring" end
	if capacity <= 4 then return "diamond" end
	if capacity <= 6 then return "square" end
	if capacity <= 8 then return "tall" end
	return "wide"
end

function UIBuilder.buildItemGlyph(tile, shape, color)
	local existing = tile:FindFirstChild("Glyph")
	if existing then existing:Destroy() end

	local glyph = UITheme.frame({
		name = "Glyph", color = color or Color3.fromRGB(255, 255, 255),
		size = UDim2.fromScale(0.62, 0.62),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		corner = false, transparency = 0.5,
		zIndex = tile.ZIndex + 1,
	})
	glyph.Parent = tile

	local shapeName = shape or "square"
	if shapeName == "circle" then
		glyph.Size = UDim2.fromScale(0.58, 0.58)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = glyph
	elseif shapeName == "ring" then
		glyph.Size = UDim2.fromScale(0.64, 0.64)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = glyph
		local hole = UITheme.frame({
			name = "Hole", color = tile.BackgroundColor3,
			size = UDim2.fromScale(0.46, 0.46),
			position = UDim2.fromScale(0.5, 0.5),
			anchorPoint = Vector2.new(0.5, 0.5),
			cornerRadius = UDim.new(1, 0), zIndex = glyph.ZIndex + 1,
		})
		hole.Parent = glyph
	elseif shapeName == "diamond" then
		glyph.Size = UDim2.fromScale(0.46, 0.46)
		glyph.Rotation = 45
		local c = Instance.new("UICorner"); c.CornerRadius = Config.UI.CORNER_RADIUS_SMALL; c.Parent = glyph
	elseif shapeName == "square" then
		glyph.Size = UDim2.fromScale(0.54, 0.54)
		local c = Instance.new("UICorner"); c.CornerRadius = Config.UI.CORNER_RADIUS_SMALL; c.Parent = glyph
	elseif shapeName == "tall" then
		glyph.Size = UDim2.fromScale(0.28, 0.7)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.4, 0); c.Parent = glyph
	else
		glyph.Size = UDim2.fromScale(0.7, 0.28)
		local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0.4, 0); c.Parent = glyph
	end
	return glyph
end

-- ================= 物品卡 =================
function UIBuilder.createItemCard(parent, props)
	props = props or {}
	local card = UIBuilder.card({
		name = "ItemCard", parent = parent,
		size = props.size or UDim2.new(1, 0, 0.26, 0),
		accent = C.Text, zIndex = 3,
	})
	card.LayoutOrder = props.layoutOrder or 1
	local accent = card:FindFirstChild("Accent")

	--[[
		批 3：格子卡（正方形小格，5 列）。
		布局按比例写死，不依赖像素：格子约 90~160 px 时
		图标区 0.02~0.52、名称 0.545~0.685、价格 0.685~0.795、按钮 0.805~0.965。
		名称/价格都强制单行 + AtEnd 截断，绝不换行挤爆格子。
	]]
	local tile = UITheme.frame({
		name = "QualityTile", color = C.Surface,
		size = UDim2.new(0.66, 0, 0.50, 0),
		position = UDim2.new(0.5, 0, 0.27, 0),
		anchorPoint = Vector2.new(0.5, 0.5),
		cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 4,
	})
	-- 产品要求：底板透明，品质色只显示在描边上
	tile.BackgroundTransparency = 1
	local tileStroke = Instance.new("UIStroke")
	tileStroke.Name = "TileStroke"
	tileStroke.Color = C.Outline
	tileStroke.Thickness = 2
	tileStroke.Parent = tile
	tile.Parent = card

	-- 真实位图图标（EditableImage 生成），有它就隐藏剪影和字母
	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.BorderSizePixel = 0
	icon.Size = UDim2.fromScale(0.82, 0.82)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.ZIndex = 6
	icon.ImageTransparency = 0
	icon.Visible = false
	icon.Parent = tile

	local initial = UITheme.label({
		name = "Initial", text = "?", color = C.TextMuted,
		size = UDim2.fromScale(0.78, 0.78),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 20, zIndex = 5,
	})
	initial.Parent = tile

	-- 锁定角标（纯文字，不依赖任何图片素材）
	local lockBadge = UITheme.label({
		name = "LockBadge", text = Loc.get("INV_LOCK_BADGE"), color = C.Negative,
		size = UDim2.new(0.40, 0, 0.15, 0),
		position = UDim2.new(0.04, 0, 0.03, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 10, zIndex = 7,
	})
	lockBadge.Visible = false
	lockBadge.Parent = card

	local nameLabel = UITheme.label({
		name = "ItemName", text = "", color = C.Text,
		size = UDim2.new(0.92, 0, 0.14, 0),
		position = UDim2.new(0.04, 0, 0.545, 0),
		maxTextSize = 13, zIndex = 4,
	})
	-- UITheme.label 默认 TextScaled，小格子里会缩到看不清；改成固定字号 + 尾部省略
	nameLabel.TextScaled = false
	nameLabel.TextSize = 13
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.Parent = card

	local qualityRowY = 0.62
	local qualityLabel = UITheme.label({
		name = "QualityText", text = "", color = C.Text,
		size = UDim2.new(0.20, 0, 0.12, 0),
		position = UDim2.new(0.04, 0, qualityRowY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 4,
	})
	qualityLabel.Visible = false
	qualityLabel.Parent = card

	local qualityIcon = Instance.new("ImageLabel")
	qualityIcon.Name = "QualityIcon"
	qualityIcon.BackgroundTransparency = 1
	qualityIcon.BorderSizePixel = 0
	qualityIcon.Image = ConfigAssets.qualityIcon("Common") or ""
	qualityIcon.ScaleType = Enum.ScaleType.Fit
	qualityIcon.Size = UDim2.fromOffset(18, 18)
	qualityIcon.Position = UDim2.new(0.04, 0, qualityRowY + 0.06, 0)
	qualityIcon.AnchorPoint = Vector2.new(0, 0.5)
	qualityIcon.ZIndex = 5
	qualityIcon.Visible = false
	qualityIcon.Parent = card

	local capacityLabel = UITheme.label({
		name = "CapacityText", text = "", color = C.TextMuted,
		size = UDim2.new(0.30, 0, 0.12, 0),
		position = UDim2.new(0.68, 0, qualityRowY, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 12, zIndex = 4,
	})
	capacityLabel.Visible = false
	capacityLabel.Parent = card

	local detailLabel = UITheme.label({
		name = "DetailText", text = "", color = C.TextMuted,
		size = UDim2.new(0.92, 0, 0.12, 0),
		position = UDim2.new(0.04, 0, 0.62, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 4,
	})
	detailLabel.Visible = false
	detailLabel.Parent = card

	local valueLabel = UITheme.label({
		name = "ValueText", text = "", color = C.Accent,
		size = UDim2.new(0.92, 0, 0.11, 0),
		position = UDim2.new(0.04, 0, 0.685, 0),
		maxTextSize = 12, zIndex = 4,
	})
	valueLabel.TextScaled = false
	valueLabel.TextSize = 12
	valueLabel.TextTruncate = Enum.TextTruncate.AtEnd
	valueLabel.Parent = card

	local actionButton = UITheme.button({
		name = "ActionButton", text = props.actionText or "",
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.60, 0, 0.16, 0),
		position = UDim2.new(0.5, 0, 0.965, 0),
		anchorPoint = Vector2.new(0.5, 1), maxTextSize = 10, zIndex = 5,
	})
	actionButton.Parent = card

	--[[ 批量选择勾选框：仅 props.selectable == true 时创建（其他页面零开销）]]
	local check, checkFill, checkMark = nil, nil, nil
	if props.selectable then
		card.Active = true
		local cardStroke = Instance.new("UIStroke")
		cardStroke.Name = "CardStroke"
		cardStroke.Color = C.Outline
		cardStroke.Thickness = 2
		cardStroke.Parent = card
		check = Instance.new("Frame")
		check.Name = "Check"
		check.AnchorPoint = Vector2.new(0.5, 0.5)
		check.Position = UDim2.new(0.84, 0, 0.14, 0)
		check.Size = UDim2.fromOffset(20, 20)
		check.BackgroundColor3 = C.Background
		check.BackgroundTransparency = 0.25
		check.BorderSizePixel = 0
		check.ZIndex = 8
		local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(1, 0); cc.Parent = check
		local cs = Instance.new("UIStroke")
		cs.Name = "CheckStroke"; cs.Color = C.Outline; cs.Thickness = 2; cs.Parent = check
		check.Parent = card

		checkFill = Instance.new("Frame")
		checkFill.Name = "CheckFill"
		checkFill.AnchorPoint = Vector2.new(0.5, 0.5)
		checkFill.Position = UDim2.fromScale(0.5, 0.5)
		checkFill.Size = UDim2.fromScale(0.78, 0.78)
		checkFill.BackgroundColor3 = C.Positive
		checkFill.BackgroundTransparency = 1
		checkFill.BorderSizePixel = 0
		checkFill.ZIndex = 9
		local cf = Instance.new("UICorner"); cf.CornerRadius = UDim.new(1, 0); cf.Parent = checkFill
		checkFill.Parent = check

		checkMark = UITheme.label({
			name = "CheckMark", text = "OK", color = C.Background,
			size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0.5, 0.5),
			anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 12, zIndex = 10,
		})
		checkMark.Visible = false
		checkMark.Parent = check
	end

	local elements = {
		card = card, accent = accent, tile = tile, tileStroke = tileStroke, initial = initial,
		icon = icon, qualityIcon = qualityIcon, lockBadge = lockBadge,
		nameLabel = nameLabel, qualityLabel = qualityLabel,
		capacityLabel = capacityLabel, detailLabel = detailLabel,
		valueLabel = valueLabel, actionButton = actionButton,
		sellButton = actionButton, uid = nil,
		check = check, checkFill = checkFill, checkMark = checkMark,
	}
	elements.setLocked = function(locked)
		elements.locked = locked == true
		if elements.lockBadge then
			elements.lockBadge.Visible = elements.locked
		end
		return elements.locked
	end
	elements.selected = false
	elements.setSelected = function(selected)
		elements.selected = selected == true
		if elements.checkFill then
			elements.checkFill.BackgroundTransparency = elements.selected and 0 or 1
		end
		if elements.checkMark then
			elements.checkMark.Visible = elements.selected
		end
		if elements.card and elements.card:FindFirstChild("CardStroke") then
			elements.card.CardStroke.Color = elements.selected and C.Positive or C.Outline
		end
		if elements.accent then
			elements.accent.BackgroundColor3 = elements.selected and C.Positive or C.Text
		end
		return elements.selected
	end

	--[[
		设置物品图标。优先级：
		  1) 已上传的美术图（ConfigAssets.ITEMS[id] → rbxassetid）—— 正式素材
		  2) ItemIconLibrary 的 EditableImage 生成图 —— 没有素材时的兜底
		  3) 形状剪影 + 首字母 —— 最后兜底
	]]
	elements.setIcon = function(itemId, capacity, tint, explicitImage)
		local imageId = explicitImage
		if imageId == nil and itemId ~= nil then
			local assetsModule = ReplicatedStorage:FindFirstChild("BidBlox")
				and ReplicatedStorage.BidBlox:FindFirstChild("ConfigAssets")
			if assetsModule then
				local okAssets, ConfigAssets = pcall(require, assetsModule)
				if okAssets and ConfigAssets then
					imageId = ConfigAssets.itemImage(itemId)
				end
			end
		end

		if imageId ~= nil and imageId ~= "" then
			-- 有真图时先把 EditableImage 的兜底剪影清掉，否则两层会叠在一起
			-- （表现为图案后面还有一个灰圆/灰菱形）
			-- 图标库里用 buildItemGlyph 画的剪影是 tile 下的独立节点，必须先删掉，
			-- 否则真图上会叠一个灰圆（这是"灰环/灰菱形"的真正来源）
			local host = elements.tile or (elements.icon and elements.icon.Parent)
			if host then
				for _, child in ipairs(host:GetChildren()) do
					if child.Name == "Glyph" or child.Name == "GlyphBg" then
						child:Destroy()
					end
				end
			end
			-- 内嵌 EditableImage 剪影无法可靠清空（Content.none 赋值会被忽略），
			-- 直接换一个新的 ImageLabel：新实例从来就没有 ImageContent，绝对干净。
			if elements.icon.ImageContent ~= Content.none then
				local old = elements.icon
				local fresh = Instance.new("ImageLabel")
				for _, prop in ipairs({ "Size", "Position", "AnchorPoint", "ZIndex",
					"ScaleType", "BackgroundTransparency", "BorderSizePixel",
					"ImageTransparency", "Visible" }) do
					pcall(function() fresh[prop] = old[prop] end)
				end
				fresh.Name = old.Name
				fresh.Parent = old.Parent
				old:Destroy()
				elements.icon = fresh
			end
			elements.icon.Image = imageId
			elements.icon.Visible = true
			elements.initial.Visible = false
			-- 新上传资产在 Roblox 端可能还没投递完成：6 秒内未加载就回退旧图，避免空白格
			local legacyImage = nil
			local assets = ReplicatedStorage:FindFirstChild("BidBlox")
			local assetsModule2 = assets and assets:FindFirstChild("ConfigAssets")
			if assetsModule2 and itemId then
				local okLegacy, legacyModule = pcall(require, assetsModule2)
				if okLegacy and legacyModule and legacyModule.legacyItemImage then
					legacyImage = legacyModule.legacyItemImage(itemId)
				end
			end
			if legacyImage and legacyImage ~= imageId then
				task.spawn(function()
					local deadline = os.clock() + 6
					while os.clock() < deadline do
						if elements.icon.Image ~= imageId then return end
						if elements.icon.IsLoaded then return end
						task.wait(0.25)
					end
					if elements.icon.Image == imageId and not elements.icon.IsLoaded then
						elements.icon.Image = legacyImage
					end
				end)
			end
			return true
		end

		local library = ReplicatedStorage
			:WaitForChild("BidBlox"):WaitForChild("UI"):FindFirstChild("ItemIconLibrary")
		if library == nil then return false end
		local ok, iconLibrary = pcall(require, library)
		if not ok then return false end

		local archetype = iconLibrary.archetypeFor(itemId, capacity)
		local content = iconLibrary.get(archetype, tint)
		if content == nil then
			elements.icon.Visible = false
			elements.initial.Visible = true
			return false
		end

		elements.icon.Image = ""
		elements.icon.ImageContent = content
		elements.icon.Visible = true
		elements.initial.Visible = false
		return true
	end

	return card, elements
end

-- ================= 房间列表 =================
function UIBuilder.buildRoomsPage(parent)
	local page, elements, top, bottom = pageSkeleton("RoomsPage", parent, {
		title = Loc.get("ROOMS_TITLE"),
		subtitle = Loc.get("ROOMS_SUBTITLE"),
		backText = Loc.get("BTN_BACK"),
		icon = ConfigAssets.UI.Garage,
	})
	elements.scroll = UIBuilder.scrollList(page, {
		name = "RoomsScroll",
		size = UDim2.new(0.956, 0, math.max(0.15, bottom - top), 0),
		position = UDim2.new(0.5, 0, top + 0.022, 0),
		anchorPoint = Vector2.new(0.5, 0), zIndex = 2,
	})
	return page, elements
end

-- ================= 房内：仓库预览 =================
function UIBuilder.buildRoomPage(parent)
	local page, elements, top = pageSkeleton("RoomPage", parent, { contentGap = 0 })
	local margin = elements.layout.margin

	local infoCard = UIBuilder.card({
		name = "WarehouseCard", parent = page,
		size = UDim2.new(0.956, 0, 0.082, 0),
		position = UDim2.new(margin, 0, top, 0),
		accent = C.Accent, zIndex = 3,
	})

	local row1, row2 = 0.13, 0.45

	UIBuilder.iconTile(infoCard, ConfigAssets.UI.Garage, {
		name = "GarageIcon", size = UDim2.fromOffset(28, 28),
		position = UDim2.new(0.035, 0, 0.5, 0), anchorPoint = Vector2.new(0, 0.5),
		strokeColor = C.Accent, zIndex = 4,
	})

	local roomName = UITheme.label({
		name = "RoomName", text = "Garage", color = C.Accent,
		size = UDim2.new(0.26, 0, 0.30, 0),
		position = UDim2.new(0.125, 0, row1, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 21, zIndex = 4,
	})
	roomName.Parent = infoCard

	local tierText = UITheme.label({
		name = "TierText", text = "", color = C.TextMuted,
		size = UDim2.new(0.26, 0, 0.30, 0),
		position = UDim2.new(0.125, 0, row2, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	tierText.Parent = infoCard

	local closesText = UITheme.label({
		name = "ClosesText", text = "", color = C.Warning,
		size = UDim2.new(0.26, 0, 0.30, 0),
		position = UDim2.new(0.40, 0, row1, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	closesText.Parent = infoCard

	local startText = UITheme.label({
		name = "StartText", text = "", color = C.Accent,
		size = UDim2.new(0.28, 0, 0.30, 0),
		position = UDim2.new(0.40, 0, row2, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	startText.Parent = infoCard

	local itemsText = UITheme.label({
		name = "ItemsText", text = "", color = C.Text,
		size = UDim2.new(0.44, 0, 0.30, 0),
		position = UDim2.new(0.52, 0, row1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 16, zIndex = 4,
	})
	itemsText.Parent = infoCard

	local spaceText = UITheme.label({
		name = "SpaceText", text = "", color = C.TextMuted,
		size = UDim2.new(0.44, 0, 0.30, 0),
		position = UDim2.new(0.52, 0, row2, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 15, zIndex = 4,
	})
	spaceText.Parent = infoCard

	local lower = Cursor.new(margin, top + 0.090)

	local breakdownLabel = UITheme.label({
		name = "BreakdownLabel", text = Loc.get("WAREHOUSE_CONTENTS"),
		color = C.TextMuted, size = UDim2.new(0.4, 0, 0.021, 0),
		position = UDim2.new(margin, 0, lower:nextY(0.021, 0.002), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 3,
	})
	breakdownLabel.Parent = page

	local breakdownBar = UITheme.frame({
		name = "BreakdownBar", color = C.SurfaceHi,
		size = UDim2.new(0.956, 0, 0.016, 0),
		position = UDim2.new(margin, 0, lower:nextY(0.016, 0.002), 0),
		zIndex = 3,
	})
	breakdownBar.Parent = page

	local legendRowY = lower:nextY(0.022, 0)
	local breakdownLegend = UITheme.label({
		name = "BreakdownLegend", text = "", color = C.TextMuted,
		size = UDim2.new(0.60, 0, 0.022, 0),
		position = UDim2.new(margin, 0, legendRowY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 3,
	})
	breakdownLegend.Parent = page

	local npcLabels = {}
	for index = 1, 4 do
		local label = UITheme.label({
			name = "Npc" .. index, text = "", color = C.Npc,
			-- #18：宽度 0.082 + 节距 0.087，4 个名字排到 0.988 恰好不出界
			size = UDim2.new(0.082, 0, 0.022, 0),
			position = UDim2.new(0.645 + (index - 1) * 0.087, 0, legendRowY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 3,
		})
		label.Parent = page
		label.Visible = false
		table.insert(npcLabels, label)
	end

	local npcRow = UITheme.frame({
		name = "NpcRow", color = C.Surface,
		size = UDim2.new(0, 0, 0, 0), position = UDim2.fromScale(0, 0), zIndex = 2,
	})
	npcRow.Parent = page

	local gridTop = legendRowY + 0.028
	local buttonHeight = 0.062
	local buttonY = 0.974
	local gridHeight = math.max(0.14, buttonY - buttonHeight - 0.014 - gridTop)

	local area = UITheme.frame({
		name = "WarehouseArea", color = C.Background,
		size = UDim2.new(0.956, 0, gridHeight, 0),
		position = UDim2.new(0.5, 0, gridTop, 0),
		anchorPoint = Vector2.new(0.5, 0),
		transparency = 1, zIndex = 2,
	})
	area.Parent = page

	local popup = UITheme.frame({
		name = "SlotPopup", color = C.SurfaceAlt,
		size = UDim2.new(0.42, 0, 0.30, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		stroke = true, strokeColor = C.Accent, zIndex = 90,
	})
	popup.Visible = false
	-- #20：没有 Active 的 Frame 不消费输入，点击会穿透到下面的仓库格子
	popup.Active = true
	popup.Parent = page

	local popupTitle = UITheme.label({
		name = "PopupTitle", text = "", color = C.Text,
		size = UDim2.new(0.72, 0, 0.14, 0),
		position = UDim2.new(0.06, 0, 0.06, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 22, zIndex = 92,
	})
	popupTitle.Parent = popup

	local popupClose = UITheme.button({
		name = "PopupClose", text = "X", color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.10, 0, 0.14, 0),
		position = UDim2.new(0.94, 0, 0.06, 0),
		anchorPoint = Vector2.new(1, 0),
		cornerRadius = UDim.new(1, 0), maxTextSize = 16, zIndex = 92,
	})
	popupClose.Parent = popup

	local popupQuality = UITheme.label({
		name = "PopupQuality", text = "", color = C.Text,
		size = UDim2.new(0.88, 0, 0.18, 0),
		position = UDim2.new(0.06, 0, 0.26, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 20, zIndex = 92,
	})
	popupQuality.Parent = popup

	local popupIntegrity = UITheme.label({
		name = "PopupIntegrity", text = "", color = C.Text,
		size = UDim2.new(0.88, 0, 0.18, 0),
		position = UDim2.new(0.06, 0, 0.46, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 92,
	})
	popupIntegrity.Parent = popup

	local popupSlots = UITheme.label({
		name = "PopupSlots", text = "", color = C.TextMuted,
		size = UDim2.new(0.88, 0, 0.18, 0),
		position = UDim2.new(0.06, 0, 0.64, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 92,
	})
	popupSlots.Parent = popup

	local popupHint = UITheme.label({
		name = "PopupHint", text = "", color = C.TextDim,
		size = UDim2.new(0.88, 0, 0.12, 0),
		position = UDim2.new(0.06, 0, 0.82, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 92,
	})
	popupHint.Parent = popup

	local bidButton = UITheme.button({
		name = "OpenBidButton", text = Loc.get("WAREHOUSE_OPEN_BID"),
		color = C.Accent, textColor = C.Background,
		size = UDim2.new(0.62, 0, buttonHeight, 0),
		position = UDim2.new(margin, 0, buttonY, 0),
		anchorPoint = Vector2.new(0, 1), maxTextSize = 20, zIndex = 4,
	})
	bidButton.Parent = page

	local leaveButton = UITheme.button({
		name = "LeaveButton", text = Loc.get("ROOM_LEAVE_GARAGE"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.32, 0, buttonHeight, 0),
		position = UDim2.new(0.988, 0, buttonY, 0),
		anchorPoint = Vector2.new(1, 1), maxTextSize = 17, zIndex = 4,
	})
	leaveButton.Parent = page

	elements.roomName = roomName
	elements.tierText = tierText
	elements.closesText = closesText
	elements.itemsText = itemsText
	elements.spaceText = spaceText
	elements.startText = startText
	elements.breakdownBar = breakdownBar
	elements.breakdownLegend = breakdownLegend
	elements.npcRow = npcRow
	elements.npcLabels = npcLabels
	elements.warehouseArea = area
	elements.popup = popup
	elements.popupTitle = popupTitle
	elements.popupClose = popupClose
	elements.popupQuality = popupQuality
	elements.popupIntegrity = popupIntegrity
	elements.popupSlots = popupSlots
	elements.popupHint = popupHint
	elements.bidButton = bidButton
	elements.startButton = bidButton
	elements.leaveButton = leaveButton
	return page, elements
end

function UIBuilder.buildAuctionPage(parent)
	local page, elements, top = pageSkeleton("AuctionPage", parent, { contentGap = 0 })
	local margin = elements.layout.margin

	local top0 = top
	local gap = 0.014
	local summaryH = 0.085
	-- #37：出价流水从左栏底部（原先是挤右栏角色）挪进左栏，Bid / Npc 两卡略降高度腾位置。
	-- 高度预算（scale，逐项累加）：top0(0.128 横屏 / 0.141 竖屏) + summary 0.085 + gap
	--   + bidH + gap + npcH + gap + feedH + gap + inputH(0.20) 必须 <= 0.910（LEAVE 按钮顶边）
	-- 竖屏是紧的一侧：0.141+0.085+0.014 = 0.240 起，故 bidH+npcH+feedH+3*gap <= 0.470
	--   0.185 + 0.169 + 0.071 + 0.042 = 0.467 -> 底边 0.907，留 0.003 余量
	local feedH = Config.UI.BID_FEED_HEIGHT or 0.071
	local bidH = 0.185
	local npcH = 0.169
	local inputH = 0.20
	local leftW = 0.622
	local rightW = 0.30
	local rightX = 0.968
	-- 整行宽 = 1 - 2 * margin。compact 下单栏卡片用它；
	-- 直接写 scale 1.0 会从 margin 处往右多出 2 个 margin，越过右边缘。
	local fullW = 1 - margin * 2

	local summaryCard = UIBuilder.card({
		name = "SummaryCard", parent = page,
		size = UDim2.new(0.956, 0, summaryH, 0),
		position = UDim2.new(margin, 0, top0, 0),
		accent = C.AccentAlt, zIndex = 3,
	})

	UIBuilder.iconTile(summaryCard, ConfigAssets.UI.Gavel, {
		name = "AuctionIcon", size = UDim2.fromOffset(38, 38),
		position = UDim2.new(0.90, 0, 0.5, 0), anchorPoint = Vector2.new(0.5, 0.5),
		strokeColor = C.AccentAlt, zIndex = 4,
	})

	local sc = Cursor.new(0.048, 0.14)
	local summaryTitle = UITheme.label({
		name = "SummaryTitle", text = Loc.get("WAREHOUSE_TITLE"), color = C.AccentAlt,
		size = UDim2.new(0.76, 0, 0.32, 0),
		position = UDim2.new(sc.ox, 0, sc:nextY(0.32, 0.04), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 20, zIndex = 4,
	})
	summaryTitle.Parent = summaryCard

	local summaryDetail = UITheme.label({
		name = "SummaryDetail", text = "", color = C.TextMuted,
		size = UDim2.new(0.76, 0, 0.32, 0),
		position = UDim2.new(sc.ox, 0, sc:nextY(0.32, 0), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	summaryDetail.Parent = summaryCard

	local bidTop = top0 + summaryH + gap
	local bidCard = UIBuilder.card({
		name = "BidCard", parent = page,
		size = UDim2.new(leftW, 0, bidH, 0),
		position = UDim2.new(margin, 0, bidTop, 0), zIndex = 3,
	})

	-- 左：环形倒计时（24 段刻度），右：大字当前价 + 最高价标签 + 下一手有效价
	local ring = UIBuilder.ringTimer(bidCard, {
		name = "BidRing",
		size = UDim2.new(0.34, 0, 0.74, 0),
		position = UDim2.new(0.18, 0, 0.50, 0),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = 4, maxTextSize = 30,
	})

	local priceX = 0.36
	local currentCaption = UITheme.label({
		name = "CurrentCaption", text = Loc.get("AUCTION_CURRENT"), color = C.TextMuted,
		size = UDim2.new(0.60, 0, 0.10, 0),
		position = UDim2.new(priceX, 0, 0.10, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 4,
	})
	currentCaption.Parent = bidCard

	local currentBid = UITheme.label({
		name = "CurrentBid", text = "0", color = C.Accent,
		size = UDim2.new(0.60, 0, 0.32, 0),
		position = UDim2.new(priceX, 0, 0.22, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 52, zIndex = 4,
	})
	currentBid.Parent = bidCard

	local highestLabel = UITheme.label({
		name = "HighestLabel", text = Loc.get("AUCTION_NO_BIDS"), color = C.TextMuted,
		size = UDim2.new(0.60, 0, 0.11, 0),
		position = UDim2.new(priceX, 0, 0.56, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 4,
	})
	highestLabel.Parent = bidCard

	local nextBidLabel = UITheme.label({
		name = "NextBidLabel", text = "", color = C.TextDim,
		size = UDim2.new(0.60, 0, 0.12, 0),
		position = UDim2.new(priceX, 0, 0.71, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	nextBidLabel.Parent = bidCard


	local npcTop = bidTop + bidH + gap
	-- 左栏自下而上：Bid → Npc → Feed → Input，右栏角色卡吃满到 Input 上方
	local feedTop = npcTop + npcH + gap
	local rightH = bidH + gap + npcH + gap + feedH
	local npcCard = UIBuilder.card({
		name = "NpcCard", parent = page,
		size = UDim2.new(leftW, 0, npcH, 0),
		position = UDim2.new(margin, 0, npcTop, 0), zIndex = 3,
	})

	local npcHeader = UITheme.label({
		name = "NpcHeader", text = Loc.get("ROOM_BIDDERS"), color = C.Npc,
		size = UDim2.new(0.22, 0, 0.14, 0),
		position = UDim2.new(0.048, 0, 0.02, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	npcHeader.Parent = npcCard

	local bidCountLabel = UITheme.label({
		name = "BidCount", text = "", color = C.TextDim,
		size = UDim2.new(0.28, 0, 0.14, 0),
		position = UDim2.new(0.955, 0, 0.02, 0),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 14, zIndex = 4,
	})
	bidCountLabel.Parent = npcCard

	-- 每个 NPC 一个头像位：小 ViewportFrame（约 64×96）+ 名字，模型由 AuctionPage 挂载
	local npcLabels = {}
	local npcSlots = {}
	local npcViewports = {}
	for index = 1, 5 do
		local slot = UITheme.frame({
			name = "NpcSlot" .. index, color = C.SurfaceHi,
			size = UDim2.new(0.184, 0, 0.80, 0),
			position = UDim2.new(0.008 + (index - 1) * 0.196, 0, 0.175, 0),
			cornerRadius = UDim.new(0, 8), zIndex = 4,
		})
		slot.BackgroundTransparency = 0.30
		slot.Parent = npcCard
		slot.Visible = false

		local view = Instance.new("ViewportFrame")
		view.Name = "NpcViewport" .. index
		view.BackgroundTransparency = 1
		view.BorderSizePixel = 0
		view.Size = UDim2.new(0.96, 0, 0.64, 0)
		view.Position = UDim2.new(0.5, 0, 0.03, 0)
		view.AnchorPoint = Vector2.new(0.5, 0)
		view.ZIndex = 5
		view.Parent = slot

		local label = UITheme.label({
			name = "Npc" .. index, text = "", color = C.Npc,
			size = UDim2.new(1, 0, 0.30, 0),
			position = UDim2.new(0, 0, 0.68, 0),
			maxTextSize = 13, zIndex = 5,
		})
		label.Parent = slot

		table.insert(npcLabels, label)
		table.insert(npcSlots, slot)
		table.insert(npcViewports, view)
	end

	local inputTop = feedTop + feedH + gap
	local inputCard = UIBuilder.card({
		name = "InputCard", parent = page,
		size = UDim2.new(0.956, 0, inputH, 0),
		position = UDim2.new(margin, 0, inputTop, 0), zIndex = 3,
	})

	local bidInput = UITheme.textBox({
		name = "BidInput", placeholder = Loc.get("AUCTION_BID_HINT"),
		size = UDim2.new(0.44, 0, 0.36, 0),
		position = UDim2.new(0.24, 0, 0.10, 0),
		anchorPoint = Vector2.new(0.5, 0), zIndex = 5,
	})
	bidInput.Parent = inputCard

	local bidButton = UITheme.button({
		name = "BidButton", text = Loc.get("AUCTION_BID_PLACE"),
		color = C.Positive, size = UDim2.new(0.44, 0, 0.36, 0),
		position = UDim2.new(0.72, 0, 0.10, 0),
		anchorPoint = Vector2.new(0.5, 0), maxTextSize = 20, zIndex = 5,
	})
	bidButton.Parent = inputCard

	local quickButtons = {}
	-- #31：MIN 文案走 Loc，档位走 Config.UI.BID_INCREMENTS（不再硬编码 100/500/2000）
	local quickSpecs = { { label = Loc.get("AUCTION_QUICK_MIN"), delta = 0 } }
	for index, delta in ipairs(Config.UI.BID_INCREMENTS or { 100, 500, 2000 }) do
		quickSpecs[index + 1] = {
			label = Loc.get("AUCTION_QUICK_ADD", { Util.commaFormat(delta) }),
			delta = delta,
		}
	end
	for index, spec in ipairs(quickSpecs) do
		local quick = UITheme.button({
			name = "Quick" .. index, text = spec.label,
			color = C.SurfaceHi, textColor = C.Text,
			size = UDim2.new(0.215, 0, 0.26, 0),
			position = UDim2.new(0.115 + (index - 1) * 0.235, 0, 0.58, 0),
			anchorPoint = Vector2.new(0.5, 0), maxTextSize = 16, zIndex = 5,
		})
		quick.Parent = inputCard
		table.insert(quickButtons, { button = quick, delta = spec.delta })
	end

	-- #8：原来位置 y≈0.931~0.959 与 LEAVE 按钮(0.910~0.968) 实重叠，后建的按钮把提示盖住；
	-- 现在夹在 LEAVE 右侧的空白带里（x = 按钮右缘 + 0.012），zIndex 提到 6
	local statusLabel = UITheme.label({
		name = "StatusLabel", text = "", color = C.Negative,
		size = UDim2.new(0.61, 0, 0.058, 0),
		position = UDim2.new(margin + 0.312, 0, 0.968, 0),
		anchorPoint = Vector2.new(0, 1),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 6,
	})
	statusLabel.Parent = page

	local leaveButton = UITheme.button({
		name = "LeaveButton", text = Loc.get("AUCTION_LEAVE"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.30, 0, 0.058, 0),
		position = UDim2.new(margin, 0, 0.968, 0),
		anchorPoint = Vector2.new(0, 1), maxTextSize = 17, zIndex = 4,
	})
	leaveButton.Parent = page

	elements.summaryTitle = summaryTitle
	elements.summaryDetail = summaryDetail
	elements.currentBid = currentBid
	elements.highestLabel = highestLabel
	elements.ring = ring
	elements.nextBidLabel = nextBidLabel
	elements.npcLabels = npcLabels
	elements.npcSlots = npcSlots
	elements.npcViewports = npcViewports
	elements.bidCountLabel = bidCountLabel
	elements.bidInput = bidInput
	elements.bidButton = bidButton
	elements.quickButtons = quickButtons
	elements.statusLabel = statusLabel
	elements.leaveButton = leaveButton
	elements.backToLotsButton = leaveButton
	
	-- #32 / Q11：#37 起搬进左栏（NpcCard 正下方、InputCard 正上方），
	-- 不再从右栏角色的可用高度里扣，CharCard 得以吃满右栏
	local feedRows = {}
	local feedRowCount = math.max(1, Config.UI.BID_FEED_ROWS or 3)
	local feedCard = UIBuilder.card({
		name = "FeedCard", parent = page,
		size = UDim2.new(leftW, 0, feedH, 0),
		position = UDim2.new(margin, 0, feedTop, 0), zIndex = 3,
	})
	for index = 1, feedRowCount do
		local row = UITheme.label({
			name = "FeedRow" .. index, text = "", color = C.TextMuted,
			size = UDim2.new(0.92, 0, 1 / feedRowCount, 0),
			position = UDim2.new(0.04, 0, (index - 1) / feedRowCount, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 4,
		})
		row.TextTruncate = Enum.TextTruncate.AtEnd
		row.Parent = feedCard
		table.insert(feedRows, row)
	end

	-- 角色视口（拍卖中的立绘；内容由 AuctionPage 挂载）——右栏整条，不再被 Feed 挤压
	local charCard = UIBuilder.card({
		name = "CharCard", parent = page,
		size = UDim2.new(rightW, 0, rightH, 0),
		position = UDim2.new(rightX, 0, bidTop, 0),
		anchorPoint = Vector2.new(1, 0),
		accent = C.Outline, zIndex = 3,
	})
	local charViewport = Instance.new("ViewportFrame")
	charViewport.Name = "CharViewport"
	charViewport.BackgroundTransparency = 1
	charViewport.Size = UDim2.fromScale(1, 1)
	charViewport.ZIndex = 4
	charViewport.Parent = charCard
	elements.charCard = charCard
	elements.charViewport = charViewport
	elements.feedCard = feedCard
	elements.feedRows = feedRows

	-- ===== 响应式：宽屏双栏 / 窄屏与竖屏 compact 单栏 =====
	-- 窄屏阈值：< 1180px 或 竖屏（高 > 宽 * 0.75，即 aspect < 4:3）
	local compact = false
	local ringSide = -1

	local function readViewportSize()
		local camera = workspace.CurrentCamera
		local size = camera and camera.ViewportSize
		if size == nil or size.X <= 1 or size.Y <= 1 then
			return UIBuilder.getLayout().viewport
		end
		return size
	end

	-- 环必须是正方形：非 compact 用 min(宽 * 0.34, 高 * 0.74)，compact 用 min(高 * 0.9, 200)
	local function measureRingSide()
		local area = bidCard.AbsoluteSize
		if area.X <= 0 or area.Y <= 0 then return nil end
		if compact then
			return math.max(24, math.min(math.floor(area.Y * 0.9), 200))
		end
		return math.max(24, math.floor(math.min(area.X * 0.34, area.Y * 0.74)))
	end

	-- 刻度是按像素画的：尺寸变化 > 2px 才重设 + 重画，避免每帧抖动
	local function updateRingSize(force)
		local side = measureRingSide()
		if side == nil then return end
		if not force and math.abs(side - ringSide) <= 2 then return end
		ringSide = side
		ring.frame.Size = UDim2.fromOffset(side, side)
		ring.relayout(side)
	end

	local function applyResponsive(force)
		local view = readViewportSize()
		local wantCompact = (view.X < 1180) or (view.Y > view.X * 0.75)
		if not force and wantCompact == compact then
			updateRingSize(false)
			return
		end
		compact = wantCompact
		local cardWidth = compact and fullW or leftW
		bidCard.Size = UDim2.new(cardWidth, 0, bidH, 0)
		npcCard.Size = UDim2.new(cardWidth, 0, npcH, 0)
		feedCard.Size = UDim2.new(cardWidth, 0, feedH, 0)
		charCard.Visible = not compact
		-- compact 下 Feed 只留 1 行（其余行隐藏，留下的那行占满卡高）
		local rowCount = compact and 1 or feedRowCount
		for index, row in ipairs(feedRows) do
			row.Visible = index <= rowCount
			row.Size = UDim2.new(0.92, 0, 1 / rowCount, 0)
			row.Position = UDim2.new(0.04, 0, (index - 1) / rowCount, 0)
		end
		updateRingSize(true)
	end

	-- 视口尺寸变化 / 相机被换（重生）都要重算；能换相机是因为缩窗口只改 ViewportSize
	local cameraConn = nil
	local function hookViewport()
		if cameraConn then
			cameraConn:Disconnect()
			cameraConn = nil
		end
		local camera = workspace.CurrentCamera
		if camera == nil then return end
		cameraConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			applyResponsive(false)
		end)
		applyResponsive(false)
	end

	-- AbsoluteSize 只在真正变尺寸时触发（不是每帧），所以不会比原来的固定尺寸更贵
	bidCard:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		updateRingSize(false)
	end)
	local cameraSwitchConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookViewport)
	-- 页面销毁时收掉这两条全局监听，免得每进一次拍卖就多留两条
	page.Destroying:Connect(function()
		if cameraConn then
			cameraConn:Disconnect()
			cameraConn = nil
		end
		cameraSwitchConn:Disconnect()
	end)
	hookViewport()
	applyResponsive(true)

	return page, elements
end

-- ================= 微动效组件（阶段二） =================
-- 按钮按压反馈：所有走 UITheme.button 的按钮已经有，这里是给自绘热区（卡片 Hit）补的同一个手感。
-- 用 UIScale 缩放而不是改 Size，避免触发 UIGridLayout / UIListLayout 重排。
function UIBuilder.pressFx(target, opts)
	opts = opts or {}
	local pressScale = opts.pressScale or 0.94
	local restScale = opts.restScale or 1
	local downTime = opts.downTime or 0.08
	local upTime = opts.upTime or 0.16
	local scale = target:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Scale = restScale
		scale.Parent = target
	end
	local function tweenTo(value, time, style)
		Util.tween(scale, { Scale = value }, time, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	end
	local conns = {}
	local function connect(signal, fn)
		local conn = signal:Connect(fn)
		table.insert(conns, conn)
	end
	connect(target.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			tweenTo(pressScale, downTime)
		end
	end)
	connect(target.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			tweenTo(restScale, upTime, Enum.EasingStyle.Sine)
		end
	end)
	-- 禁用态自动回弹（改 Active 之后不需要每个调用点手动复位）
	connect(target:GetPropertyChangedSignal("Active"), function()
		if not target.Active then tweenTo(restScale, upTime, Enum.EasingStyle.Sine) end
	end)
	return {
		scale = scale,
		destroy = function()
			for _, conn in ipairs(conns) do pcall(function() conn:Disconnect() end) end
		end,
	}
end

-- 数字滚动：把一个 TextLabel 的数字从当前值缓动到目标值（金币、当前价、总价值都用它）
-- opts: { duration=0.35, prefix="", suffix="", format=nil }
-- 状态放模块内弱表：Attribute 会在 label 被复用 / 销毁时残留，而且旧的实现里
-- 「早退」发生在 token 递增之前 —— 旧 Heartbeat 连接不会被断开，会把数字写回去（重入 bug）。
local rollState = setmetatable({}, { __mode = "k" })

function UIBuilder.rollNumber(label, targetValue, opts)
	opts = opts or {}
	if not label then return end
	local duration = opts.duration or 0.35
	local format = opts.format or function(value) return Util.commaFormat(math.floor(value + 0.5)) end
	local prefix = opts.prefix or ""
	local suffix = opts.suffix or ""
	targetValue = tonumber(targetValue) or 0

	local state = rollState[label]
	if state == nil then
		state = { token = 0, current = nil, conn = nil }
		rollState[label] = state
	end

	-- 先作废旧动画，再判断早退（顺序反了就是原来的 bug）
	state.token = state.token + 1
	if state.conn then
		state.conn:Disconnect()
		state.conn = nil
	end

	local function paint(value)
		label.Text = prefix .. format(value) .. suffix
	end

	-- 起点用「当前屏幕上的值」，不是上一次的目标值。
	-- 注意：首次调用时 state.current 还是 nil，此时必须读 label 上已有的文字——
	-- 否则会直接从目标值起步，表现为「数字瞬间跳变、没有滚动」。
	local from = state.current
	if from == nil then
		local digits = string.gsub(label.Text or "", "[^%d]", "")
		from = tonumber(digits)
	end
	if from == nil then from = targetValue end

	if math.abs(from - targetValue) < 0.5 then
		paint(targetValue)
		state.current = targetValue
		return
	end

	local token = state.token
	local startClock = os.clock()
	-- 用局部 myConn 而不是 state.conn：旧闭包绝不允许掐掉后来者的连接
	local myConn
	myConn = RunService.Heartbeat:Connect(function()
		if state.token ~= token or not label.Parent then
			myConn:Disconnect()
			if state.conn == myConn then state.conn = nil end
			return
		end
		local alpha = math.clamp((os.clock() - startClock) / duration, 0, 1)
		local eased = 1 - (1 - alpha) * (1 - alpha)
		local value = from + (targetValue - from) * eased
		state.current = value
		paint(value)
		if alpha >= 1 then
			state.current = targetValue
			paint(targetValue)
			myConn:Disconnect()
			if state.conn == myConn then state.conn = nil end
		end
	end)
	state.conn = myConn
	-- 兼容旧调用点：返回一个 stop 函数
	return function()
		state.token = state.token + 1
		if state.conn then
			state.conn:Disconnect()
			state.conn = nil
		end
	end
end

-- 环形倒计时：24 段刻度环，比线性进度条更能"读秒"，也不需要贴图。
-- props: { name, size, position, anchorPoint, zIndex, segments=24, thickness=, radius=, trackColor=, fillColor= }
function UIBuilder.ringTimer(parent, props)
	props = props or {}
	local segments = props.segments or 24
	local holder = UITheme.frame({
		name = props.name or "RingTimer",
		color = C.SurfaceHi,
		transparency = props.transparency or 1,
		size = props.size or UDim2.fromScale(0.2, 0.2),
		position = props.position,
		anchorPoint = props.anchorPoint or Vector2.new(0.5, 0.5),
		cornerRadius = UDim.new(1, 0),
		zIndex = props.zIndex or 4,
	})
	holder.Parent = parent
	holder.ClipsDescendants = false

	local fillColor = props.fillColor or C.AccentAlt
	local trackColor = props.trackColor or C.SurfaceHi
	local thickness = props.thickness or 5

	local ticks = {}
	for index = 1, segments do
		local angle = (index - 1) / segments * math.pi * 2 - math.pi / 2
		local tick = UITheme.frame({
			name = "Tick" .. index, color = trackColor,
			size = UDim2.new(0, thickness, 0, thickness * 2.2),
			cornerRadius = UDim.new(1, 0),
			zIndex = (props.zIndex or 4) + 1,
		})
		-- 这里只是建环时的暂定值：等 api.relayout() 拿到环的 AbsoluteSize 后，
		-- 会按像素重算尺寸 / 位置 / 旋转（刻度是绝对像素画的，必须重算）
		tick.AnchorPoint = Vector2.new(0.5, 0.5)
		tick.Position = UDim2.new(0.5 + math.cos(angle) * 0.5, 0, 0.5 + math.sin(angle) * 0.5, 0)
		tick.Rotation = math.deg(angle) + 90
		tick.Parent = holder
		ticks[index] = tick
	end

	local centerLabel = UITheme.label({
		name = "RingLabel", text = "", color = fillColor,
		size = UDim2.fromScale(0.72, 0.42),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		maxTextSize = props.maxTextSize or 26, zIndex = (props.zIndex or 4) + 2,
	})
	centerLabel.Parent = holder

	local api = { frame = holder, ticks = ticks, label = centerLabel, _lit = -1, fraction = 0 }

	-- 刻度是按绝对像素画的：环一旦变尺寸（正方形化 / compact 改尺寸），必须按新尺寸重算，
	-- 否则小环上的刻度会粗到糊成一圈。外面只在尺寸变化 > 2px 时调用。
	function api.relayout(sideOverride)
		-- sideOverride 优先：调用方刚设完 frame.Size 时，AbsoluteSize 要到下一步布局才更新，
		-- 直接读会拿到旧尺寸，刻度就按旧半径画了。
		local side = tonumber(sideOverride)
		if side == nil or side <= 1 then
			local area = holder.AbsoluteSize
			side = math.min(area.X, area.Y)
			if side <= 1 then
				-- 布局还没算出来时退回 Size 的 offset 值
				side = math.min(holder.Size.X.Offset, holder.Size.Y.Offset)
			end
		end
		if side <= 1 then return end
		local tickThickness = math.max(2, math.floor(side * 0.033 + 0.5))
		local tickLength = math.max(tickThickness + 2, math.floor(tickThickness * 2.2 + 0.5))
		local radius = side * 0.5 - tickLength * 0.45
		for index, tick in ipairs(ticks) do
			local angle = (index - 1) / segments * math.pi * 2 - math.pi / 2
			tick.Size = UDim2.fromOffset(tickThickness, tickLength)
			tick.Position = UDim2.new(0.5, math.cos(angle) * radius, 0.5, math.sin(angle) * radius)
			tick.Rotation = math.deg(angle) + 90
		end
	end

	function api.setFraction(fraction)
		fraction = math.clamp(tonumber(fraction) or 0, 0, 1)
		-- 必须存下来：setFillColor 重绘时按 api.fraction 回放（原来从没写过，永远按 0 画）
		api.fraction = fraction
		local lit = math.ceil(fraction * segments)
		if lit == api._lit then return end
		api._lit = lit
		for index, tick in ipairs(ticks) do
			if index <= lit then
				tick.BackgroundColor3 = fillColor
				tick.BackgroundTransparency = 0
			else
				tick.BackgroundColor3 = trackColor
				tick.BackgroundTransparency = 0.45
			end
		end
	end

	function api.setText(text, color)
		centerLabel.Text = text or ""
		if color then centerLabel.TextColor3 = color end
	end

	function api.setFillColor(color)
		fillColor = color
		centerLabel.TextColor3 = color
		api._lit = -1
		api.setFraction(api.fraction or 0)
	end

	api.setFraction(1)
	-- 建好后立刻按当前尺寸算一次（父卡尺寸此时通常还没出来，调用方拿到 api 后
	-- 必须在 AbsoluteSize 变化时再调 api.relayout()）
	api.relayout()
	return api
end

-- ================= 清点页 =================
function UIBuilder.buildHaulPage(parent)
	local page, elements, top = pageSkeleton("HaulPage", parent, { withPopups = true,
		title = Loc.get("HAUL_TITLE"),
		titleColor = C.Positive,
		subtitle = Loc.get("HAUL_BLIND_HINT"),
		icon = ConfigAssets.UI.Crate,
	})
	local margin = elements.layout.margin

	local haulTimer = UITheme.label({
		name = "HaulTimer", text = "", color = C.Warning,
		size = UDim2.new(0.3, 0, 0.034, 0),
		position = UDim2.new(0.988, 0, elements.layout.margin + elements.layout.hudHeight + 0.02, 0),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 16, zIndex = 3,
	})
	haulTimer.TextScaled = true
	haulTimer.Parent = page

	-- 顶部汇总条
	local summaryCard = UIBuilder.card({
		name = "SummaryCard", parent = page,
		size = UDim2.new(0.956, 0, 0.072, 0),
		position = UDim2.new(margin, 0, top, 0),
		accent = C.Positive, zIndex = 3,
	})

	local sc = Cursor.new(0.045, 0.18)
	local line1 = sc:nextY(0.42, 0.02)
	local paidLabel = UITheme.label({
		name = "PaidLabel", text = "", color = C.Accent,
		size = UDim2.new(0.30, 0, 0.42, 0),
		position = UDim2.new(sc.ox, 0, line1, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
	})
	paidLabel.TextScaled = true
	paidLabel.Parent = summaryCard

	local selectionLabel = UITheme.label({
		name = "SelectionLabel", text = "", color = C.Positive,
		-- #21：左侧 0.36~0.64，右侧固定右锚 0.64~0.94，两组文字不再互相压住
		size = UDim2.new(0.28, 0, 0.42, 0),
		position = UDim2.new(0.36, 0, line1, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 4,
	})
	selectionLabel.TextScaled = true
	selectionLabel.Parent = summaryCard

	local spaceLabel = UITheme.label({
		name = "SpaceLabel", text = "", color = C.Text,
		size = UDim2.new(0.30, 0, 0.42, 0),
		position = UDim2.new(0.94, 0, line1, 0),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 16, zIndex = 4,
	})
	spaceLabel.TextScaled = true
	spaceLabel.Parent = summaryCard

	local statusLabel = UITheme.label({
		name = "StatusLabel", text = "", color = C.Negative,
		size = UDim2.new(0.5, 0, 0.028, 0),
		position = UDim2.new(margin, 0, top + 0.080, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 3,
	})
	statusLabel.TextScaled = true
	statusLabel.Parent = page

	-- 主体：左仓库格子 / 右保留清单
	local commitHeight = 0.062
	local commitY = 0.974
	local contentTop = top + 0.118
	local contentBottom = commitY - commitHeight - 0.022

	local leftWidth = 0.582
	local rightWidth = 0.358
	local colGap = 0.016
	local startX = margin - 0.012

	local gridCard = UIBuilder.card({
		name = "HaulGridCard", parent = page,
		size = UDim2.new(leftWidth, 0, contentBottom - contentTop, 0),
		position = UDim2.new(startX, 0, contentTop, 0),
		zIndex = 2,
	})

	local gridArea = UITheme.frame({
		name = "HaulGridArea", parent = gridCard,
		size = UDim2.new(0.965, 0, 0.95, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		color = C.Background,
		transparency = 1,
		zIndex = 3,
	})

	local listCard = UIBuilder.card({
		name = "HaulListCard", parent = page,
		size = UDim2.new(rightWidth, 0, contentBottom - contentTop, 0),
		position = UDim2.new(startX + leftWidth + colGap, 0, contentTop, 0),
		zIndex = 2,
	})

	local takeAllButton = UITheme.button({
		name = "HaulTakeAll", parent = listCard,
		text = Loc.get("HAUL_TAKE_ALL"), color = C.Accent, textColor = C.Background,
		size = UDim2.new(0.30, 0, 0.052, 0),
		position = UDim2.new(0.035, 0, 0.028, 0),
		maxTextSize = 15, zIndex = 4,
	})

	local revealAllButton = UITheme.button({
		name = "HaulRevealAll", parent = listCard,
		text = Loc.get("HAUL_REVEAL_ALL"), color = C.Gold, textColor = C.Background,
		size = UDim2.new(0.30, 0, 0.052, 0),
		position = UDim2.new(0.35, 0, 0.028, 0),
		maxTextSize = 15, zIndex = 4,
	})

	local clearButton = UITheme.button({
		name = "HaulClear", parent = listCard,
		text = Loc.get("INV_CLEAR"), color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.30, 0, 0.052, 0),
		position = UDim2.new(0.665, 0, 0.028, 0),
		maxTextSize = 15, zIndex = 4,
	})

	local scroll = UIBuilder.scrollList(listCard, {
		name = "HaulListScroll",
		size = UDim2.new(0.94, 0, 0.845, 0),
		position = UDim2.new(0.03, 0, 0.10, 0),
		anchorPoint = Vector2.new(0, 0),
		zIndex = 3,
	})

	local commitButton = UITheme.button({
		name = "CommitButton", text = Loc.get("HAUL_COMMIT", { "0" }),
		color = C.Positive, textColor = C.Background,
		size = UDim2.new(0.956, 0, commitHeight, 0),
		position = UDim2.new(0.5, 0, commitY, 0),
		anchorPoint = Vector2.new(0.5, 1), maxTextSize = 20, zIndex = 4,
	})
	commitButton.TextScaled = true
	commitButton.Parent = page

	-- 物品详情弹窗：复用 pageSkeleton 建好的那一个（elements.itemPopup），
	-- 这里再建一个会在清点页上留出两个同名 ItemPopupOverlay（zIndex 都是 70，其中一个永远隐藏）

	-- UITheme.frame / button 不会自动设 Parent，必须显式挂载
	gridArea.Parent = gridCard
	takeAllButton.Parent = listCard
	revealAllButton.Parent = listCard
	clearButton.Parent = listCard

	elements.haulTimer = haulTimer
	elements.paidLabel = paidLabel
	elements.selectionLabel = selectionLabel
	elements.spaceLabel = spaceLabel
	elements.statusLabel = statusLabel
	elements.gridArea = gridArea
	elements.gridCard = gridCard
	elements.listCard = listCard
	elements.listScroll = scroll
	elements.takeAllButton = takeAllButton
	elements.revealAllButton = revealAllButton
	elements.clearButton = clearButton
	elements.commitButton = commitButton
	return page, elements
end

function UIBuilder.buildInventoryPage(parent)
	local page, elements, top, bottom = pageSkeleton("InventoryPage", parent, { withPopups = true,
		title = Loc.get("INV_TITLE"),
		backText = Loc.get("BTN_BACK"),
		icon = ConfigAssets.MENU.Inventory,
	})

	-- 汇总条压到 0.062 高（1920×1080 下 67px）：把纵向空间让给下面的格子墙
	local summaryCard = UIBuilder.card({
		name = "SummaryCard", parent = page,
		size = UDim2.new(0.956, 0, 0.062, 0),
		position = UDim2.new(elements.layout.margin, 0, top, 0), zIndex = 3,
	})

	local slotsLabel = UITheme.label({
		name = "SlotsLabel", text = "", color = C.Text,
		-- #21：三段改成 0.055~0.335 / 0.345~0.645 / 右锚 0.655~0.955
		size = UDim2.new(0.28, 0, 0.4, 0),
		position = UDim2.new(0.055, 0, 0.3, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
	})
	slotsLabel.Parent = summaryCard

	local valueLabel = UITheme.label({
		name = "ValueLabel", text = "", color = C.Accent,
		size = UDim2.new(0.30, 0, 0.4, 0),
		position = UDim2.new(0.345, 0, 0.3, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
	})
	valueLabel.Parent = summaryCard

	local profitLabel = UITheme.label({
		name = "ProfitLabel", text = "", color = C.Positive,
		size = UDim2.new(0.30, 0, 0.4, 0),
		position = UDim2.new(0.955, 0, 0.3, 0),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 17, zIndex = 4,
	})
	profitLabel.Parent = summaryCard

	--[[ 工具栏：SORT / Locked: N / BULK SELL
	     barY 从 top+0.078 上提到 top+0.070、高度 0.052→0.046，
	     空出来的 0.014 全给下面的格子墙（工具栏底边 ≈0.314，格子墙顶边 0.322）]]
	local barY = top + 0.070
	local margin = elements.layout.margin
	local hintLabel = UITheme.label({
		name = "HintLabel", text = Loc.get("INV_TAP_FOR_DETAILS"), color = C.TextMuted,
		size = UDim2.new(0.33, 0, 0.046, 0),
		position = UDim2.new(margin, 0, barY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 4,
	})
	hintLabel.Parent = page

	local sortButton = UITheme.button({
		name = "SortButton", text = Loc.get("INV_SORT"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.14, 0, 0.046, 0),
		position = UDim2.new(0.36, 0, barY, 0),
		-- zIndex 高于 SortScrim(55)：面板打开时再点 SORT 可以直接收起
		maxTextSize = 13, zIndex = 58,
	})
	sortButton.Parent = page

	local lockedLabel = UITheme.label({
		name = "LockedLabel", text = Loc.get("INV_LOCKED_COUNT", { "0" }), color = C.TextMuted,
		size = UDim2.new(0.18, 0, 0.046, 0),
		position = UDim2.new(0.51, 0, barY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 4,
	})
	lockedLabel.Parent = page

	local bulkSellButton = UITheme.button({
		name = "BulkSellButton", text = Loc.get("INV_BULK_SELL"),
		color = C.Positive, textColor = C.Background,
		size = UDim2.new(0.19, 0, 0.046, 0),
		position = UDim2.new(0.978, 0, barY, 0),
		anchorPoint = Vector2.new(1, 0), maxTextSize = 14, zIndex = 4,
	})
	bulkSellButton.Parent = page

	--[[ 排序面板：SORT 点开，四行 = 四个排序键，每行两个方向按钮 ]]
	local sortScrim = UITheme.frame({
		name = "SortScrim", color = Color3.fromRGB(0, 0, 0),
		size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0, 0),
		transparency = 0.55, corner = false, zIndex = 55,
	})
	sortScrim.Visible = false
	sortScrim.Active = false
	sortScrim.Parent = page

	local sortHitArea = Instance.new("TextButton")
	sortHitArea.Name = "SortDismiss"
	sortHitArea.Text = ""
	sortHitArea.BackgroundTransparency = 1
	sortHitArea.Size = UDim2.fromScale(1, 1)
	sortHitArea.ZIndex = 56
	sortHitArea.Parent = sortScrim

	local sortPanel = UIBuilder.card({
		name = "SortPanel", parent = page,
		size = UDim2.new(0.40, 0, 0.46, 0),
		position = UDim2.new(0.36, 0, barY + 0.050, 0),
		accent = C.Accent, zIndex = 57,
	})
	sortPanel.Visible = false

	local sortTitle = UITheme.label({
		name = "SortTitle", text = Loc.get("INV_SORT_TITLE"), color = C.Accent,
		size = UDim2.new(0.9, 0, 0.10, 0),
		position = UDim2.new(0.05, 0, 0.03, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 58,
	})
	sortTitle.Parent = sortPanel

	local sortHint = UITheme.label({
		name = "SortHint", text = Loc.get("INV_SORT_HINT"), color = C.TextMuted,
		size = UDim2.new(0.9, 0, 0.08, 0),
		position = UDim2.new(0.05, 0, 0.115, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 58,
	})
	sortHint.Parent = sortPanel

	local sortRows = {}
	local sortKeys = {
		{ key = "quality", locKey = "INV_SORT_QUALITY" },
		{ key = "value", locKey = "INV_SORT_VALUE" },
		{ key = "integrity", locKey = "INV_SORT_INTEGRITY" },
		{ key = "slots", locKey = "INV_SORT_SLOTS" },
	}
	for index, spec in ipairs(sortKeys) do
		local rowY = 0.21 + (index - 1) * 0.185
		local rowLabel = UITheme.label({
			name = "SortKey_" .. spec.key, text = Loc.get(spec.locKey), color = C.Text,
			size = UDim2.new(0.38, 0, 0.15, 0),
			position = UDim2.new(0.05, 0, rowY, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 58,
		})
		rowLabel.Parent = sortPanel

		local ascButton = UITheme.button({
			name = "SortAsc_" .. spec.key, text = Loc.get("INV_SORT_ASC"),
			color = C.SurfaceHi, textColor = C.TextMuted,
			size = UDim2.new(0.27, 0, 0.155, 0),
			position = UDim2.new(0.44, 0, rowY, 0),
			maxTextSize = 11, zIndex = 58,
		})
		ascButton.Parent = sortPanel

		local descButton = UITheme.button({
			name = "SortDesc_" .. spec.key, text = Loc.get("INV_SORT_DESC"),
			color = C.SurfaceHi, textColor = C.TextMuted,
			size = UDim2.new(0.27, 0, 0.155, 0),
			position = UDim2.new(0.72, 0, rowY, 0),
			maxTextSize = 11, zIndex = 58,
		})
		descButton.Parent = sortPanel

		sortRows[spec.key] = { label = rowLabel, asc = ascButton, desc = descButton }
	end

	--[[ 任务 1：仓库式格子墙（和拍卖清点页左侧同一套 UI/WarehouseGrid）
	     · GridCard  宽 0.62（1920px 下 ≈ 1190px，居中），纵向吃满 gridTop→bottom
	     · GridArea  卡内 96.5% × 95.5%（≈1148×599px）的透明容器，交给 WarehouseGrid；
	                格子边长由它按 min(可用宽/列数, 可用高/行数) 自己算并居中
	     · 容量 → gridW × gridH 由 InventoryPage.gridDimsFor 推：
	                24→8×3 / 36→9×4 / 60→12×5（对齐 Config.Rooms.TIERS），
	                其它容量（如 95）走 cols=ceil(sqrt(cap*4/3)) / rows=ceil(cap/cols)
	     gridTop 0.322 ≈348px 与 toolbar 底边(0.314) 留 0.008 间隙；gridBottom 0.903 ≈975px ]]
	local gridWidthScale = 0.62
	local gridTop = top + 0.124
	local gridBottom = bottom
	local gridCard = UIBuilder.card({
		name = "GridCard", parent = page,
		size = UDim2.new(gridWidthScale, 0, math.max(0.2, gridBottom - gridTop), 0),
		position = UDim2.new(0.5, 0, gridTop, 0),
		anchorPoint = Vector2.new(0.5, 0),
		zIndex = 2,
	})

	local gridArea = UITheme.frame({
		name = "GridArea", color = C.Background,
		size = UDim2.new(0.965, 0, 0.955, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		transparency = 1, corner = false, zIndex = 3,
	})
	gridArea.Parent = gridCard

	--[[ 超容量兜底条：只在"真的有物品放不进格子墙"时出现（理论容量内不会发生），
	     出现时 GridCard 让出 0.108 给它，保证玩家不会看不到自己的东西。]]
	local overflowHeight = 0.108
	local overflowArea = UITheme.frame({
		name = "OverflowArea", color = C.Background,
		size = UDim2.new(gridWidthScale, 0, overflowHeight, 0),
		position = UDim2.new(0.5, 0, gridBottom, 0),
		anchorPoint = Vector2.new(0.5, 0),
		transparency = 1, corner = false, zIndex = 4,
	})
	overflowArea.Visible = false
	overflowArea.Parent = page

	-- 注意：这两个尺寸是相对 overflowArea（0.108 高 ≈117px）的比例，不是相对整页：
	-- 标题 0.17≈20px，列表 0.76≈89px（一行 createBulkRow 66px，可滚动）
	local overflowLabel = UITheme.label({
		name = "OverflowLabel", text = "", color = C.TextMuted,
		size = UDim2.new(1, 0, 0.17, 0),
		position = UDim2.new(0, 0, 0.03, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 5,
	})
	overflowLabel.Parent = overflowArea

	local overflowScroll = UIBuilder.scrollList(overflowArea, {
		name = "OverflowScroll",
		size = UDim2.new(1, 0, 0.76, 0),
		position = UDim2.new(0.5, 0, 0.21, 0),
		anchorPoint = Vector2.new(0.5, 0),
		zIndex = 5,
	})

	local emptyIcon = Instance.new("ImageLabel")
	emptyIcon.Name = "EmptyIcon"
	emptyIcon.BackgroundTransparency = 1
	emptyIcon.BorderSizePixel = 0
	emptyIcon.Image = ConfigAssets.UI.Crate or ""
	emptyIcon.ScaleType = Enum.ScaleType.Fit
	emptyIcon.Size = UDim2.fromOffset(92, 92)
	-- 空态图标/文字压在格子墙中心偏上（墙面 0.322~0.903，中心 0.6125）
	emptyIcon.Position = UDim2.new(0.5, 0, 0.60, 0)
	emptyIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyIcon.ZIndex = 6
	emptyIcon.Visible = false
	emptyIcon.Parent = page

	local emptyLabel = UITheme.label({
		name = "EmptyLabel", text = Loc.get("INV_EMPTY"), color = C.TextMuted,
		size = UDim2.new(0.6, 0, 0.06, 0),
		position = UDim2.new(0.5, 0, 0.69, 0),
		anchorPoint = Vector2.new(0.5, 0.5), wrapped = true, maxTextSize = 18, zIndex = 6,
	})
	emptyLabel.Parent = page

	-- 格子墙（任务 1）：控制器把 WarehouseGrid mount 到 GridArea 上，尺寸/装箱全在客户端算
	elements.gridCard = gridCard
	elements.gridArea = gridArea
	elements.gridTop = gridTop
	elements.gridBottom = gridBottom
	elements.gridWidthScale = gridWidthScale
	elements.overflowArea = overflowArea
	elements.overflowLabel = overflowLabel
	elements.overflowScroll = overflowScroll
	elements.overflowHeight = overflowHeight
	elements.slotsLabel = slotsLabel
	elements.valueLabel = valueLabel
	elements.profitLabel = profitLabel
	elements.emptyLabel = emptyLabel
	elements.emptyIcon = emptyIcon
	elements.hintLabel = hintLabel
	elements.bulkSellButton = bulkSellButton
	elements.sortButton = sortButton
	elements.sortPanel = sortPanel
	elements.sortScrim = sortScrim
	elements.sortDismiss = sortHitArea
	elements.sortRows = sortRows
	elements.sortTitle = sortTitle
	elements.sortHint = sortHint
	elements.lockedLabel = lockedLabel

	--[[ 二次确认弹窗（居中，覆盖整页）]]
	local confirmOverlay = UITheme.frame({
		name = "ConfirmOverlay", color = Color3.fromRGB(0, 0, 0),
		size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0, 0),
		transparency = 0.45, corner = false, zIndex = 60,
	})
	confirmOverlay.Visible = false
	confirmOverlay.Parent = page
	confirmOverlay.Active = true

	local dialog = UIBuilder.card({
		name = "ConfirmDialog", parent = confirmOverlay,
		size = UDim2.new(0.42, 0, 0.34, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5), accent = C.Positive, zIndex = 61,
	})

	local confirmTitle = UITheme.label({
		name = "ConfirmTitle", text = "", color = C.Positive,
		size = UDim2.new(0.86, 0, 0.18, 0),
		position = UDim2.new(0.07, 0, 0.10, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 20, zIndex = 62,
	})
	confirmTitle.Parent = dialog

	local confirmBody = UITheme.label({
		name = "ConfirmBody", text = "", color = C.Text,
		size = UDim2.new(0.86, 0, 0.24, 0),
		position = UDim2.new(0.07, 0, 0.32, 0),
		xAlign = Enum.TextXAlignment.Left, wrapped = true, maxTextSize = 15, zIndex = 62,
	})
	confirmBody.Parent = dialog

	local confirmYes = UITheme.button({
		name = "ConfirmYes", text = Loc.get("INV_CONFIRM_YES"),
		color = C.Positive, textColor = C.Background,
		size = UDim2.new(0.4, 0, 0.2, 0),
		position = UDim2.new(0.07, 0, 0.7, 0), maxTextSize = 16, zIndex = 62,
	})
	confirmYes.Parent = dialog

	local confirmNo = UITheme.button({
		name = "ConfirmNo", text = Loc.get("INV_CONFIRM_NO"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.4, 0, 0.2, 0),
		position = UDim2.new(0.53, 0, 0.7, 0), maxTextSize = 16, zIndex = 62,
	})
	confirmNo.Parent = dialog

	elements.confirmOverlay = confirmOverlay
	elements.confirmTitle = confirmTitle
	elements.confirmBody = confirmBody
	elements.confirmYes = confirmYes
	elements.confirmNo = confirmNo
	return page, elements
end

-- ================= 商城 =================
function UIBuilder.buildShopPage(parent)
	local page, elements, top, bottom = pageSkeleton("ShopPage", parent, {
		title = Loc.get("SHOP_TITLE"),
		subtitle = Loc.get("SHOP_SUBTITLE"),
		backText = Loc.get("BTN_BACK"),
		icon = ConfigAssets.MENU.Shop,
	})
	local margin = elements.layout.margin

	-- 左侧标签 / 右侧内容
	local railW = 0.205
	local gapW = 0.014
	local railX = margin
	local contentX = railX + railW + gapW
	local contentW = 0.978 - contentX
	local bodyTop = top + 0.018
	local bodyH = math.max(0.24, bottom - bodyTop - 0.012)

	local tabButtons = {}
	local tabPanels = {}
	local tabH = 0.086
	local tabGap = 0.011
	local cursorY = bodyTop

	for _, module in ipairs(Config.Shop.MODULES) do
		local id = module.id
		local isOpen = module.status == "open"
		local button = UITheme.button({
			name = "Tab_" .. tostring(id),
			text = Loc.get(module.nameKey),
			color = isOpen and C.SurfaceHi or C.Surface,
			textColor = isOpen and C.Text or C.TextDim,
			size = UDim2.new(railW, 0, tabH, 0),
			position = UDim2.new(railX, 0, cursorY, 0),
			maxTextSize = 15, zIndex = 3,
		})
		button.Parent = page
		cursorY = cursorY + tabH + tabGap

		local panel = UITheme.frame({
			name = "Panel_" .. tostring(id), color = C.Surface,
			size = UDim2.new(contentW, 0, bodyH, 0),
			position = UDim2.new(contentX, 0, bodyTop, 0),
			cornerRadius = UDim.new(0, 16), stroke = true,
			strokeColor = C.Outline, zIndex = 2,
		})
		panel.Visible = false
		panel.Parent = page

		local panelTitle = UITheme.label({
			name = "PanelTitle", text = Loc.get(module.nameKey), color = C.Gold,
			size = UDim2.new(0.88, 0, 0.06, 0),
			position = UDim2.new(0.06, 0, 0.045, 0),
			xAlign = Enum.TextXAlignment.Left, maxTextSize = 20, zIndex = 3,
		})
		panelTitle.Parent = panel

		local panelDesc = UITheme.label({
			name = "PanelDesc", text = Loc.get(module.descKey), color = C.TextMuted,
			size = UDim2.new(0.88, 0, 0.05, 0),
			position = UDim2.new(0.06, 0, 0.11, 0),
			xAlign = Enum.TextXAlignment.Left, wrapped = true, maxTextSize = 14, zIndex = 3,
		})
		panelDesc.Parent = panel

		if isOpen then
			local upgradeCard = UIBuilder.card({
				name = "UpgradeCard", parent = panel,
				size = UDim2.new(0.88, 0, 0.34, 0),
				position = UDim2.new(0.06, 0, 0.19, 0),
				accent = C.Gold, strokeColor = C.Gold, zIndex = 3,
			})
			local uc = Cursor.new(0.07, 0.10)
			local upgradeTitle = UITheme.label({
				name = "UpgradeTitle", text = Loc.get("SHOP_UPGRADE_TITLE"), color = C.Gold,
				size = UDim2.new(0.86, 0, 0.16, 0),
				position = UDim2.new(uc.ox, 0, uc:nextY(0.16, 0.02), 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
			})
			upgradeTitle.Parent = upgradeCard
			local upgradeLevel = UITheme.label({
				name = "UpgradeLevel", text = "", color = C.Text,
				size = UDim2.new(0.86, 0, 0.16, 0),
				position = UDim2.new(uc.ox, 0, uc:nextY(0.16, 0.03), 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
			})
			upgradeLevel.Parent = upgradeCard
			local upgradeButton = UITheme.button({
				name = "UpgradeButton", text = Loc.get("SHOP_UPGRADE_BUY", { "10,000" }),
				color = C.Gold, textColor = C.Background,
				size = UDim2.new(0.86, 0, 0.20, 0),
				position = UDim2.new(0.07, 0, uc:nextY(0.20, 0.06), 0),
				maxTextSize = 17, zIndex = 4,
			})
			upgradeButton.Parent = upgradeCard
			elements.upgradeTitle = upgradeTitle
			elements.upgradeLevel = upgradeLevel
			elements.upgradeButton = upgradeButton
			elements.upgradeDesc = panelDesc
		elseif id == "characters" then
			--[[ 角色卡片网格：每张卡只有立绘 / 名字 / 按钮三样东西，点击整卡打开详情弹窗。
				 视口由 ShopPage 按可见性挂载（最多 6 个），没挂上的卡片只剩纯色块 + 名字，滚进视野再挂。 ]]
			local hintLabel = UITheme.label({
				name = "CharacterHint", text = Loc.get("SHOP_CHARACTERS_HINT"), color = C.TextMuted,
				size = UDim2.new(0.88, 0, 0.034, 0),
				position = UDim2.new(0.06, 0, 0.168, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 13, zIndex = 3,
			})
			hintLabel.Parent = panel

			-- 物品栏同款 gridList：自适应格子宽，窗口缩放时重算；3 列
			local scroll = UIBuilder.gridList(panel, {
				name = "CharacterScroll",
				size = UDim2.new(0.92, 0, 0.72, 0),
				position = UDim2.new(0.5, 0, 0.206, 0),
				anchorPoint = Vector2.new(0.5, 0),
				cellSize = UDim2.fromScale(0.3, 0.24),
				columns = 3,
				adaptive = true,
				aspect = 0.8,
				maxCellHeight = 420,
				gapPx = 10,
				zIndex = 3,
			})

			local cards = {}
			for cardIndex, entry in ipairs(Config.Characters.LIST) do
				local card = UITheme.frame({
					name = "CharacterCard_" .. tostring(entry.id), color = C.SurfaceAlt,
					size = UDim2.fromScale(1, 1),
					cornerRadius = Config.UI.CORNER_RADIUS, stroke = true,
					strokeColor = C.Outline, zIndex = 3,
				})
				card.LayoutOrder = cardIndex
				card.Parent = scroll

				-- 立绘底：没挂视口时它就是"纯色块 + 名字"里的纯色块，挂上后角色画在它上面
				local art = UITheme.frame({
					name = "Art", color = C.SurfaceHi,
					size = UDim2.new(0.40, 0, 0.84, 0),
					position = UDim2.new(0.03, 0, 0.08, 0),
					cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 4,
				})
				art.ClipsDescendants = true
				art.Parent = card

				local cardViewport = Instance.new("ViewportFrame")
				cardViewport.Name = "CardViewport"
				cardViewport.BackgroundTransparency = 1
				cardViewport.BorderSizePixel = 0
				cardViewport.Size = UDim2.fromScale(1, 1)
				cardViewport.ZIndex = 5
				cardViewport.Parent = art

				local nameLabel = UITheme.label({
					name = "Name", text = Loc.get(entry.nameKey), color = C.Text,
					size = UDim2.new(0.51, 0, 0.15, 0),
					position = UDim2.new(0.455, 0, 0.265, 0),
					xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 5,
				})
				nameLabel.Parent = card

				local stateButton = UITheme.button({
					name = "State", text = Loc.get("SHOP_CHARACTERS_SOON"),
					color = C.Surface, textColor = C.TextDim,
					size = UDim2.new(0.51, 0, 0.20, 0),
					position = UDim2.new(0.455, 0, 0.53, 0),
					maxTextSize = 13, zIndex = 7,
				})
				-- 视觉禁用：AutoButtonColor=false 点击不闪；Active 由 ShopPage 按拥有状态切换
				-- （未拥有可点，只弹"即将推出"；已拥有 Active=false，点击穿透到整卡热区）
				stateButton.AutoButtonColor = false
				stateButton.Parent = card

				-- 整卡热区：盖住立绘与空白，点击 = 打开详情；按钮 zIndex 更高，点按钮走提示
				local hit = Instance.new("TextButton")
				hit.Name = "CardHit"
				hit.Text = ""
				hit.BackgroundTransparency = 1
				hit.BorderSizePixel = 0
				hit.AutoButtonColor = false
				hit.Size = UDim2.fromScale(1, 1)
				hit.ZIndex = 6
				hit.Parent = card

				cards[entry.id] = {
					id = entry.id, entry = entry,
					root = card, art = art, viewport = cardViewport,
					nameLabel = nameLabel, button = stateButton, hit = hit,
				}
			end

			elements.characterCards = cards
			elements.characterScroll = scroll
			elements.characterHint = hintLabel

			--[[ 详情弹窗：布局对齐 CharacterPage —— 左大视口 + 右名称 / 描述 / 技能 / 属性 / 按钮。
				 遮罩只拦输入不关闭（防误触），只有右上角 X 关闭；关闭时由 ShopPage 销毁视口。 ]]
			local detailOverlay = UITheme.frame({
				name = "CharacterDetailOverlay", color = Color3.fromRGB(0, 0, 0),
				size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0, 0),
				transparency = 0.45, corner = false, zIndex = 60,
			})
			detailOverlay.Visible = false
			detailOverlay.Active = true
			detailOverlay.Parent = page

			local detailCard = UIBuilder.card({
				name = "CharacterDetailCard", parent = detailOverlay,
				size = UDim2.new(0.74, 0, 0.80, 0),
				position = UDim2.fromScale(0.5, 0.5),
				anchorPoint = Vector2.new(0.5, 0.5),
				accent = C.Npc, zIndex = 61,
			})

			local detailPortrait = UITheme.frame({
				name = "DetailPortrait", color = C.SurfaceHi,
				size = UDim2.new(0.34, 0, 0.80, 0),
				position = UDim2.new(0.03, 0, 0.06, 0),
				cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 62,
			})
			detailPortrait.ClipsDescendants = true
			detailPortrait.Parent = detailCard

			local detailViewport = Instance.new("ViewportFrame")
			detailViewport.Name = "DetailViewport"
			detailViewport.BackgroundTransparency = 1
			detailViewport.BorderSizePixel = 0
			detailViewport.Size = UDim2.fromScale(0.96, 0.96)
			detailViewport.Position = UDim2.fromScale(0.5, 0.5)
			detailViewport.AnchorPoint = Vector2.new(0.5, 0.5)
			detailViewport.ZIndex = 63
			detailViewport.Parent = detailPortrait

			local detailClose = UITheme.button({
				name = "DetailClose", text = Loc.get("SHOP_CHARACTERS_CLOSE"),
				color = C.SurfaceHi, textColor = C.Text,
				size = UDim2.fromOffset(36, 36),
				position = UDim2.new(1, -14, 0, 12),
				anchorPoint = Vector2.new(1, 0),
				cornerRadius = UDim.new(1, 0), maxTextSize = 18, zIndex = 66,
			})
			detailClose.Parent = detailCard

			local detailName = UITheme.label({
				name = "DetailName", text = Loc.get("CHARACTER_BACON_NAME"), color = C.Text,
				size = UDim2.new(0.575, 0, 0.10, 0),
				position = UDim2.new(0.395, 0, 0.075, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 28, zIndex = 63,
			})
			detailName.Parent = detailCard

			local detailDesc = UITheme.label({
				name = "DetailDesc", text = "", color = C.TextMuted,
				size = UDim2.new(0.575, 0, 0.19, 0),
				position = UDim2.new(0.395, 0, 0.185, 0),
				xAlign = Enum.TextXAlignment.Left, yAlign = Enum.TextYAlignment.Top,
				wrapped = true, maxTextSize = 15, zIndex = 63,
			})
			detailDesc.Parent = detailCard

			local detailSkillTitle = UITheme.label({
				name = "DetailSkillTitle", text = Loc.get("SHOP_CHARACTERS_SKILL"), color = C.Positive,
				size = UDim2.new(0.575, 0, 0.055, 0),
				position = UDim2.new(0.395, 0, 0.39, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 63,
			})
			detailSkillTitle.Parent = detailCard

			local detailSkillBox = UITheme.frame({
				name = "DetailSkillBox", color = C.SurfaceHi,
				size = UDim2.new(0.50, 0, 0.085, 0),
				position = UDim2.new(0.395, 0, 0.452, 0),
				cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 63,
			})
			detailSkillBox.Parent = detailCard

			local detailSkillValue = UITheme.label({
				name = "DetailSkillValue", text = Loc.get("SHOP_CHARACTERS_SOON"), color = C.TextDim,
				size = UDim2.fromScale(0.9, 0.8),
				position = UDim2.fromScale(0.5, 0.5),
				anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 14, zIndex = 64,
			})
			detailSkillValue.Parent = detailSkillBox

			-- 属性三联：与角色页一致的静态展示（Level / Luck / Slots）
			local detailStats = {}
			local detailStatKeys = { "Level", "Luck", "Slots" }
			local detailStatCaptions = { Level = "STAT_LEVEL", Luck = "STAT_LUCK", Slots = "STAT_SLOTS" }
			local detailStatW = 0.18
			for statIndex, statKey in ipairs(detailStatKeys) do
				local tileX = 0.395 + (statIndex - 1) * (detailStatW + 0.012)
				local tile = UITheme.frame({
					name = "DetailStat" .. statKey, color = C.SurfaceAlt,
					size = UDim2.new(detailStatW, 0, 0.18, 0),
					position = UDim2.new(tileX, 0, 0.585, 0),
					cornerRadius = Config.UI.CORNER_RADIUS, zIndex = 63,
				})
				tile.Parent = detailCard

				local valueLabel = UITheme.label({
					name = "Value", text = "-", color = C.Accent,
					size = UDim2.new(0.9, 0, 0.52, 0),
					position = UDim2.new(0.5, 0, 0.10, 0),
					anchorPoint = Vector2.new(0.5, 0), maxTextSize = 24, zIndex = 64,
				})
				valueLabel.Parent = tile

				local captionLabel = UITheme.label({
					name = "Caption", text = Loc.get(detailStatCaptions[statKey]), color = C.TextMuted,
					size = UDim2.new(0.9, 0, 0.28, 0),
					position = UDim2.new(0.5, 0, 0.64, 0),
					anchorPoint = Vector2.new(0.5, 0), maxTextSize = 13, zIndex = 64,
				})
				captionLabel.Parent = tile

				detailStats[statKey] = valueLabel
			end

			-- #12：性格/加成还没实装，这行字先说明三联是你当前的数据
			local detailStatsNote = UITheme.label({
				name = "DetailStatsNote", text = Loc.get("SHOP_CHARACTERS_STATS_NOTE"), color = C.TextMuted,
				size = UDim2.new(0.575, 0, 0.045, 0),
				position = UDim2.new(0.395, 0, 0.775, 0),
				xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 63,
			})
			detailStatsNote.Parent = detailCard

			local detailButton = UITheme.button({
				name = "DetailAction", text = Loc.get("SHOP_CHARACTERS_SOON"),
				color = C.SurfaceHi, textColor = C.TextDim,
				size = UDim2.new(0.575, 0, 0.10, 0),
				position = UDim2.new(0.395, 0, 0.825, 0),
				maxTextSize = 16, zIndex = 63,
			})
			detailButton.AutoButtonColor = false
			detailButton.Parent = detailCard

			elements.characterDetail = {
				overlay = detailOverlay,
				card = detailCard,
				portrait = detailPortrait,
				viewport = detailViewport,
				closeButton = detailClose,
				nameLabel = detailName,
				descLabel = detailDesc,
				skillLabel = detailSkillTitle,
				skillValue = detailSkillValue,
				statLevel = detailStats.Level,
				statLuck = detailStats.Luck,
				statSlots = detailStats.Slots,
				statsNote = detailStatsNote,
				button = detailButton,
			}
		else
			local soonCard = UIBuilder.card({
				name = "SoonCard", parent = panel,
				size = UDim2.new(0.88, 0, 0.30, 0),
				position = UDim2.new(0.06, 0, 0.22, 0),
				accent = C.Outline, zIndex = 3,
			})
			local soonLabel = UITheme.label({
				name = "SoonLabel", text = Loc.get("SHOP_SOON_TITLE"), color = C.TextDim,
				size = UDim2.new(0.86, 0, 0.3, 0),
				position = UDim2.new(0.07, 0, 0.35, 0), maxTextSize = 22, zIndex = 4,
			})
			soonLabel.Parent = soonCard
		end

		tabButtons[id] = button
		tabPanels[id] = panel
	end

	elements.tabButtons = tabButtons
	elements.tabPanels = tabPanels
	return page, elements
end
function UIBuilder.createSlider(parent, props)
	local row = UITheme.frame({
		name = props.name or "SliderRow", color = C.Surface,
		size = props.size or UDim2.new(1, 0, 0.13, 0),
		position = props.position or UDim2.fromScale(0, 0),
		anchorPoint = props.anchorPoint, zIndex = 3,
	})
	row.Parent = parent

	local rowCorner = Instance.new("UICorner")
	rowCorner.CornerRadius = Config.UI.CORNER_RADIUS
	rowCorner.Parent = row
	local rowStroke = Instance.new("UIStroke")
	rowStroke.Color = C.Outline
	rowStroke.Thickness = 1
	rowStroke.Parent = row

	-- 单行布局：标签 / [-] / 轨道 / [+] / 数值，五段互不重叠
	local label = UITheme.label({
		name = "Label", text = props.label or "", color = C.Text,
		size = UDim2.new(0.22, 0, 0.7, 0),
		position = UDim2.new(0.03, 0, 0.15, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
	})
	label.Parent = row

	-- #22：± 按钮改成固定 44px（Config.UI.MIN_TOUCH_SIZE），原来 0.055 宽在手机上只有 ~18px
	local touchW = Config.UI.MIN_TOUCH_SIZE or 44
	local minusButton = UITheme.button({
		name = "Minus", text = "-", color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0, touchW, 0.56, 0),
		position = UDim2.new(0.265, 0, 0.22, 0),
		cornerRadius = UDim.new(0.25, 0), maxTextSize = 20, zIndex = 5,
	})
	minusButton.Parent = row

	local track = UITheme.button({
		name = "Track", text = "", color = C.SurfaceHi,
		size = UDim2.new(0.27, 0, 0.28, 0),
		position = UDim2.new(0.42, 0, 0.36, 0),
		cornerRadius = UDim.new(1, 0), zIndex = 5,
	})
	track.Parent = row

	local fill = UITheme.frame({
		name = "Fill", color = C.AccentAlt,
		size = UDim2.fromScale(1, 1),
		cornerRadius = UDim.new(1, 0), zIndex = 6,
	})
	fill.Parent = track

	local plusButton = UITheme.button({
		name = "Plus", text = "+", color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0, touchW, 0.56, 0),
		position = UDim2.new(0.705, 0, 0.22, 0),
		cornerRadius = UDim.new(0.25, 0), maxTextSize = 20, zIndex = 5,
	})
	plusButton.Parent = row

	local valueLabel = UITheme.label({
		name = "ValueLabel", text = "100%", color = C.Accent,
		size = UDim2.new(0.14, 0, 0.7, 0),
		position = UDim2.new(0.985, 0, 0.15, 0),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 17, zIndex = 4,
	})
	valueLabel.Parent = row

	return {
		row = row, track = track, fill = fill, label = label,
		valueLabel = valueLabel, minusButton = minusButton, plusButton = plusButton,
		value = props.value or 100,
	}
end

function UIBuilder.buildSettingsPage(parent)
	local page, elements, top = pageSkeleton("SettingsPage", parent, {
		title = Loc.get("SETTINGS_TITLE"),
		backText = Loc.get("BTN_BACK"),
		icon = ConfigAssets.MENU.Settings,
	})
	local margin = elements.layout.margin

	local cursor = Cursor.new(margin, top)
	local sliderH = 0.13
	local gap = 0.022

	local sfxSlider = UIBuilder.createSlider(page, {
		name = "SfxSlider", label = Loc.get("SETTINGS_SFX"),
		size = UDim2.new(0.956, 0, sliderH, 0),
		position = UDim2.new(0, 0, cursor:nextY(sliderH, gap), 0), value = 70,
	})

	local musicSlider = UIBuilder.createSlider(page, {
		name = "MusicSlider", label = Loc.get("SETTINGS_MUSIC"),
		size = UDim2.new(0.956, 0, sliderH, 0),
		position = UDim2.new(0, 0, cursor:nextY(sliderH, gap), 0), value = 50,
	})

	local muteButton = UITheme.button({
		name = "MuteButton", text = Loc.get("SETTINGS_MUTE"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.956, 0, 0.085, 0),
		position = UDim2.new(0, 0, cursor:nextY(0.085, gap), 0),
		maxTextSize = 18, zIndex = 4,
	})
	muteButton.Parent = page

	local changelogCard = UIBuilder.card({
		name = "ChangelogCard", parent = page,
		size = UDim2.new(0.956, 0, 0.30, 0),
		position = UDim2.new(margin, 0, cursor:nextY(0.30, 0), 0),
		accent = C.AccentAlt, zIndex = 3,
	})

	local clc = Cursor.new(0.055, 0.10)
	local changelogTitle = UITheme.label({
		name = "ChangelogTitle", text = Loc.get("SETTINGS_CHANGELOG"), color = C.Text,
		size = UDim2.new(0.8, 0, 0.13, 0),
		position = UDim2.new(clc.ox, 0, clc:nextY(0.13, 0.03), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 4,
	})
	changelogTitle.Parent = changelogCard

	local changelogBody = UITheme.label({
		name = "ChangelogBody",
		text = table.concat({
			string.format("v%s", Config.VERSION),
			"",
			"  -  Warehouse grid bidding (24 / 36 / 60 cells)",
			"  -  Pick what to keep after winning",
			"  -  AI-generated item icons",
			"  -  Bacon Hair default character",
		}, "\n"),
		color = C.TextDim,
		size = UDim2.new(0.9, 0, 0.68, 0),
		position = UDim2.new(clc.ox, 0, clc:nextY(0.68, 0), 0),
		xAlign = Enum.TextXAlignment.Left,
		yAlign = Enum.TextYAlignment.Top,
		wrapped = true, maxTextSize = 15, zIndex = 4,
	})
	changelogBody.Parent = changelogCard

	elements.sfxSlider = sfxSlider
	elements.musicSlider = musicSlider
	elements.muteButton = muteButton
	elements.changelogTitle = changelogTitle
	elements.changelogBody = changelogBody
	return page, elements
end

-- ================= 结算 =================
function UIBuilder.buildResultPage(parent)
	local page, elements, top = pageSkeleton("ResultPage", parent, { contentGap = 0.03 })

	local card = UIBuilder.card({
		name = "ResultCard", parent = page,
		size = UDim2.new(0.60, 0, 0.66, 0),
		position = UDim2.new(0.025, 0, math.min(0.86, top + 0.06), 0),
		anchorPoint = Vector2.new(0, 0), zIndex = 3,
	})

	local banner = UITheme.frame({
		name = "Banner", color = C.SurfaceAlt,
		size = UDim2.new(0.92, 0, 0.115, 0),
		position = UDim2.new(0.5, 0, 0.035, 0),
		anchorPoint = Vector2.new(0.5, 0),
		cornerRadius = Config.UI.CORNER_RADIUS, zIndex = 4,
	})
	banner.Parent = card

	local outcomeLabel = UITheme.label({
		name = "OutcomeLabel", text = "", color = C.Positive,
		size = UDim2.new(0.9, 0, 0.6, 0),
		position = UDim2.new(0.5, 0, 0.5, 0),
		anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 26, zIndex = 5,
	})
	outcomeLabel.Parent = banner

	-- 单一游标纵向流，任何一个元素都不会和下一个重叠
	local c = Cursor.new(0.06, 0.175)

	local qualityY = c:nextY(0.125, 0.018)
	local qualityTile = UITheme.frame({
		name = "QualityTile", color = C.Text,
		size = UDim2.new(0.115, 0, 0.125, 0),
		position = UDim2.new(c.ox, 0, qualityY, 0),
		cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 4,
	})
	qualityTile.Parent = card

	local initialLabel = UITheme.label({
		name = "Initial", text = "?", color = C.Background,
		size = UDim2.fromScale(0.76, 0.76),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 22, zIndex = 6,
	})
	initialLabel.Parent = qualityTile

	local outcomeIcon = Instance.new("ImageLabel")
	outcomeIcon.Name = "OutcomeIcon"
	outcomeIcon.BackgroundTransparency = 1
	outcomeIcon.BorderSizePixel = 0
	outcomeIcon.ScaleType = Enum.ScaleType.Fit
	outcomeIcon.Size = UDim2.fromScale(0.78, 0.78)
	outcomeIcon.Position = UDim2.fromScale(0.5, 0.5)
	outcomeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	outcomeIcon.ZIndex = 6
	outcomeIcon.Visible = false
	outcomeIcon.Parent = qualityTile

	local qualityText = UITheme.label({
		name = "QualityText", text = "", color = C.Text,
		size = UDim2.new(0.6, 0, 0.125, 0),
		position = UDim2.new(0.195, 0, qualityY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 4,
	})
	qualityText.Parent = card

	local itemNameY = c:nextY(0.075, 0.008)
	local itemName = UITheme.label({
		name = "ItemName", text = "", color = C.Text,
		size = UDim2.new(0.84, 0, 0.075, 0),
		position = UDim2.new(0.195, 0, itemNameY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 4,
	})
	itemName.Parent = card

	local detailY = c:nextY(0.085, 0.012)
	local detailLabel = UITheme.label({
		name = "DetailLabel", text = "", color = C.TextMuted,
		size = UDim2.new(0.86, 0, 0.085, 0),
		position = UDim2.new(c.ox, 0, detailY, 0),
		xAlign = Enum.TextXAlignment.Left, wrapped = true, maxTextSize = 15, zIndex = 4,
	})
	detailLabel.Parent = card

	local priceY = c:nextY(0.075, 0.012)
	local finalPriceLabel = UITheme.label({
		name = "FinalPriceLabel", text = "", color = C.Accent,
		size = UDim2.new(0.86, 0, 0.075, 0),
		position = UDim2.new(c.ox, 0, priceY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 18, zIndex = 4,
	})
	finalPriceLabel.Parent = card

	local profitY = c:nextY(0.075, 0.012)
	local profitPill, profitText = UIBuilder.pill(card, {
		name = "ProfitPill", text = "", color = C.SurfaceHi, textColor = C.Positive,
		size = UDim2.new(0.44, 0, 0.075, 0),
		position = UDim2.new(c.ox, 0, profitY, 0), zIndex = 4,
	})

	local chargeY = c:nextY(0.06, 0.010)
	local chargeLabel = UITheme.label({
		name = "ChargeLabel", text = "", color = C.Accent,
		size = UDim2.new(0.86, 0, 0.06, 0),
		position = UDim2.new(c.ox, 0, chargeY, 0),
		xAlign = Enum.TextXAlignment.Left, wrapped = true, maxTextSize = 15, zIndex = 4,
	})
	chargeLabel.Parent = card

	local xpY = c:nextY(0.055, 0)
	local xpLabel = UITheme.label({
		name = "XpLabel", text = "", color = C.AccentAlt,
		size = UDim2.new(0.86, 0, 0.055, 0),
		position = UDim2.new(c.ox, 0, xpY, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 15, zIndex = 4,
	})
	xpLabel.Parent = card

	local backRoomButton = UITheme.button({
		name = "BackRoomButton", text = Loc.get("RESULT_BACK_ROOM"),
		color = C.AccentAlt, size = UDim2.new(0.43, 0, 0.085, 0),
		position = UDim2.new(0.05, 0, 0.885, 0), maxTextSize = 17, zIndex = 5,
	})
	backRoomButton.Parent = card

	local backMenuButton = UITheme.button({
		name = "BackMenuButton", text = Loc.get("RESULT_BACK_LOBBY"),
		color = C.SurfaceHi, textColor = C.Text,
		size = UDim2.new(0.43, 0, 0.085, 0),
		position = UDim2.new(0.52, 0, 0.885, 0), maxTextSize = 17, zIndex = 5,
	})
	backMenuButton.Parent = card

	elements.qualityTile = qualityTile
	elements.initialLabel = initialLabel
	elements.outcomeIcon = outcomeIcon
	elements.qualityText = qualityText
	elements.itemName = itemName
	elements.outcomeLabel = outcomeLabel
	elements.finalPriceLabel = finalPriceLabel
	elements.profitPill = profitPill
	elements.profitText = profitText
	elements.detailLabel = detailLabel
	elements.chargeLabel = chargeLabel
	elements.xpLabel = xpLabel
	elements.backRoomButton = backRoomButton
	elements.backMenuButton = backMenuButton

	-- 右侧角色栏：结算时播放 win / lose 动作
	local charCard = UIBuilder.card({
		name = "ResultCharCard", parent = page,
		size = UDim2.new(0.30, 0, 0.66, 0),
		position = UDim2.new(0.975, 0, math.min(0.86, top + 0.06), 0),
		anchorPoint = Vector2.new(1, 0), zIndex = 3,
	})
	local charViewport = Instance.new("ViewportFrame")
	charViewport.Name = "ResultCharViewport"
	charViewport.BackgroundTransparency = 1
	charViewport.BorderSizePixel = 0
	charViewport.Size = UDim2.new(0.9, 0, 0.84, 0)
	charViewport.Position = UDim2.new(0.5, 0, 0.46, 0)
	charViewport.AnchorPoint = Vector2.new(0.5, 0.5)
	charViewport.ZIndex = 4
	charViewport.Parent = charCard

	local charCaption = UITheme.label({
		name = "CharCaption", text = "", color = C.TextMuted,
		size = UDim2.new(0.86, 0, 0.07, 0),
		position = UDim2.new(0.07, 0, 0.90, 0),
		xAlign = Enum.TextXAlignment.Center, maxTextSize = 15, zIndex = 5,
	})
	charCaption.Parent = charCard

	elements.charCard = charCard
	elements.charViewport = charViewport
	elements.charCaption = charCaption
	return page, elements
end

-- ================= 角色 =================
function UIBuilder.buildCharacterPage(parent)
	local page, elements, top = pageSkeleton("CharacterPage", parent, {
		title = Loc.get("CHAR_TITLE"),
		backText = Loc.get("BTN_BACK"),
		icon = ConfigAssets.MENU.Character,
	})

	-- 角色选择条：左到右排列，锁定的角色也能点开预览
	local chips = {}
	local chipW = 0.175
	local chipGap = 0.012
	local chipTop = top + 0.012
	for index, entry in ipairs(Config.Characters.LIST) do
		local button = UITheme.button({
			name = "Chip_" .. tostring(entry.id),
			text = Loc.get(entry.nameKey),
			color = C.Surface,
			textColor = entry.locked and C.TextDim or C.Text,
			size = UDim2.new(chipW, 0, 0.078, 0),
			position = UDim2.new(0.5 - (2 * chipW + chipGap) / 2 + (index - 1) * (chipW + chipGap), 0, chipTop, 0),
			maxTextSize = 15, zIndex = 4,
		})
		button.Parent = page
		chips[entry.id] = button
	end

	-- 卡片撑满剩余高度，避免上下大片留白
	local cardTop = top + 0.108
	local cardHeight = 0.572
	local card = UIBuilder.card({
		name = "CharacterCard", parent = page,
		size = UDim2.new(0.78, 0, cardHeight, 0),
		position = UDim2.new(0.5, 0, cardTop, 0),
		anchorPoint = Vector2.new(0.5, 0),
		accent = C.Npc, strokeColor = C.Npc, zIndex = 3,
	})

	local portrait = UITheme.frame({
		name = "Portrait", color = C.SurfaceHi,
		size = UDim2.new(0.30, 0, 0.80, 0),
		position = UDim2.new(0.04, 0, 0.10, 0),
		cornerRadius = Config.UI.CORNER_RADIUS_SMALL, zIndex = 4,
	})
	portrait.Parent = card

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "CharacterViewport"
	viewport.BackgroundTransparency = 1
	viewport.Size = UDim2.fromScale(0.94, 0.94)
	viewport.Position = UDim2.fromScale(0.5, 0.5)
	viewport.AnchorPoint = Vector2.new(0.5, 0.5)
	viewport.Ambient = Color3.fromRGB(160, 168, 190)
	viewport.LightColor = Color3.fromRGB(255, 250, 240)
	viewport.LightDirection = Vector3.new(-0.4, -0.9, -0.6)
	viewport.ZIndex = 5
	viewport.Parent = portrait

	local viewCamera = Instance.new("Camera")
	viewCamera.FieldOfView = 30
	viewCamera.Parent = viewport
	viewport.CurrentCamera = viewCamera

	local portraitInitial = UITheme.label({
		name = "Initial", text = "", color = C.Npc,
		size = UDim2.fromScale(0.6, 0.6),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 40, zIndex = 6,
	})
	portraitInitial.Parent = portrait

	-- 右侧信息
	local c = Cursor.new(0.36, 0.10)
	local charName = UITheme.label({
		name = "CharName", text = Loc.get("CHARACTER_BACON_NAME"), color = C.Text,
		size = UDim2.new(0.58, 0, 0.13, 0),
		position = UDim2.new(c.ox, 0, c:nextY(0.13, 0.03), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 26, zIndex = 4,
	})
	charName.Parent = card

	local charDesc = UITheme.label({
		name = "CharDesc", text = Loc.get("CHAR_DEFAULT_DESC"), color = C.TextMuted,
		size = UDim2.new(0.58, 0, 0.16, 0),
		position = UDim2.new(c.ox, 0, c:nextY(0.16, 0.03), 0),
		xAlign = Enum.TextXAlignment.Left, yAlign = Enum.TextYAlignment.Top,
		wrapped = true, maxTextSize = 15, zIndex = 4,
	})
	charDesc.Parent = card

	local skillLabel = UITheme.label({
		name = "SkillLabel", text = Loc.get("CHAR_SKILL"), color = C.Positive,
		size = UDim2.new(0.58, 0, 0.09, 0),
		position = UDim2.new(c.ox, 0, c:nextY(0.09, 0.04), 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 16, zIndex = 4,
	})
	skillLabel.Parent = card

	-- #34：这三格填的是玩家自己的等级/幸运/容量，不是角色专属数值，
	-- 所以上面加一行小标题，避免被读成"这个角色的属性"
	local statsCaption = UITheme.label({
		name = "StatsCaption", text = Loc.get("CHAR_STATS_CAPTION"), color = C.TextMuted,
		size = UDim2.new(0.58, 0, 0.035, 0),
		position = UDim2.new(c.ox, 0, 0.478, 0),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 12, zIndex = 4,
	})
	statsCaption.Parent = card

	-- 属性三联（补满卡片下部）
	-- 键名保持英文标识符（CharacterPage 按 Stat..key 取元素），只有标题走 Loc
	local statNames = { "Level", "Luck", "Slots" }
	local statCaptionKeys = { Level = "STAT_LEVEL", Luck = "STAT_LUCK", Slots = "STAT_SLOTS" }
	local statValues = {}
	local statW = 0.185
	for index, key in ipairs(statNames) do
		local sx = c.ox + (index - 1) * (statW + 0.012)

		local tile = UITheme.frame({
			name = "Stat" .. key, color = C.SurfaceAlt,
			size = UDim2.new(statW, 0, 0.20, 0),
			position = UDim2.new(sx, 0, 0.52, 0),
			cornerRadius = Config.UI.CORNER_RADIUS, zIndex = 4,
		})
		tile.Parent = card

		local valueLabel = UITheme.label({
			name = "Value", text = "-", color = C.Accent,
			size = UDim2.new(0.9, 0, 0.52, 0),
			position = UDim2.new(0.5, 0, 0.12, 0),
			anchorPoint = Vector2.new(0.5, 0),
			maxTextSize = 24, zIndex = 5,
		})
		valueLabel.Parent = tile

		local nameLabel = UITheme.label({
			name = "Caption", text = Loc.get(statCaptionKeys[key] or "STAT_LEVEL"), color = C.TextMuted,
			size = UDim2.new(0.9, 0, 0.3, 0),
			position = UDim2.new(0.5, 0, 0.64, 0),
			anchorPoint = Vector2.new(0.5, 0),
			maxTextSize = 13, zIndex = 5,
		})
		nameLabel.Parent = tile

		statValues[key] = valueLabel
	end

	local actionButton = UITheme.button({
		name = "CharActionButton", text = Loc.get("CHAR_EQUIPPED"),
		color = C.SurfaceHi, textColor = C.TextDim,
		size = UDim2.new(0.58, 0, 0.10, 0),
		position = UDim2.new(c.ox, 0, 0.845, 0),
		maxTextSize = 15, zIndex = 4,
	})
	actionButton.Parent = card
	actionButton.Active = false
	actionButton.AutoButtonColor = false
	local soonLabel = actionButton

	elements.charChips = chips
	elements.charChipTop = chipTop
	elements.charChipWidth = chipW
	elements.charChipGap = chipGap
	elements.charActionButton = actionButton
	elements.charName = charName
	elements.charDesc = charDesc
	elements.skillLabel = skillLabel
	elements.soonLabel = soonLabel
	elements.portraitInitial = portraitInitial
	elements.characterViewport = viewport
	elements.viewCamera = viewCamera
	elements.statLevel = statValues.Level
	elements.statLuck = statValues.Luck
	elements.statSlots = statValues.Slots
	elements.statsCaption = statsCaption
	return page, elements
end

function UIBuilder.buildScreenGui(playerGui)
	local targetParent = playerGui or Players.LocalPlayer:WaitForChild("PlayerGui")

	for _, child in ipairs(targetParent:GetChildren()) do
		if child.Name == "BidBloxUI" then child:Destroy() end
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "BidBloxUI"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 10
	screenGui.Enabled = false

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = C.Background
	background.BorderSizePixel = 0
	background.ZIndex = 0
	background.Parent = screenGui

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, C.BackgroundUp),
		ColorSequenceKeypoint.new(1, C.Background),
	})
	gradient.Rotation = 90
	gradient.Parent = background

	local pages = Instance.new("Folder")
	pages.Name = "Pages"
	pages.Parent = screenGui

	-- Toast 初始完全隐藏（上一版漏了，屏幕上会一直挂一个空描边框）
	local toast = UITheme.frame({
		name = "Toast", color = C.SurfaceHi,
		size = UDim2.new(0.5, 0, 0.05, 0),
		position = UDim2.new(0.5, 0, 0.13, 0),
		anchorPoint = Vector2.new(0.5, 0),
		transparency = 1, stroke = true, strokeColor = C.Outline, zIndex = 60,
	})
	toast.Visible = false
	toast.Parent = screenGui

	local toastStroke = toast:FindFirstChildOfClass("UIStroke")
	if toastStroke then toastStroke.Transparency = 1 end

	local toastLabel = UITheme.label({
		name = "ToastLabel", text = "", color = C.Text,
		size = UDim2.new(0.92, 0, 0.74, 0),
		position = UDim2.new(0.5, 0, 0.5, 0),
		anchorPoint = Vector2.new(0.5, 0.5),
		textTransparency = 1, maxTextSize = 18, zIndex = 61,
	})
	toastLabel.Parent = toast

	local dataOverlay = UITheme.frame({
		name = "DataOverlay", color = C.Background,
		size = UDim2.fromScale(1, 1), zIndex = 70,
	})
	dataOverlay.Parent = screenGui

	local dataTitle = UITheme.label({
		name = "DataTitle", text = Loc.get("LOADING_DATA"), color = C.Text,
		size = UDim2.new(0.5, 0, 0.05, 0),
		position = UDim2.new(0.5, 0, 0.46, 0),
		anchorPoint = Vector2.new(0.5, 0.5), maxTextSize = 20, zIndex = 71,
	})
	dataTitle.Parent = dataOverlay

	local spinner = UITheme.frame({
		name = "Spinner", color = C.Accent,
		size = UDim2.new(0.032, 0, 0.032, 0),
		position = UDim2.new(0.5, 0, 0.53, 0),
		anchorPoint = Vector2.new(0.5, 0.5),
		cornerRadius = UDim.new(1, 0), zIndex = 71,
	})
	spinner.Parent = dataOverlay

	task.spawn(function()
		while spinner.Parent ~= nil do
			spinner.Rotation = (spinner.Rotation + 9) % 360
			task.wait(0.03)
		end
	end)

	screenGui.Parent = targetParent
	return screenGui
end

-- 批量售卖面板的一行：勾选 + 图标 + 名称/品质 + 可卖价
function UIBuilder.createBulkRow(parent)
	-- 用 TextButton 而不是 Frame：Frame 的 Active 在列表里仍会让点击穿到下层物品卡
	local row = Instance.new("TextButton")
	row.Name = "BulkRow"
	row.Text = ""
	row.AutoButtonColor = false
	row.BackgroundColor3 = C.SurfaceHi
	row.BackgroundTransparency = 0
	row.BorderSizePixel = 0
	row.Size = UDim2.new(1, -12, 0, 66)
	row.ZIndex = 52
	row.Parent = parent
	local rowCorner = Instance.new("UICorner")
	rowCorner.CornerRadius = UDim.new(0, 12)
	rowCorner.Parent = row
	local rowStroke = Instance.new("UIStroke")
	rowStroke.Thickness = 1
	rowStroke.Color = C.Outline
	rowStroke.Parent = row
	local check = Instance.new("Frame")
	check.Name = "Check"
	check.BackgroundColor3 = C.Surface
	check.BorderSizePixel = 0
	check.Size = UDim2.fromOffset(24, 24)
	check.Position = UDim2.fromOffset(14, 21)
	check.ZIndex = 54
	check.Parent = row
	local checkCorner = Instance.new("UICorner")
	checkCorner.CornerRadius = UDim.new(1, 0)
	checkCorner.Parent = check
	local checkStroke = Instance.new("UIStroke")
	checkStroke.Thickness = 2
	checkStroke.Color = C.Outline
	checkStroke.Parent = check
	local checkFill = Instance.new("Frame")
	checkFill.Name = "CheckFill"
	checkFill.BackgroundColor3 = C.Positive
	checkFill.BorderSizePixel = 0
	checkFill.Size = UDim2.fromScale(1, 1)
	checkFill.BackgroundTransparency = 1
	checkFill.ZIndex = 55
	checkFill.Parent = check
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = checkFill
	local checkMark = UITheme.label({
		name = "CheckMark", text = "OK", color = C.Background,
		size = UDim2.fromScale(1, 1), position = UDim2.fromScale(0, 0),
		xAlign = Enum.TextXAlignment.Center, maxTextSize = 12, zIndex = 56,
	})
	checkMark.Visible = false
	checkMark.Parent = checkFill
	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.BorderSizePixel = 0
	icon.ScaleType = Enum.ScaleType.Fit
	icon.Size = UDim2.fromOffset(44, 44)
	icon.Position = UDim2.fromOffset(52, 11)
	icon.ZIndex = 54
	icon.Parent = row
	local nameLabel = UITheme.label({
		name = "Name", text = "", color = C.Text,
		size = UDim2.new(1, -270, 0, 22),
		position = UDim2.fromOffset(108, 11),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 17, zIndex = 54,
	})
	nameLabel.Parent = row
	local qualityLabel = UITheme.label({
		name = "Quality", text = "", color = C.TextMuted,
		size = UDim2.new(1, -270, 0, 18),
		position = UDim2.fromOffset(108, 34),
		xAlign = Enum.TextXAlignment.Left, maxTextSize = 14, zIndex = 54,
	})
	qualityLabel.Parent = row
	local payoutLabel = UITheme.label({
		name = "Payout", text = "", color = C.Text,
		size = UDim2.new(0, 140, 0, 24),
		position = UDim2.new(1, -16, 0, 21),
		anchorPoint = Vector2.new(1, 0),
		xAlign = Enum.TextXAlignment.Right, maxTextSize = 17, zIndex = 54,
	})
	payoutLabel.Parent = row
	-- UITheme.label 在设置对齐属性时会把 TextScaled 重置为 false，这里显式恢复
	nameLabel.TextScaled = true
	qualityLabel.TextScaled = true
	payoutLabel.TextScaled = true
	checkMark.TextScaled = true

	local elements = {
		row = row,
		check = check,
		checkStroke = checkStroke,
		checkFill = checkFill,
		checkMark = checkMark,
		icon = icon,
		nameLabel = nameLabel,
		qualityLabel = qualityLabel,
		payoutLabel = payoutLabel,
	}
	elements.setSelected = function(isSelected)
		checkFill.BackgroundTransparency = isSelected and 0 or 1
		checkMark.Visible = isSelected
		checkStroke.Color = isSelected and C.Positive or C.Outline
	end
	return elements
end
--[[
	物品详情弹窗（物品栏与清点页共用）。

	左侧 PopupPreview 预留为 3D 展示位：现在放 2D 图案 PreviewIcon，
	以后换成 ViewportFrame 时只需替换这一个子节点。

	用法：
	  local popup = UIBuilder.createItemPopup(page, { zIndex = 70 })
	  popup.show(item, { actionText = "TAKE", onAction = fn })
	  popup.hide()
]]
--[[ 品质色当文字色时通常过暗（Waste 几乎看不见），向白色提亮到可读亮度 ]]
local function readableQualityColor(name)
	local color = Quality.color(name)
	local luma = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	if luma >= 0.55 then
		return color
	end
	local t = math.clamp((0.55 - luma) / 0.55, 0, 0.75)
	return color:Lerp(Color3.new(1, 1, 1), t)
end

UIBuilder.readableQualityColor = readableQualityColor

	-- 弹窗入场：轻微放大，避免突然出现
function UIBuilder.popIn(guiObject, fromScale, duration)
	if guiObject == nil then
		return
	end
	local scale = guiObject:FindFirstChild("PopScale")
	if scale == nil then
		scale = Instance.new("UIScale")
		scale.Name = "PopScale"
		scale.Parent = guiObject
	end
	scale.Scale = fromScale or 0.92
	TweenService:Create(
		scale,
		TweenInfo.new(duration or 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()
end

function UIBuilder.createItemPopup(parent, options)
	local opts = options or {}
	local z = opts.zIndex or 70
	local C = UITheme.Colors

	local overlay = UITheme.frame({
		name = "ItemPopupOverlay",
		parent = parent,
		size = UDim2.fromScale(1, 1),
		position = UDim2.fromScale(0, 0),
		color = Color3.new(0, 0, 0),
		transparency = 0.45,
		zIndex = z,
	})
	overlay.Visible = false
	overlay.Active = true

	local dialog = UIBuilder.card({
		name = "ItemPopup",
		parent = overlay,
		size = UDim2.new(0.62, 0, 0.64, 0),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		zIndex = z + 1,
	})

	local close = UITheme.button({
		name = "PopupClose",
		parent = dialog,
		text = "X",
		color = C.SurfaceHi,
		textColor = C.Text,
		size = UDim2.new(0, 38, 0, 38),
		position = UDim2.new(1, -54, 0, 16),
		maxTextSize = 18,
		zIndex = z + 3,
	})

	-- 3D 展示位（当前放 2D 图案）
	local preview = UITheme.frame({
		name = "PopupPreview",
		parent = dialog,
		size = UDim2.new(0.40, 0, 0.80, 0),
		position = UDim2.new(0.035, 0, 0.10, 0),
		color = C.SurfaceAlt,
		zIndex = z + 2,
	})
	local previewCorner = Instance.new("UICorner")
	previewCorner.CornerRadius = UDim.new(0, 10)
	previewCorner.Parent = preview
	local previewRing = Instance.new("UIStroke")
	previewRing.Color = C.Outline
	previewRing.Thickness = 1
	previewRing.Transparency = 0.4
	previewRing.Parent = preview

	local previewIcon = Instance.new("ImageLabel")
	previewIcon.Name = "PreviewIcon"
	previewIcon.BackgroundTransparency = 1
	previewIcon.Size = UDim2.fromScale(0.86, 0.86)
	previewIcon.Position = UDim2.fromScale(0.5, 0.5)
	previewIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	previewIcon.ZIndex = z + 3
	previewIcon.Parent = preview

	-- 3D 展示位：模型由 ItemViewport 挂载，2D 图案作为兜底
	local popupViewport = Instance.new("ViewportFrame")
	popupViewport.Name = "PopupViewport"
	popupViewport.BackgroundTransparency = 1
	popupViewport.Size = UDim2.fromScale(1, 1)
	popupViewport.ZIndex = z + 3
	popupViewport.Parent = preview

	local colX = 0.47
	local colW = 0.50

	local nameLabel = UITheme.label({
		name = "PopupName",
		parent = dialog,
		text = "",
		color = C.Text,
		size = UDim2.new(colW, 0, 0.055, 0),
		position = UDim2.new(colX, 0, 0.09, 0),
		xAlign = Enum.TextXAlignment.Left,
		maxTextSize = 26,
		zIndex = z + 2,
	})

	local qualityIcon = Instance.new("ImageLabel")
	qualityIcon.Name = "PopupQualityIcon"
	qualityIcon.BackgroundTransparency = 1
	qualityIcon.Size = UDim2.new(0, 20, 0, 20)
	qualityIcon.Position = UDim2.new(colX, 0, 0.165, 0)
	qualityIcon.ZIndex = z + 2
	qualityIcon.Parent = dialog

	local qualityLabel = UITheme.label({
		name = "PopupQuality",
		parent = dialog,
		text = "",
		color = C.Text,
		size = UDim2.new(colW - 0.03, 0, 0.04, 0),
		position = UDim2.new(colX + 0.028, 0, 0.160, 0),
		xAlign = Enum.TextXAlignment.Left,
		maxTextSize = 16,
		zIndex = z + 2,
	})

	local function infoLine(index, name)
		local label = UITheme.label({
			name = name,
			parent = dialog,
			text = "",
			color = C.Text,
			size = UDim2.new(colW, 0, 0.04, 0),
			position = UDim2.new(colX, 0, 0.235 + (index - 1) * 0.055, 0),
			xAlign = Enum.TextXAlignment.Left,
			maxTextSize = 16,
			zIndex = z + 2,
		})
		return label
	end

	local integrity = infoLine(1, "PopupIntegrity")
	local slots = infoLine(2, "PopupSlots")
	local paid = infoLine(3, "PopupPaid")
	local worth = infoLine(4, "PopupWorth")

	local desc = UITheme.label({
		name = "PopupDesc",
		parent = dialog,
		text = "",
		color = C.TextMuted,
		size = UDim2.new(colW, 0, 0.11, 0),
		position = UDim2.new(colX, 0, 0.48, 0),
		xAlign = Enum.TextXAlignment.Left,
		yAlign = Enum.TextYAlignment.Top,
		wrapped = true,
		maxTextSize = 14,
		zIndex = z + 2,
	})

	local action = UITheme.button({
		name = "PopupAction",
		parent = dialog,
		text = "",
		color = C.Positive,
		textColor = C.Background,
		size = UDim2.new(colW * 0.55, 0, 0.095, 0),
		position = UDim2.new(colX, 0, 0.83, 0),
		maxTextSize = 18,
		zIndex = z + 3,
	})

	--[[ 批 3：锁定开关。和 SELL 平分底部一行；锁定后 SELL 置灰、这里变成 UNLOCK ]]
	local lockAction = UITheme.button({
		name = "PopupLockButton",
		parent = dialog,
		text = Loc.get("INV_LOCK"),
		color = C.SurfaceHi,
		textColor = C.Text,
		size = UDim2.new(colW * 0.41, 0, 0.095, 0),
		position = UDim2.new(colX + colW * 0.59, 0, 0.83, 0),
		maxTextSize = 16,
		zIndex = z + 3,
	})

	-- UITheme.* 不设 Parent，这里统一挂载
	overlay.Parent = parent
	dialog.Parent = overlay
	close.Parent = dialog
	preview.Parent = dialog
	previewIcon.Parent = preview
	nameLabel.Parent = dialog
	qualityIcon.Parent = dialog
	qualityLabel.Parent = dialog
	integrity.Parent = dialog
	slots.Parent = dialog
	paid.Parent = dialog
	worth.Parent = dialog
	desc.Parent = dialog
	action.Parent = dialog
	lockAction.Parent = dialog

	-- UITheme.label 设置完 TextScaled 后还会写 TextSize，导致 TextScaled 被重置为 false，
	-- 这里统一补回来，否则小字会按 24px 渲染被容器裁掉。
	for _, label in ipairs({ nameLabel, qualityLabel, integrity, slots, paid, worth, desc, action }) do
		label.TextScaled = true
	end

	local popup = {
		overlay = overlay,
		dialog = dialog,
		close = close,
		preview = preview,
		previewIcon = previewIcon,
		name = nameLabel,
		qualityIcon = qualityIcon,
		quality = qualityLabel,
		integrity = integrity,
		slots = slots,
		paid = paid,
		worth = worth,
		desc = desc,
		action = action,
		lockAction = lockAction,
		viewportFrame = popupViewport,
		onAction = nil,
		onLock = nil,
	}

	--[[ 锁定按钮外观（true = 已锁定，显示 UNLOCK）]]
	function popup.setLockState(locked)
		local isLocked = locked == true
		lockAction.Text = Loc.get(isLocked and "INV_UNLOCK" or "INV_LOCK")
		lockAction.BackgroundColor3 = isLocked and C.Negative or C.SurfaceHi
		lockAction.TextColor3 = isLocked and C.Background or C.Text
		return isLocked
	end

	function popup.show(item, showOptions)
		local showOpts = showOptions or {}
		local color = Quality.color(item.quality)

		nameLabel.Text = item.name or "-"
		qualityLabel.Text = Quality.label(item.quality)
		qualityLabel.TextColor3 = readableQualityColor(item.quality)
		qualityIcon.Image = (ConfigAssets.qualityIcon and ConfigAssets.qualityIcon(item.quality)) or ""
		integrity.Text = Loc.get("INV_INTEGRITY", { tostring(item.integrity or 0) })
		slots.Text = Loc.get("ROOM_CAPACITY", { tostring(item.capacity or 1) })
		paid.Visible = showOpts.showPaid ~= false
		paid.Text = Loc.get("INV_PAID", { Util.commaFormat(item.paidPrice or 0) })
		worth.Text = Loc.get("INV_WORTH", { Util.commaFormat(item.finalPrice or 0) })
		desc.Text = item.description or ""

		local image = item.image or ""
		previewIcon.Image = image
		previewRing.Color = readableQualityColor(item.quality)

		-- 3D 模型：破损时切 <id>__worn
		local baseId = item.model or item.itemId or item.id
		if baseId then
			local threshold = (Config.Items and Config.Items.BROKEN_THRESHOLD) or 30
			local integrityValue = tonumber(item.integrity) or 100
			local modelId = baseId
			if integrityValue < threshold then
				modelId = baseId .. "__worn"
			end
			local okShow, used = pcall(popup.showModel, modelId, item.quality)
			if not okShow or not used then
				pcall(popup.showModel, baseId, item.quality)
			end
		else
			previewIcon.Visible = true
		end


		action.Visible = showOpts.showAction ~= false
		action.Text = showOpts.actionText or Loc.get("HAUL_TAKE")
		action.BackgroundColor3 = showOpts.actionColor or C.Positive
		action.TextColor3 = showOpts.actionTextColor or C.Background
		popup.onAction = showOpts.onAction

		-- 锁定按钮：只有调用方给了 onLock 才显示（其他页面的弹窗不带锁定）
		popup.onLock = showOpts.onLock
		lockAction.Visible = showOpts.showLock ~= false and showOpts.onLock ~= nil
		popup.setLockState(showOpts.locked == true)

		overlay.Visible = true
		UIBuilder.popIn(dialog, 0.94) -- 弹窗入场动画
	end

	local mountedViewport = nil
	local mountedId = nil

	function popup.showModel(modelId, quality)
		if modelId == mountedId and mountedViewport then
			return mountedViewport
		end
		if not mountedViewport then
			local ok, vp = pcall(ItemViewport.mount, preview, { frame = popupViewport })
			if not ok or not vp then
				return nil
			end
			mountedViewport = vp
		end
		local used = mountedViewport:showModel(modelId, quality)
		mountedId = modelId
		previewIcon.Visible = (used == nil)
		return mountedViewport
	end

	function popup.clearModel()
		if mountedViewport then
			mountedViewport:destroy()
			mountedViewport = nil
		end
		mountedId = nil
		previewIcon.Visible = true
	end

	function popup.hide()
		overlay.Visible = false
		popup.onAction = nil
		popup.onLock = nil
		if popup.clearModel then
			pcall(popup.clearModel)
		end
	end

	close.MouseButton1Click:Connect(function()
		popup.hide()
	end)
	action.MouseButton1Click:Connect(function()
		local handler = popup.onAction
		if handler then
			handler()
		end
	end)
	lockAction.MouseButton1Click:Connect(function()
		local handler = popup.onLock
		if handler then
			handler()
		end
	end)

	return popup
end

return UIBuilder
