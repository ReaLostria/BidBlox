-- InventoryPage：容量制物品栏
-- 交互：格子墙（和拍卖清点页左侧同一套 WarehouseGrid）= 点有物品的格子开详情弹窗；
--       BULK SELL = 一键卖"未锁定的全部"（带二次确认）；SORT = 只影响装箱顺序
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local UIBuilder = require(BidBlox:WaitForChild("UI"):WaitForChild("UIBuilder"))
local ConfigAssets = require(BidBlox:WaitForChild("ConfigAssets"))
local ItemViewport = require(BidBlox:WaitForChild("UI"):WaitForChild("ItemViewport"))
local WarehouseGrid = require(BidBlox:WaitForChild("UI"):WaitForChild("WarehouseGrid"))

local InventoryPage = {}
local detailViewport = nil
local connections = {}
local rowPool = {}
-- uid -> true：批量面板里的勾选状态
local selected = {}
-- uid -> 截止时间：已提交但服务器还没回同步的（乐观隐藏）
local pending = {}
-- uid -> stack：上一帧的索引
local lastByUid = {}
-- uid -> 图标资源：供详情弹窗复用
local iconByUid = {}
-- 当前列表（服务端顺序，已剔除乐观隐藏的）
local itemOrder = {}
-- 详情弹窗正在展示的物品
local detailUid = nil
-- 单件出售的轻量防连点
local singleCooldown = 0

-- ===== 任务 1：仓库式格子墙 =====
-- 上一帧交给 WarehouseGrid 的格子数据（锁定角标要靠它反查 box）
local gridItems = {}
-- WarehouseGrid 实例（懒建，页面第一次渲染时 mount 到 elements.gridArea）
local gridInstance = nil
-- 上一次"有物品放不下"的状态：翻面时容器尺寸变了，要下一帧重建一次格子
local lastOverflow = false
-- 首帧容器还没定尺寸时的补建次数（防死循环）
local gridRetries = 0
-- 放不下的物品列表（复用 UIBuilder.createBulkRow）
local overflowPool = {}

-- ===== 任务 2：锁定意图 =====
-- uid -> { locked, previous, expireAt, retryAt, retried }
-- 为什么用意图表而不是直接改快照：PlayerState 每次推送都会 deepCopy 出全新表，
-- 直接改旧表活不过一次 SyncPlayerData，玩家就会看到"解锁了却还是 LOCKED"。
local lockIntent = {}
-- 一次 LockItem 往返 + 存档排队的余量；超时还没被服务端确认就回滚成服务端值
local LOCK_INTENT_TTL = 3
-- 1 秒还没确认就补发一次：LockItem 走 RateLimiter，突发限流会让请求静默丢失
local LOCK_INTENT_RETRY = 1
-- 格子墙格数上限（Config.Inventory.MAX_SLOTS 允许到 100000，不能真画那么多 Frame）
local MAX_GRID_CELLS = 512

-- ===================== 排序（批 3） =====================
-- 排序只存在客户端内存里；服务端存档通过 SetSortMode 落盘，进入时由 PlayerData 快照初始化
local SORT_KEYS = { "quality", "value", "integrity", "slots" }
local SORT_KEY_SET = { quality = true, value = true, integrity = true, slots = true }
local sortMode = { key = "quality", desc = true }
-- 本地刚操作过的时间点：2 秒内不信服务端回包，避免把用户刚点的结果弹回去
local sortLocalAt = 0

local render, renderBulk, updateBulkFooter, paintSort

local function sortValueOf(stack, key)
	if key == "value" then return tonumber(stack.finalPrice) or 0 end
	if key == "integrity" then return tonumber(stack.integrity) or 0 end
	if key == "slots" then return tonumber(stack.capacity) or 1 end
	return Quality.indexOf(stack.quality)
end

--[[
	排序规则：
	  1) 当前排序键（升/降由 sortMode.desc 决定）
	  2) 同值兜底：品质高的优先 -> 成交价高的优先 -> uid 字典序（保证顺序稳定）
	默认 = 品质降序 + 同品质按 finalPrice 降序。
]]
local function sortItems(items)
	local key = sortMode.key
	local desc = sortMode.desc
	table.sort(items, function(a, b)
		local va, vb = sortValueOf(a, key), sortValueOf(b, key)
		if va ~= vb then
			if desc then return va > vb end
			return va < vb
		end
		local qa, qb = Quality.indexOf(a.quality), Quality.indexOf(b.quality)
		if qa ~= qb then return qa > qb end
		local pa, pb = tonumber(a.finalPrice) or 0, tonumber(b.finalPrice) or 0
		if pa ~= pb then return pa > pb end
		return tostring(a.uid) < tostring(b.uid)
	end)
	return items
end

-- 服务端存档里的排序偏好（PlayerData.toClientSnapshot().sortMode）
local function syncSortFromServer()
	local server = PlayerState.localPlayer and PlayerState.localPlayer.sortMode
	if type(server) ~= "table" then return false end
	if type(server.key) ~= "string" or not SORT_KEY_SET[server.key] then return false end
	local desc = server.desc == true
	if server.key == sortMode.key and desc == sortMode.desc then return false end
	if os.clock() - sortLocalAt < 2 then return false end
	sortMode.key = server.key
	sortMode.desc = desc
	return true
