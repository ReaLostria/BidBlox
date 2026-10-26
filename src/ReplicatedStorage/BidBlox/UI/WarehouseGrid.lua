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

--[[ 按格复用 ------------------------------------------------------------------
	键 = 物品左上角格子坐标 "gy_gx"（装箱校验保证 重叠=0，所以一格同一时刻只属于一件物品）。
	值 = 该格的外观签名；签名不变就复用实例，签名一变就只重建这一格。 ]]
local function cellKey(gx, gy)
	return tostring(gy) .. "_" .. tostring(gx)
end

--[[ 这一格的外观签名。必须覆盖所有影响外观的输入（和 createItemBox 的依赖一一对应）：
      uid        实例身份 / cells 映射键 / 回调身份
      quality    边框素材或描边色、问号文字色
      itemId     美术侧标识（沿用整表签名口径，避免换皮不重建）
      capacity   占格语义来源（w×h == capacity）
      integrity  破损版素材选择的上游输入
      image      有图 → Icon，无图 → 问号
      gw / gh    框的像素尺寸（Icon 边长取 min(gw, gh)）
      revealed   揭示态
      selected   选中徽章 / 底/图透明度
     格子像素边长不在这里 —— 那是布局变化，走整片重建。 ]]
local function cellSignature(item, revealed, selected)
	return table.concat({
		tostring(item.uid or ""),
		tostring(item.quality or ""),
		tostring(item.itemId or item.id or ""),
		tostring(item.capacity or ""),
		tostring(item.integrity or ""),
		tostring(item.image or ""),
		tostring(item.gw or 1),
		tostring(item.gh or 1),
		revealed and "1" or "0",
		selected and "1" or "0",
	}, "|")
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
	self.cellSig = {}      -- "gy_gx" -> 该格外观签名（判脏的唯一依据）
	self.cellRec = {}      -- "gy_gx" -> { item, uid, box }（稳定身份，点击回调读 item）
	self.slotFrames = {}   -- 空格底板（只随布局变化重建）
	self.layoutSig = nil   -- 网格尺寸 / 格子边长 / zIndex
	self.cellSize = nil    -- 当前布局的格子边长（setSelectedUids 等增量路径复用）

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
	self.cellSig = {}
	self.cellRec = {}
	self.slotFrames = {}
	self.layoutSig = nil
	self.cellSize = nil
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
	-- 走同一条脏格增量：selected 在 cellSig 里，只有选中态真变了的格子会重建，
	-- 其余格子原样复用（不再整片重建）。
	if self.frame ~= nil and self.cellSize ~= nil then
		self:_syncCells(self.cellSize)
	end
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
     这样中间那些 early return 也不会让 profilebegin/profileend 失配。

     布局 → 空白底板（只随网格尺寸/格子边长/层级变）
     数据 → 物品框（按格签名增量，未变的格子实例原样留着）]]
function WarehouseGrid:_buildCells()
	local frame = self.frame
	if frame == nil then
		return
	end

	local gw, gh = self.gridW, self.gridH
	if gw <= 0 or gh <= 0 then
		self:_clearCells()
		frame.Size = UDim2.fromOffset(10, 10)
		return
	end

	local container = self.container
	local availW = container.AbsoluteSize.X
	local availH = container.AbsoluteSize.Y
	if availW < 10 or availH < 10 then
		-- 尺寸还没定下来：不要缓存签名，等容器有尺寸后再来一次。
		-- 这里必须清干净 —— 页面拿 getBox(uid) == nil 当"这次没建出来，下一帧补一次"的判据。
		self.dataSignature = nil
		self:_clearCells()
		frame.Size = UDim2.fromScale(1, 1)
		return
	end

	local cell = math.min(availW / gw, availH / gh)
	if cell < 6 then cell = 6 end

	frame.Size = UDim2.fromOffset(cell * gw, cell * gh)
	-- 容器比网格宽/高时居中，避免底部或右侧留大片空白
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)

	-- 布局签名：网格尺寸 / 格子边长 / 层级。任一项变了就是整片重建
	-- （格子边长变了，所有框的像素尺寸与位置都得跟着变）。
	local layoutSig = string.format("%d|%d|%.4f|%d", gw, gh, cell, self.zIndex)
	if layoutSig ~= self.layoutSig then
		self:_clearCells()
		self.layoutSig = layoutSig
		self:_buildSlots(cell)
	end
	self.cellSize = cell

	-- 数据层：只重建签名变了的格子
	self:_syncCells(cell)

	self:paintSelection()
