--[[
	WarehouseGrid
	仓库格子视图（拍卖页与清点页共用）。

	三个模式：
	  concealed  未拍下 —— 品质色边框 + 中央问号，点击只能看到品质/完整度/占格
	  revealed   已拍下 —— 边框内显示物品图案，点击看完整信息
	  blind      已拍下 + 逐格盲盒 —— 未揭示的格子同样只显示品质边框和问号，
	             是否揭示由 opts.revealFilter(item) 决定（清点页用）

	用法：
	  local api = WarehouseGrid.mount(container, { onCellClick = function(item) ... end })
	  api:setData(gridW, gridH, items)
	  api:setRevealed(true)
	  api:setRevealFilter(function(item) return revealedMap[item.uid] == true end)
	  api:setSelectedUids({ [uid] = true })
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))

local WarehouseGrid = {}
WarehouseGrid.__index = WarehouseGrid

local CELL_INSET = 2      -- 格子之间的视觉缝隙（单边）
local ITEM_INSET = 2.5    -- 物品框相对格子边界的内缩

local cachedAssets = nil

local function getConfigAssets()
	if cachedAssets ~= nil then
		return cachedAssets
	end
	local module = BidBlox:FindFirstChild("ConfigAssets")
	if module then
		local ok, result = pcall(require, module)
		if ok then
			cachedAssets = result
			return cachedAssets
		end
	end
	cachedAssets = false
	return false
end

--[[ 品质色直接当文字色时通常太暗（Waste 尤其），向白色提亮后再用 ]]
local function readableColor(color)
	local luma = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	if luma >= 0.55 then
		return color
	end
	local t = math.clamp((0.55 - luma) / 0.55, 0, 0.75)
	return color:Lerp(Color3.new(1, 1, 1), t)
end

local function newCorner(parent, radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

--[[ 品质色边框：优先九宫格素材，缺失时退回 UIStroke ]]
local function paintBorder(box, quality, cellSize)
	local assets = getConfigAssets()
	local image = nil
	if assets and assets.slotImage then
		local ok, result = pcall(assets.slotImage, quality)
		if ok then
			image = result
		end
	end

	if image ~= nil then
		local border = Instance.new("ImageLabel")
		border.Name = "SlotBorder"
		border.BackgroundTransparency = 1
		border.Size = UDim2.fromScale(1, 1)
		border.Image = image
		border.ScaleType = Enum.ScaleType.Slice
		border.SliceCenter = Rect.new(24, 24, 72, 72)
		border.ZIndex = box.ZIndex + 1
		border.Parent = box
		return border
	end

	local color = Quality.color(quality)
	local stroke = Instance.new("UIStroke")
	stroke.Name = "SlotStroke"
	stroke.Color = readableColor(color)
	stroke.Thickness = math.clamp(cellSize * 0.16, 3, 8)
	stroke.Parent = box
	return stroke
end

function WarehouseGrid.mount(container, options)
	local opts = options or {}
	local self = setmetatable({}, WarehouseGrid)

	self.container = container
	self.onCellClick = opts.onCellClick
	self.revealed = opts.revealed == true
	self.revealFilter = opts.revealFilter
	self.gridW = 0
	self.gridH = 0
	self.items = {}
	self.cells = {}
	self.selected = opts.selectedUids or {}
	self.zIndex = opts.zIndex or 3

	self.frame = Instance.new("Frame")
	self.frame.Name = "WarehouseGrid"
	self.frame.BackgroundTransparency = 1
	self.frame.Size = UDim2.fromOffset(10, 10)
	self.frame.Position = UDim2.fromScale(0.5, 0.5)
	self.frame.AnchorPoint = Vector2.new(0.5, 0.5)
	self.frame.ZIndex = self.zIndex
	self.frame.Parent = container

	return self
end

function WarehouseGrid:destroy()
	if self.frame then
		self.frame:Destroy()
	end
	self.frame = nil
	self.cells = {}
end

function WarehouseGrid:setData(gridW, gridH, items)
	local w = math.max(0, math.floor(tonumber(gridW) or 0))
	local h = math.max(0, math.floor(tonumber(gridH) or 0))
	local list = items or {}
	local parts = { tostring(w), tostring(h) }
	for _, it in ipairs(list) do
		parts[#parts + 1] = table.concat({
			tostring(it.uid or ""), tostring(it.gx or -1), tostring(it.gy or -1),
			tostring(it.gw or 1), tostring(it.gh or 1),
			tostring(it.quality or ""), tostring(it.itemId or it.id or ""),
			tostring(it.capacity or ""), tostring(it.integrity or ""),
		}, ",")
	end
	local sig = table.concat(parts, "|")
	if sig == self.dataSignature then
		return
	end
	self.dataSignature = sig
	self.gridW = w
	self.gridH = h
	self.items = list
	self:render()