end

local function profitColor(amount)
	if amount > 0 then return Config.UI.COLORS.Positive end
	if amount < 0 then return Config.UI.COLORS.Negative end
	return Config.UI.COLORS.TextMuted
end

local function payoutOf(stack)
	return math.max(1, math.floor((stack.finalPrice or 0) * Config.Economy.SELL_REFUND_RATIO))
end

local function isSellable(stack)
	return (not stack.listed) and (not stack.locked)
end

-- 品质色直接当文字色时，Waste(#483215) 一类的深色在深底上几乎不可见，
-- 这里按亮度向白色插值，只用于文字；边框仍用原色。
local function readableQualityColor(name)
	local color = Quality.color(name)
	local luma = 0.299 * color.R + 0.587 * color.G + 0.114 * color.B
	if luma >= 0.55 then return color end
	-- 目标亮度 0.55，最深提到约 75% 白，保证 Waste 之类的深色也能读
	local t = math.clamp((0.55 - luma) / 0.55, 0, 0.75)
	return color:Lerp(Color3.new(1, 1, 1), t)
end

local function imageOf(stack)
	local uid = stack.uid
	local cached = uid and iconByUid[uid]
	if cached and cached ~= "" then return cached end
	return ConfigAssets.itemImage(stack.itemId or stack.id) or ""
end

local function selectionSummary()
	local count, coins = 0, 0
	for uid in pairs(selected) do
		local stack = lastByUid[uid]
		if stack and isSellable(stack) and not pending[uid] then
			count += 1
			coins += payoutOf(stack)
		end
	end
	return count, coins
end

-- 高亮当前排序键与方向
paintSort = function(elements)
	local rows = elements.sortRows
	if rows == nil then return end
	for _, key in ipairs(SORT_KEYS) do
		local row = rows[key]
		if row then
			local active = (sortMode.key == key)
			row.label.TextColor3 = active and Config.UI.COLORS.Accent or Config.UI.COLORS.Text
			local ascActive = active and not sortMode.desc
			local descActive = active and sortMode.desc
			row.asc.BackgroundColor3 = ascActive and Config.UI.COLORS.Accent or Config.UI.COLORS.SurfaceHi
			row.asc.TextColor3 = ascActive and Config.UI.COLORS.Background or Config.UI.COLORS.TextMuted
			row.desc.BackgroundColor3 = descActive and Config.UI.COLORS.Accent or Config.UI.COLORS.SurfaceHi
			row.desc.TextColor3 = descActive and Config.UI.COLORS.Background or Config.UI.COLORS.TextMuted
		end
	end
end

local function hideSortPanel(elements)
	if elements.sortPanel then elements.sortPanel.Visible = false end
	if elements.sortScrim then elements.sortScrim.Visible = false end
end

-- 选排序：本地立即重排 + 请求服务端落盘（客户端不直接写库）
local function applySort(elements, key, desc)
	if not SORT_KEY_SET[key] then return end
	sortMode.key = key
	sortMode.desc = desc == true
	sortLocalAt = os.clock()
	paintSort(elements)
	hideSortPanel(elements)
	render(elements)
	Net.fireServer("SetSortMode", { key = sortMode.key, desc = sortMode.desc })
end

local function updateLockedCount(elements, count)
	if elements.lockedLabel == nil then return end
	elements.lockedLabel.Text = Loc.get("INV_LOCKED_COUNT", { tostring(count) })
	elements.lockedLabel.TextColor3 = (count > 0) and Config.UI.COLORS.Negative or Config.UI.COLORS.TextMuted
end

--[[ 锁定/解锁（任务 2）
	病灶：原实现只改 lastByUid 里那张表的 locked 就重绘。但 PlayerState 收到 SyncPlayerData
	时会 deepCopy 出一张新表替换 current.inventory，lastByUid 里的旧表连同本地改动一起被
	丢掉 —— 服务端快照若还没带上新值（pushPlayerData 与 LockItem 回包不同 Remote、不保证
	顺序），SELL 就继续按"已锁定"判灰。
	改法：写一条意图（lockIntent），render 里以意图压住服务端旧值直到它追上；超时未确认
	就回滚并补发一次；LockItem 失败（GameEvent InventoryActionFailed）立刻回滚。
]]
local function requestLock(elements, uid, locked)
	local stack = lastByUid[uid]
	if stack == nil then return end
	local want = locked == true
	if (stack.locked == true) == want and lockIntent[uid] == nil then return end
	local now = os.clock()
	lockIntent[uid] = {
		locked = want,
		previous = stack.locked == true,
		expireAt = now + LOCK_INTENT_TTL,
		retryAt = now + LOCK_INTENT_RETRY,
		retried = false,
	}
	stack.locked = want
	-- 同一帧重绘：格子角标、Locked 计数、详情弹窗的 SELL 按钮立刻反映新状态
	render(elements)
	Net.fireServer("LockItem", { uid = uid, locked = want })
	-- 服务端既没回包也没推快照（被限流吞掉）时，到点自己重绘一次把 UI 拉回服务端值
	task.delay(LOCK_INTENT_TTL + 0.05, function()
		if lockIntent[uid] ~= nil then
			render(InventoryPage.elements)
		end
	end)
end

-- ===================== 批量售卖面板 =====================
updateBulkFooter = function(elements)
	local count, coins = selectionSummary()
	elements.bulkSummary.Text = Loc.get("INV_BULK_SUMMARY", {
		tostring(count), Util.commaFormat(coins)
	})
	elements.bulkSummary.TextColor3 = (count > 0) and Config.UI.COLORS.Text or Config.UI.COLORS.TextMuted
	elements.bulkSell.Text = Loc.get("INV_SELL_SELECTED", { tostring(count) })
	elements.bulkSell.Active = (count > 0)
	elements.bulkSell.AutoButtonColor = (count > 0)
	elements.bulkSell.BackgroundColor3 = (count > 0) and Config.UI.COLORS.Positive or Config.UI.COLORS.SurfaceHi
	elements.bulkSell.TextColor3 = (count > 0) and Config.UI.COLORS.Background or Config.UI.COLORS.TextDim
	local sellableTotal = 0
	for _, stack in ipairs(itemOrder) do
		if isSellable(stack) then sellableTotal += 1 end
	end
	elements.bulkSelectAll.Text = Loc.get("INV_SELECT_ALL")
	elements.bulkEmpty.Visible = (#itemOrder == 0)
end

renderBulk = function(elements)
	local list = itemOrder
	for index, stack in ipairs(list) do
		local row = rowPool[index]
		if row == nil then
			row = UIBuilder.createBulkRow(elements.bulkScroll)
			rowPool[index] = row
			row.row.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1
					and input.UserInputType ~= Enum.UserInputType.Touch then
					return
				end
				local uid = row.uid
				local item = uid and lastByUid[uid]
				if item == nil or not isSellable(item) or pending[uid] then return end
				selected[uid] = (not selected[uid]) or nil
				renderBulk(InventoryPage.elements)
			end)
		end
		row.uid = stack.uid
		row.row.Visible = true
		row.row.LayoutOrder = index
		local color = Quality.color(stack.quality)
		local sellable = isSellable(stack)
		row.nameLabel.Text = stack.name or "-"
		row.qualityLabel.Text = Quality.label(stack.quality)
		row.qualityLabel.TextColor3 = readableQualityColor(stack.quality)
		row.payoutLabel.Text = sellable and Util.commaFormat(payoutOf(stack)) or Loc.get("INV_LOCKED")
		row.payoutLabel.TextColor3 = sellable and Config.UI.COLORS.Text or Config.UI.COLORS.TextDim
		local image = imageOf(stack)
		if row.image ~= image then
			row.image = image
			row.icon.Image = image
		end
		row.setSelected(selected[stack.uid] == true)
	end
	for index = #list + 1, #rowPool do
		rowPool[index].row.Visible = false
	end
	updateBulkFooter(elements)
end

-- ===================== 物品详情弹窗 =====================
local function openDetail(elements, uid)
	local stack = lastByUid[uid]
	if stack == nil then return end
	detailUid = uid
	local color = Quality.color(stack.quality)
	local sellable = isSellable(stack)
	elements.popupName.Text = stack.name or "-"
	elements.popupQuality.Text = Quality.label(stack.quality)
	elements.popupQuality.TextColor3 = readableQualityColor(stack.quality)
	elements.popupQualityIcon.Image = ConfigAssets.qualityIcon(stack.quality) or ""
	elements.popupIntegrity.Text = Loc.get("INV_INTEGRITY", { tostring(stack.integrity or 0) })
	elements.popupSlots.Text = Loc.get("ROOM_CAPACITY", { tostring(stack.capacity or 1) })
	elements.popupPaid.Text = Loc.get("INV_PAID", { Util.commaFormat(stack.paidPrice or 0) })
	local itemProfit = (stack.finalPrice or 0) - (stack.paidPrice or 0)
	elements.popupWorth.Text = Loc.get("INV_WORTH", { Util.commaFormat(stack.finalPrice or 0) })
	elements.popupWorth.TextColor3 = profitColor(itemProfit)
	-- 锁定物品如果没有描述，就用一句锁定说明占位（也解释为什么 SELL 是灰的）
	local descText = tostring(stack.description or "")
	if descText == "" and stack.locked == true then
		descText = Loc.get("INV_LOCK_HINT")
	end
	elements.popupDesc.Text = descText
	elements.popupDesc.Visible = (elements.popupDesc.Text ~= "")
	local image = imageOf(stack)
	elements.popupPreviewIcon.Image = image
	-- 锁定和"已上架"要分开说：锁定用 LOCKED（与格子里一致），已上架才是 CANNOT BE SOLD
	local sellLabel
	if sellable then
		sellLabel = Loc.get("INV_POPUP_SELL", { Util.commaFormat(payoutOf(stack)) })
	elseif stack.locked == true then
		sellLabel = Loc.get("INV_LOCKED_ACTION")
	else
		sellLabel = Loc.get("INV_POPUP_NOSELL")
	end
	elements.popupSellButton.Text = sellLabel
	elements.popupSellButton.Active = sellable
	elements.popupSellButton.AutoButtonColor = sellable
	elements.popupSellButton.BackgroundColor3 = sellable and Config.UI.COLORS.Positive or Config.UI.COLORS.Surface
	elements.popupSellButton.TextColor3 = sellable and Config.UI.COLORS.Background or Config.UI.COLORS.TextDim
	-- 锁定按钮：锁定后显示 UNLOCK；SELL 已在上面被置灰并改成 CANNOT BE SOLD
	local lockButton = elements.popupLockButton
	if lockButton then
		local locked = stack.locked == true
		lockButton.Visible = true
		lockButton.Text = Loc.get(locked and "INV_UNLOCK" or "INV_LOCK")
		lockButton.BackgroundColor3 = locked and Config.UI.COLORS.Negative or Config.UI.COLORS.SurfaceHi
		lockButton.TextColor3 = locked and Config.UI.COLORS.Background or Config.UI.COLORS.Text
	end
	elements.popupOverlay.Visible = true
	-- 需求 #4：详情弹出时锁住背后列表，滚轮缩放不再带动列表
	if elements.scroll then elements.scroll.ScrollingEnabled = false end
	local frame = elements.popupPreview
	if frame then
		local vf = frame:FindFirstChild("PopupViewport")
		if not vf then
			vf = Instance.new("ViewportFrame")
			vf.Name = "PopupViewport"
			vf.BackgroundTransparency = 1
			vf.Size = UDim2.fromScale(1, 1)
			vf.ZIndex = (elements.popupPreviewIcon and elements.popupPreviewIcon.ZIndex or 10) + 1
			vf.Parent = frame
		end
		if detailViewport then
			pcall(function()
				detailViewport:clear()
			end)
		else
			detailViewport = ItemViewport.mount(frame, { frame = vf })
		end
		local baseId = stack.itemId or stack.model or stack.id
		if baseId and detailViewport then
			local threshold = (Config.Items and Config.Items.BROKEN_THRESHOLD) or 30
			local broken = (tonumber(stack.integrity) or 100) < threshold
			local wanted = broken and (baseId .. "__worn") or baseId
			local okModel, used = pcall(detailViewport.showModel, detailViewport, wanted, stack.quality)
			if not okModel then
				used = nil
			end
			elements.popupPreviewIcon.Visible = (used == nil)
		end
	end
end

local function closeDetail(elements)
	detailUid = nil
	elements.popupOverlay.Visible = false
	if elements.scroll then elements.scroll.ScrollingEnabled = true end
	if detailViewport then
		pcall(function()
			detailViewport:destroy()
		end)
		detailViewport = nil
	end
	if elements.popupPreviewIcon then
		elements.popupPreviewIcon.Visible = true
	end
end

-- ===================== 任务 1：仓库式格子墙 =====================
--[[ 容量 → 格子墙列数/行数
	1) 先对齐拍卖仓库的三档口径（Config.Rooms.TIERS：24→8×3 / 36→9×4 / 60→12×5），
	   这样清点页和物品栏看起来是同一堵墙。
	2) 其它容量（例如 95）没有现成档位，用"接近正方形"推：
	   cols = ceil(sqrt(cap * 4/3))，rows = ceil(cap / cols) → 95 得 12×8 = 96 格。
	3) 上限 MAX_GRID_CELLS：避免异常存档（MAX_SLOTS 允许 100000）真的去画十万个 Frame，
	   超出的物品走下方兜底列表，仍然可访问。
]]
local function gridDimsFor(capacity)
	local cap = math.clamp(math.floor(tonumber(capacity) or 1), 1, MAX_GRID_CELLS)
	local tiers = (Config.Rooms and Config.Rooms.TIERS) or {}
	for _, tier in ipairs(tiers) do
		local tierCap = math.floor(tonumber(tier.lotCapacity) or -1)
		local gridW = math.floor(tonumber(tier.gridW) or 0)
		local gridH = math.floor(tonumber(tier.gridH) or 0)
		if tierCap == cap and gridW > 0 and gridH > 0 then
			return gridW, gridH
		end
	end
	local cols = math.max(1, math.ceil(math.sqrt(cap * 4 / 3)))
	local rows = math.max(1, math.ceil(cap / cols))
	return cols, rows