end

--[[ 销毁全部格子（空格底板 + 物品框）并清空签名表；layoutSig 一并作废 ]]
function WarehouseGrid:_clearCells()
	for _, slot in ipairs(self.slotFrames) do
		slot:Destroy()
	end
	self.slotFrames = {}
	for _, rec in pairs(self.cellRec) do
		if rec.box ~= nil then
			rec.box:Destroy()
		end
	end
	self.cellRec = {}
	self.cellSig = {}
	self.cells = {}
	self.layoutSig = nil
	self.cellSize = nil
end

--[[ 空格底：只随布局变化重建 ]]
function WarehouseGrid:_buildSlots(cell)
	local frame = self.frame
	local gw, gh = self.gridW, self.gridH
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
			self.slotFrames[#self.slotFrames + 1] = slot
		end
	end
end

--[[ 脏格增量（setData / 揭示 / 选中 共用的唯一出口）：
      签名没变 → 复用实例（点击回调、外部挂的锁定角标全保留），只把回调读的 item 换成最新一帧的；
      签名变了 → 先销毁旧框（含旧 uid 的 cells 映射）再原地重建；
      新数据里没有的位置 → 销毁并从 cellSig 删掉。 ]]
function WarehouseGrid:_syncCells(cell)
	local frame = self.frame
	if frame == nil then
		return
	end
	local gw, gh = self.gridW, self.gridH
	if gw <= 0 or gh <= 0 then
		return
	end

	local seen = {}
	for _, item in ipairs(self.items) do
		local gx = math.floor(tonumber(item.gx) or 0)
		local gy = math.floor(tonumber(item.gy) or 0)
		local w = math.floor(tonumber(item.gw) or 1)
		local h = math.floor(tonumber(item.gh) or 1)
		if item.uid ~= nil and w > 0 and h > 0 and gx + w <= gw and gy + h <= gh then
			local key = cellKey(gx, gy)
			if seen[key] then
				-- 数据不应该重叠（装箱校验 重叠=0）；真重叠了也只保留先到的那件，
				-- 否则同一格会在两件物品之间反复重建。
				continue
			end
			seen[key] = true

			local revealed = self:isItemRevealed(item)
			local selected = self.selected[item.uid] == true
			local sig = cellSignature(item, revealed, selected)
			local rec = self.cellRec[key]
			if rec ~= nil and rec.box ~= nil and rec.box.Parent == frame and self.cellSig[key] == sig then
				-- 复用：只换数据，不碰实例
				rec.item = item
				self.cells[item.uid] = rec.box
			else
				-- 脏格：旧实例先销毁，旧 uid 的 cells 映射只在还指向它时才清
				-- （位置互换时新映射可能已经先写进去了，别把新的清掉）
				if rec ~= nil then
					if rec.uid ~= nil and self.cells[rec.uid] == rec.box then
						self.cells[rec.uid] = nil
					end
					if rec.box ~= nil then
						rec.box:Destroy()
					end
				end
				local newRec = { item = item, uid = item.uid, box = nil }
				local box = self:createItemBox(item, cell, gx, gy, w, h, newRec)
				newRec.box = box
				self.cellRec[key] = newRec
				self.cellSig[key] = sig
			end
		end
	end

	-- 被移除的格子
	for key, rec in pairs(self.cellRec) do
		if not seen[key] then
			if rec.uid ~= nil and self.cells[rec.uid] == rec.box then
				self.cells[rec.uid] = nil
			end
			if rec.box ~= nil then
				rec.box:Destroy()
			end
			self.cellRec[key] = nil
			self.cellSig[key] = nil
		end
	end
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

--[[ 建一个物品框。record 可选：传入时点击回调读 record.item（复用路径用），
     不传则退化为"读建框时捕获的 item"，与旧行为一致。 ]]
function WarehouseGrid:createItemBox(item, cell, gx, gy, w, h, record)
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

	-- 点击回调绑定的是「这一格的记录表」而不是建框那一帧的 item：
	-- 复用格不重建实例，但每次 _syncCells 会把 rec.item 换成最新一帧的物品，
	-- 所以回调拿到的永远是本格当前物品；而 uid 变了这一格必然重建（uid 在签名里），
	-- 一个记录表只服务一个格子，闭包不会串到别的格子。
	local rec = record or { item = item }
	box.MouseButton1Click:Connect(function()
		if self.onCellClick then
			self.onCellClick(rec.item, box)
		end
	end)
	return box
end

return WarehouseGrid