end

function WarehouseGrid:setRevealed(value)
	local nextValue = value == true
	if self.revealed == nextValue then
		return
	end
	self.revealed = nextValue
	self:render()
end

--[[ 盲盒：逐格判断是否已揭示；传 nil 恢复全局 revealed 行为。
     揭示状态不存在这里 —— 由外部闭包提供，所以重建/刷新不会回退。]]
function WarehouseGrid:setRevealFilter(filter)
	self.revealFilter = filter
	self:render()
end

--[[ 只重绘，不改数据（揭示状态变化后用）]]
function WarehouseGrid:refresh()
	self:render()
end

--[[ 这一格现在是否应该露出图案]]
function WarehouseGrid:isItemRevealed(item)
	if item == nil then
		return false
	end
	if self.revealFilter ~= nil then
		local ok, value = pcall(self.revealFilter, item)
		return ok and value == true
	end
	return self.revealed
end

function WarehouseGrid:setSelectedUids(map)
	self.selected = map or {}
	self:paintSelection()
end

function WarehouseGrid:getBox(uid)
	return self.cells[uid]
end

--[[ 选中态只改描边，不重建格子 ]]
function WarehouseGrid:paintSelection()
	for uid, box in pairs(self.cells) do
		local isOn = self.selected[uid] == true
		local badge = box:FindFirstChild("SelBadge")
		if badge then
			badge.Visible = isOn
		end
		local icon = box:FindFirstChild("Icon")
		if icon then
			icon.ImageTransparency = isOn and 0 or 0.55
		end
		-- 盲盒：未揭示的格子保持较实的底色（问号要看得清），只有揭示后才变淡
		local revealed = box:GetAttribute("Revealed") == true
		box.BackgroundTransparency = isOn and 0.55 or (revealed and 0.85 or 0.65)
	end
end

--[[ Q9：真正的绘制放在 _buildCells，render 只负责打点与计时，
     这样中间那些 early return 也不会让 profilebegin/profileend 失配 ]]
function WarehouseGrid:_buildCells()
	local frame = self.frame
	if frame == nil then
		return
	end
	for _, child in ipairs(frame:GetChildren()) do
		child:Destroy()
	end
	self.cells = {}

	local gw, gh = self.gridW, self.gridH
	if gw <= 0 or gh <= 0 then
		frame.Size = UDim2.fromOffset(10, 10)
		return
	end

	local container = self.container
	local availW = container.AbsoluteSize.X
	local availH = container.AbsoluteSize.Y
	if availW < 10 or availH < 10 then
		-- 尺寸还没定下来：不要缓存签名，等容器有尺寸后再来一次
		self.dataSignature = nil
		frame.Size = UDim2.fromScale(1, 1)
		return
	end

	local cell = math.min(availW / gw, availH / gh)
	if cell < 6 then cell = 6 end

	frame.Size = UDim2.fromOffset(cell * gw, cell * gh)
	-- 容器比网格宽/高时居中，避免底部或右侧留大片空白
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)

	-- 空格底
	for row = 0, gh - 1 do
		for col = 0, gw - 1 do
			local slot = Instance.new("Frame")
			slot.Name = string.format("Cell_%d_%d", col, row)
			slot.Size = UDim2.fromOffset(cell - CELL_INSET * 2, cell - CELL_INSET * 2)
			slot.Position = UDim2.fromOffset(col * cell + CELL_INSET, row * cell + CELL_INSET)
			slot.BackgroundColor3 = Config.UI.COLORS.SurfaceHi
			slot.BackgroundTransparency = 0.35
			slot.BorderSizePixel = 0
			slot.ZIndex = self.zIndex
			newCorner(slot, 5)
			local edge = Instance.new("UIStroke")
			edge.Color = Config.UI.COLORS.Outline
			edge.Thickness = 1
			edge.Transparency = 0.45
			edge.Parent = slot
			slot.Parent = frame
		end
	end

	-- 物品占用框
	for _, item in ipairs(self.items) do
		local gx = math.floor(tonumber(item.gx) or 0)
		local gy = math.floor(tonumber(item.gy) or 0)
		local w = math.floor(tonumber(item.gw) or 1)
		local h = math.floor(tonumber(item.gh) or 1)
		if w > 0 and h > 0 and gx + w <= gw and gy + h <= gh then
			self:createItemBox(item, cell, gx, gy, w, h)
		end
	end

	self:paintSelection()