end

--[[ 和 Core/AuctionRoom.lua 的 bestRectFor 同一套规则（客户端自带一份，不去 require 服务端文件）：
	1→1×1 / 2→1×2 / 3→1×3 / 4→2×2 / 5→1×5 / 6→2×3 / 8→2×4 / 9→3×3 …
	= 取"宽最接近 sqrt(cap) 的整数因子"，保证 w × h == capacity 严格成立 ]]
local function bestRectFor(capacity)
	local cap = math.max(1, math.floor(tonumber(capacity) or 1))
	local bestW, bestH = 1, cap
	for w = 1, math.floor(math.sqrt(cap)) do
		if cap % w == 0 then
			bestW, bestH = w, math.floor(cap / w)
		end
	end
	return bestW, bestH
end

--[[ 首次适配装箱：行优先（gy 外层、gx 内层），每件先试原朝向再试转 90°，两边都行就按行的先后取。
	items 顺序 = 当前排序结果，所以 SORT 会改变物品落位。
	返回 placed = { { item, gx, gy, gw, gh }, … }，overflow = 放不下的 stack 列表（不丢，交给兜底条）]]
local function packGrid(items, gridW, gridH)
	local occupied = {}
	for row = 0, gridH - 1 do
		occupied[row] = {}
	end
	local placed, overflow = {}, {}
	for _, stack in ipairs(items) do
		local baseW, baseH = bestRectFor(stack.capacity)
		local orientations = { { baseW, baseH }, { baseH, baseW } }
		local hit = nil
		for _, rect in ipairs(orientations) do
			local pw, ph = rect[1], rect[2]
			if pw <= gridW and ph <= gridH then
				for gy = 0, gridH - ph do
					for gx = 0, gridW - pw do
						local free = true
						for y = gy, gy + ph - 1 do
							local flags = occupied[y]
							for x = gx, gx + pw - 1 do
								if flags[x] then
									free = false
									break
								end
							end
							if not free then break end
						end
						if free then
							hit = { pw, ph, gx, gy }
							break
						end
					end
					if hit then break end
				end
			end
			if hit then break end
		end
		if hit then
			local pw, ph, gx, gy = hit[1], hit[2], hit[3], hit[4]
			for y = gy, gy + ph - 1 do
				local flags = occupied[y]
				for x = gx, gx + pw - 1 do
					flags[x] = true
				end
			end
			table.insert(placed, { item = stack, gx = gx, gy = gy, gw = pw, gh = ph })
		else
			table.insert(overflow, stack)
		end
	end
	return placed, overflow
end

--[[ 锁定标记：WarehouseGrid 现在按格增量重建（未变的格子复用实例），所以对复用的格子也要补打一遍。
	幂等：已存在就复用，解锁就删掉。左下角由选中徽章（绿点）占着，这里放右上角红色角标 + 红描边。]]
local function stampLock(box, locked)
	local stroke = box:FindFirstChild("LockStroke")
	local badge = box:FindFirstChild("LockBadge")
	if not locked then
		if stroke then stroke:Destroy() end
		if badge then badge:Destroy() end
		return
	end
	if stroke == nil then
		stroke = Instance.new("UIStroke")
		stroke.Name = "LockStroke"
		stroke.Color = Config.UI.COLORS.Negative
		stroke.Thickness = 2
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = box
	end
	if badge == nil then
		badge = Instance.new("TextLabel")
		badge.Name = "LockBadge"
		badge.BackgroundColor3 = Config.UI.COLORS.Negative
		badge.BackgroundTransparency = 0
		badge.BorderSizePixel = 0
		badge.Font = Enum.Font.GothamBold
		badge.Text = Loc.get("INV_LOCK_BADGE")
		badge.TextColor3 = Config.UI.COLORS.Background
		badge.TextSize = 10
		badge.TextScaled = false
		badge.TextXAlignment = Enum.TextXAlignment.Center
		badge.Size = UDim2.fromOffset(0, 13)
		badge.AutomaticSize = Enum.AutomaticSize.X
		badge.Position = UDim2.new(1, -5, 0, 5)
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.ZIndex = box.ZIndex + 3
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 3)
		pad.PaddingRight = UDim.new(0, 3)
		pad.Parent = badge
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = badge
		badge.Parent = box
	end