end

--[[ Q9：WHG_render 打点 —— MicroProfiler 里能看到同名区间，
     控制台只打印 >= 3ms 的慢帧（给后续"脏格增量/完整增量"提供依据）]]
function WarehouseGrid:render()
	if self.frame == nil then
		return
	end
	debug.profilebegin("WHG_render")
	local started = os.clock()
	local ok, err = pcall(function()
		self:_buildCells()
	end)
	local ms = (os.clock() - started) * 1000
	debug.profileend()
	if not ok then
		warn(string.format("BidBlox: WHG_render failed: %s", tostring(err)))
		return
	end
	if ms >= 3 then
		print(string.format("BidBlox: WHG_render %.2f ms  grid=%dx%d  items=%d",
			ms, self.gridW or 0, self.gridH or 0, #(self.items or {})))
	end
end

function WarehouseGrid:createItemBox(item, cell, gx, gy, w, h)
	local frame = self.frame
	local color = Quality.color(item.quality)
	local isRevealed = self:isItemRevealed(item)
	local showIcon = isRevealed and item.image ~= nil and item.image ~= ""

	local box = Instance.new("TextButton")
	box.Name = "Item_" .. tostring(item.uid)
	box.Text = ""
	box.AutoButtonColor = false
	box.BackgroundColor3 = Config.UI.COLORS.SurfaceAlt
	box.BackgroundTransparency = showIcon and 0.85 or 0.65
	box.BorderSizePixel = 0
	box.Size = UDim2.fromOffset(cell * w - ITEM_INSET * 2, cell * h - ITEM_INSET * 2)
	box.Position = UDim2.fromOffset(gx * cell + ITEM_INSET, gy * cell + ITEM_INSET)
	box.ZIndex = self.zIndex + 2
	box:SetAttribute("Revealed", isRevealed)
	box.Parent = frame
	newCorner(box, 6)

	paintBorder(box, item.quality, cell)

	-- 选中徽章（默认隐藏）：比外圈描边更不抢品质边框
	local badgeSize = math.clamp(cell * 0.28, 16, 26)
	local badge = Instance.new("Frame")
	badge.Name = "SelBadge"
	badge.BackgroundColor3 = Config.UI.COLORS.Positive
	badge.BorderSizePixel = 0
	badge.Size = UDim2.fromOffset(badgeSize, badgeSize)
	badge.Position = UDim2.fromOffset(6, 6)
	badge.Visible = false
	badge.ZIndex = box.ZIndex + 3
	badge.Parent = box
	newCorner(badge, badgeSize * 0.5)
	local badgeMark = Instance.new("TextLabel")
	badgeMark.Name = "Mark"
	badgeMark.BackgroundTransparency = 1
	badgeMark.Size = UDim2.fromScale(1, 1)
	badgeMark.Font = Enum.Font.GothamBold
	badgeMark.Text = "OK"
	badgeMark.TextColor3 = Config.UI.COLORS.Background
	badgeMark.TextScaled = true
	badgeMark.ZIndex = box.ZIndex + 4
	badgeMark.Parent = badge
	local badgeConstraint = Instance.new("UITextSizeConstraint")
	badgeConstraint.MaxTextSize = math.max(9, math.floor(badgeSize * 0.62))
	badgeConstraint.Parent = badgeMark

	if showIcon then
		local img = Instance.new("ImageLabel")
		img.Name = "Icon"
		img.BackgroundTransparency = 1
		local side = cell * math.min(w, h)
		img.Size = UDim2.fromOffset(side * 0.74, side * 0.74)
		img.ScaleType = Enum.ScaleType.Fit
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Image = item.image
		img.ZIndex = box.ZIndex + 1
		img.Parent = box
	else
		local mark = Instance.new("TextLabel")
		mark.Name = "Mark"
		mark.BackgroundTransparency = 1
		mark.Size = UDim2.fromScale(0.8, 0.6)
		mark.Position = UDim2.fromScale(0.5, 0.5)
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Font = Enum.Font.GothamBold
		mark.TextColor3 = readableColor(color)
		mark.ZIndex = box.ZIndex + 1
		mark.Text = "?"
		-- TextScaled 必须最后设，否则会被后续文本属性重置
		mark.TextScaled = true
		mark.Parent = box
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MaxTextSize = math.max(14, math.floor(cell * 0.85))
		constraint.Parent = mark
	end

	self.cells[item.uid] = box

	box.MouseButton1Click:Connect(function()
		if self.onCellClick then
			self.onCellClick(item, box)
		end
	end)
end

return WarehouseGrid