end

local function paintLockMarks()
	if gridInstance == nil then return end
	for _, item in ipairs(gridItems) do
		local box = gridInstance:getBox(item.uid)
		if box ~= nil and box.Parent ~= nil then
			local stack = lastByUid[item.uid]
			stampLock(box, stack ~= nil and stack.locked == true)
		end
	end
end

local function ensureGrid(elements)
	if gridInstance ~= nil then return end
	local area = elements.gridArea
	if area == nil then return end
	gridInstance = WarehouseGrid.mount(area, {
		-- 物品栏不做盲盒：有图直接出图（破损版 image 已由 Item.toClientSnapshot 换成 __worn）
		revealed = true,
		zIndex = 3,
		onCellClick = function(item)
			-- 空格子根本没有 TextButton / 没有回调，所以"点空格无反应"是天然的
			if item == nil or item.uid == nil then return end
			openDetail(InventoryPage.elements or elements, item.uid)
		end,
	})
end

--[[ 兜底条出现/消失时重排主区：默认格子卡吃满 gridTop→gridBottom，
	有放不下的物品时让出 overflowHeight + 0.008 给它。]]
local function layoutGrid(elements, hasOverflow)
	local card = elements.gridCard
	if card == nil then return end
	local gridTop = elements.gridTop or 0.322
	local gridBottom = elements.gridBottom or 0.903
	local width = elements.gridWidthScale or 0.62
	local cardBottom = gridBottom
	if hasOverflow then
		cardBottom = gridBottom - (elements.overflowHeight or 0.108) - 0.008
		if elements.overflowArea then
			elements.overflowArea.Position = UDim2.new(0.5, 0, cardBottom + 0.008, 0)
		end
	end
	card.Size = UDim2.new(width, 0, math.max(0.16, cardBottom - gridTop), 0)
end

--[[ 放不下的物品（超容量兜底）：格子墙下方一条紧凑列表，保证玩家不丢东西。
	点一行仍然打开同一个物品详情弹窗，从弹窗里卖。]]
local function renderOverflow(elements, overflow)
	local area = elements.overflowArea
	if area == nil then return end
	local count = #overflow
	area.Visible = (count > 0)
	if count == 0 then
		for index = 1, #overflowPool do
			overflowPool[index].row.Visible = false
		end
		return
	end
	if elements.overflowLabel and elements.overflowLabel.Text == "" then
		-- 这条兜底条理论上永远不出现，所以文案延迟到真出现时再取（缺键也只在此时告警）
		elements.overflowLabel.Text = Loc.get("INV_OVERFLOW_TITLE")
	end
	for index, stack in ipairs(overflow) do
		local row = overflowPool[index]
		if row == nil then
			row = UIBuilder.createBulkRow(elements.overflowScroll)
			overflowPool[index] = row
			row.row.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1
					and input.UserInputType ~= Enum.UserInputType.Touch then
					return
				end
				local uid = row.uid
				if uid == nil or lastByUid[uid] == nil then return end
				openDetail(InventoryPage.elements, uid)
			end)
		end
		row.uid = stack.uid
		row.row.Visible = true
		row.row.LayoutOrder = index
		local sellable = isSellable(stack)
		row.nameLabel.Text = stack.name or "-"
		row.qualityLabel.Text = Quality.label(stack.quality)
		row.qualityLabel.TextColor3 = readableQualityColor(stack.quality)
		row.payoutLabel.Text = sellable and Util.commaFormat(payoutOf(stack)) or Loc.get("INV_LOCKED")
		row.payoutLabel.TextColor3 = sellable and Config.UI.COLORS.Text or Config.UI.COLORS.TextDim
		local image = imageOf(stack)
		if row.image ~= image then
			row.image = image
			row.icon.Image = image
		end
		row.setSelected(false)
	end
	for index = count + 1, #overflowPool do
		overflowPool[index].row.Visible = false
	end
end

-- ===================== 任务 2：锁定意图结算 =====================
--[[ 每次 render 之前跑：以本地意图压住服务端旧值
	· 服务端值追上意图 → 清意图（从此以服务端为准）
	· 物品没了 → 清意图
	· 超过 TTL 还没确认 → 清意图（UI 立刻回到服务端值 = 回滚），此前只补发过一次
]]
local function resolveLockIntents(now)
	if next(lockIntent) == nil then return end
	local resolved = {}
	for uid, intent in pairs(lockIntent) do
		local stack = lastByUid[uid]
		if stack == nil then
			table.insert(resolved, uid)
		elseif (stack.locked == true) == intent.locked then
			table.insert(resolved, uid)
		elseif now >= intent.expireAt then
			table.insert(resolved, uid)
		elseif not intent.retried and now >= intent.retryAt then
			intent.retried = true
			intent.expireAt = now + LOCK_INTENT_TTL
			Net.fireServer("LockItem", { uid = uid, locked = intent.locked })
			stack.locked = intent.locked
		else
			-- 还没被确认：压住服务端旧值，SELL 判定就不会再看到旧的 locked
			stack.locked = intent.locked
		end
	end
	for _, uid in ipairs(resolved) do
		lockIntent[uid] = nil
	end
end

-- ===================== 主列表 =====================
render = function(elements)
	elements = elements or InventoryPage.elements
	if elements == nil then return end
	local inv = PlayerState.localPlayer and PlayerState.localPlayer.inventory
	if inv == nil then return end
	local raw = inv.items or {}
	local stats = inv.stats or {}

	-- 服务端存档里的排序偏好在数据推送时生效（本地刚操作过的 2 秒内不算）
	syncSortFromServer()

	local now = os.clock()

	lastByUid = {}
	for _, stack in ipairs(raw) do
		lastByUid[stack.uid] = stack
	end
	-- 任务 2：未确认的锁定意图要先压住服务端旧值，再统计 Locked / 决定 SELL 是否可点
	resolveLockIntents(now)

	local lockedCount = 0
	for _, stack in ipairs(raw) do
		if stack.locked == true then lockedCount += 1 end
	end
	updateLockedCount(elements, lockedCount)
	paintSort(elements)

	for uid, deadline in pairs(pending) do
		if lastByUid[uid] == nil or now > deadline then
			pending[uid] = nil
		end
	end

	local hiddenSlots, hiddenValue, hiddenProfit = 0, 0, 0
	local items = {}
	for _, stack in ipairs(raw) do
		local pendingDeadline = pending[stack.uid]
		if pendingDeadline ~= nil and os.clock() >= pendingDeadline then
			pending[stack.uid] = nil
			pendingDeadline = nil
		end
		if pendingDeadline ~= nil then
			hiddenSlots += stack.capacity or 1
			hiddenValue += stack.finalPrice or 0
			hiddenProfit += (stack.finalPrice or 0) - (stack.paidPrice or 0)
		else
			table.insert(items, stack)
		end
	end
	itemOrder = sortItems(items)

	for uid in pairs(selected) do
		local stack = lastByUid[uid]
		if stack == nil or pending[uid] or not isSellable(stack) then
			selected[uid] = nil
		end
	end

	local usedSlots = math.max(0, (stats.usedSlots or 0) - hiddenSlots)
	local marketValue = math.max(0, (stats.totalMarketValue or 0) - hiddenValue)
	local profit = (stats.profit or 0) - hiddenProfit
	elements.slotsLabel.Text = Loc.get("INV_SLOTS", { tostring(usedSlots), tostring(inv.maxSlots or 0) })
	elements.valueLabel.Text = Loc.get("INV_MARKET_VALUE", { Util.commaFormat(marketValue) })
	if profit > 0 then
		elements.profitLabel.Text = Loc.get("INV_TOTAL_PROFIT", { "+" .. Util.commaFormat(profit) })
	elseif profit < 0 then
		elements.profitLabel.Text = Loc.get("INV_TOTAL_PROFIT", { "-" .. Util.commaFormat(math.abs(profit)) })
	else
		elements.profitLabel.Text = Loc.get("RESULT_BREAKEVEN")
	end
	elements.profitLabel.TextColor3 = profitColor(profit)

	-- ===== 格子墙（任务 1）：容量 → gridW×gridH，装箱全在客户端算 =====
	ensureGrid(elements)
	local gridW, gridH = gridDimsFor(inv.maxSlots or stats.maxSlots or 0)
	local placed, overflowItems = packGrid(itemOrder, gridW, gridH)
	local hasOverflow = #overflowItems > 0
	gridItems = {}
	for _, entry in ipairs(placed) do
		local stack = entry.item
		local image = imageOf(stack)
		iconByUid[stack.uid] = image
		table.insert(gridItems, {
			uid = stack.uid,
			gx = entry.gx, gy = entry.gy, gw = entry.gw, gh = entry.gh,
			quality = stack.quality,
			itemId = stack.itemId,
			capacity = stack.capacity,
			integrity = stack.integrity,
			image = image,
		})
	end
	-- 兜底条出现时先把格子卡让位，再交给 WarehouseGrid 量容器（否则会按旧尺寸算格子边长）
	layoutGrid(elements, hasOverflow)
	if gridInstance then
		gridInstance:setData(gridW, gridH, gridItems)
		paintLockMarks()
		local needRebuild = false
		if hasOverflow ~= lastOverflow then
			lastOverflow = hasOverflow
			needRebuild = true
		elseif elements.gridArea.AbsoluteSize.X < 10 then
			-- 容器还没量到尺寸（页面刚创建）：下一帧补一次
			needRebuild = true
		elseif #gridItems > 0 and gridInstance:getBox(gridItems[1].uid) == nil then
			-- 首帧容器尺寸还没落定，WarehouseGrid 主动放弃了这次建格：下一帧补一次
			needRebuild = true
		end
		if needRebuild then
			if gridRetries < 3 then
				gridRetries += 1
				task.defer(function()
					render(elements)
				end)
			end
		else
			gridRetries = 0
		end
	end
	renderOverflow(elements, overflowItems)
	elements.emptyLabel.Visible = (#itemOrder == 0)
	if elements.emptyIcon then elements.emptyIcon.Visible = (#itemOrder == 0) end

	-- 详情弹窗跟随数据：物品没了就关掉，还在就刷新
	if detailUid ~= nil then
		if lastByUid[detailUid] == nil or pending[detailUid] then
			closeDetail(elements)
		else
			openDetail(elements, detailUid)
		end
	end
	-- 批量面板可见时同步刷新
	if elements.bulkOverlay.Visible then
		renderBulk(elements)
	else
		updateBulkFooter(elements)
	end
end

--[[ 多选面板（bulkOverlay）保留：格子墙没有勾选框之后 BULK SELL 直连"全卖未锁定"，
	面板暂时没有入口，但它的行池 / 汇总 / 二次确认仍可用 —— 以后要做"手动挑几件卖"
	把 openBulk 接回某个按钮即可（原来就是 bulkSellButton 打开的）。]]
local function closeBulk(elements)
	selected = {}
	elements.bulkOverlay.Visible = false
	render(elements)
end

local function commitBatch(elements)
	local uids = {}
	for uid in pairs(selected) do
		local stack = lastByUid[uid]
		if stack and isSellable(stack) and not pending[uid] then
			table.insert(uids, uid)
			pending[uid] = os.clock() + 5
		end
	end
	selected = {}
	elements.confirmOverlay.Visible = false
	if #uids == 0 then
		renderBulk(elements)
		return
	end
	elements.bulkOverlay.Visible = false
	render(elements)
	Net.fireServer("SellItems", { uids = uids })
end

local function openConfirm(elements)
	local count, coins = selectionSummary()
	if count == 0 then return end
	elements.confirmTitle.Text = Loc.get("INV_CONFIRM_TITLE", { tostring(count) })
	elements.confirmBody.Text = Loc.get("INV_CONFIRM_BODY", { Util.commaFormat(coins) })
	elements.confirmOverlay.Visible = true
	UIBuilder.popIn(elements.confirmOverlay:FindFirstChild("ConfirmDialog"), 0.94)
end

--[[ BULK SELL（任务 1 之后没有勾选框了）：
	"批量"= 选上全部未锁定的物品（已提交未回包的跳过），仍走原来的二次确认弹窗。
	锁定件不参与 —— 和 INV_LOCK_HINT 的承诺一致。]]
local function openBulkSellAll(elements)
	selected = {}
	local total = 0
	for _, stack in ipairs(itemOrder) do
		if isSellable(stack) and not pending[stack.uid] then
			selected[stack.uid] = true
			total += 1
		end
	end
	if total == 0 then
		selected = {}
		return
	end
	openConfirm(elements)
end

function InventoryPage.onRegistered(frame, elements)
	InventoryPage.frame = frame
	InventoryPage.elements = elements
	elements.backButton.MouseButton1Click:Connect(function()
		if PlayerState.room and PlayerState.localPlayer.roomId then
			PlayerState.requestView("RoomWaiting")
		else
			PlayerState.requestView("Lobby")
		end
	end)
	elements.popupClose.MouseButton1Click:Connect(function()
		closeDetail(elements)
	end)
	elements.popupOverlay.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			closeDetail(elements)
		end
	end)
	elements.popupSellButton.MouseButton1Click:Connect(function()
		local uid = detailUid
		if uid == nil then return end
		local stack = lastByUid[uid]
		if stack == nil or not isSellable(stack) then return end
		local stamp = os.clock()
		if stamp < singleCooldown then return end
		singleCooldown = stamp + 0.25
		pending[uid] = os.clock() + 5
		selected[uid] = nil
		closeDetail(elements)
		render(elements)
		Net.fireServer("SellItems", { uids = { uid } })
	end)
	elements.bulkSellButton.MouseButton1Click:Connect(function()
		openBulkSellAll(elements)
	end)
	elements.bulkSelectAll.MouseButton1Click:Connect(function()
		local count = selectionSummary()
		local total = 0
		for _, stack in ipairs(itemOrder) do
			if isSellable(stack) then total += 1 end
		end
		if false then -- SELECT ALL 只做补全，清空交给 CLEAR 按钮
			selected = {}
		else
			selected = {}
			for _, stack in ipairs(itemOrder) do
				if isSellable(stack) then selected[stack.uid] = true end
			end
		end
		renderBulk(elements)
	end)
	elements.bulkClear.MouseButton1Click:Connect(function()
		selected = {}
		renderBulk(elements)
	end)
	elements.bulkCancel.MouseButton1Click:Connect(function()
		closeBulk(elements)
	end)
	elements.bulkSell.MouseButton1Click:Connect(function()
		openConfirm(elements)
	end)
	elements.confirmYes.MouseButton1Click:Connect(function()
		commitBatch(elements)
	end)
	elements.confirmNo.MouseButton1Click:Connect(function()
		elements.confirmOverlay.Visible = false
	end)
	elements.confirmOverlay.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			elements.confirmOverlay.Visible = false
		end
	end)
	-- ===== 排序面板 =====
	if elements.sortButton then
		elements.sortButton.MouseButton1Click:Connect(function()
			local showing = not elements.sortPanel.Visible
			elements.sortPanel.Visible = showing
			elements.sortScrim.Visible = showing
			paintSort(elements)
		end)
	end
	if elements.sortDismiss then
		elements.sortDismiss.MouseButton1Click:Connect(function()
			hideSortPanel(elements)
		end)
	end
	if elements.sortRows then
		for _, key in ipairs(SORT_KEYS) do
			local row = elements.sortRows[key]
			if row then
				row.asc.MouseButton1Click:Connect(function()
					applySort(elements, key, false)
				end)
				row.desc.MouseButton1Click:Connect(function()
					applySort(elements, key, true)
				end)
			end
		end
	end
	-- ===== 锁定 =====
	if elements.popupLockButton then
		elements.popupLockButton.MouseButton1Click:Connect(function()
			local uid = detailUid
			if uid == nil then return end
			local stack = lastByUid[uid]
			if stack == nil then return end
			requestLock(elements, uid, not (stack.locked == true))
		end)
	end
	-- ===== 失败回滚（任务 2 配套）=====
	-- LockItem 失败：把还没被服务端确认的意图全部作废，locked 回到 previous（= 服务端值）
	-- SellItems 失败：立刻清 pending，把乐观隐藏的物品放回格子墙，别让玩家以为东西没了
	table.insert(connections, Net.onClientEvent("GameEvent", function(eventName, payload)
		if eventName ~= "InventoryActionFailed" or type(payload) ~= "table" then return end
		if payload.action == "LockItem" and next(lockIntent) ~= nil then
			local previous = {}
			for uid, intent in pairs(lockIntent) do
				previous[uid] = intent.previous
			end
			lockIntent = {}
			for uid, wasLocked in pairs(previous) do
				local stack = lastByUid[uid]
				if stack ~= nil then stack.locked = wasLocked == true end
			end
			render(elements)
		elseif payload.action == "SellItems" and next(pending) ~= nil then
			pending = {}
			render(elements)
		end
	end))
	table.insert(connections, PlayerState.subscribe("localPlayer", function()
		render(elements)
	end))
end

function InventoryPage.onShow(frame, elements)
	InventoryPage.elements = elements
	selected = {}
	pending = {}
	lockIntent = {}
	detailUid = nil
	gridRetries = 0
	lastOverflow = false
	elements.confirmOverlay.Visible = false
	elements.bulkOverlay.Visible = false
	elements.popupOverlay.Visible = false
	hideSortPanel(elements)
	render(elements)
end

function InventoryPage.onHide() end

return InventoryPage
