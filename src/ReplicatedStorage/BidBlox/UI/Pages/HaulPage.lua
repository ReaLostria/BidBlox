-- HaulPage：拍成后「左仓库格子 / 右保留清单」双栏布局
-- 服务端权威：本地只维护"想保留哪些"的勾选状态，
-- 真正落地在 CommitHaul 里由服务端复核容量与合法性。
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local UIBuilder = require(BidBlox:WaitForChild("UI"):WaitForChild("UIBuilder"))
local WarehouseGrid = require(BidBlox:WaitForChild("UI"):WaitForChild("WarehouseGrid"))
local SoundManager = require(BidBlox:WaitForChild("Util"):WaitForChild("SoundManager"))
local ConfigAssets = require(BidBlox:WaitForChild("ConfigAssets"))

local HaulPage = {}
local connections = {}
local rowPool = {}
local kept = {}
local committed = false
local commitRequestedAt = 0
local lastRoomId = nil
local grid = nil

-- 盲盒揭示状态：纯客户端内存，按 roomId 分组，onHide 时清空。
-- 形如 [roomId] = { [uid] = true }；不写回服务端，也不持久化。
local revealState = {}

local function revealStore(room, create)
	if room == nil or room.roomId == nil then
		return nil
	end
	local id = tostring(room.roomId)
	local store = revealState[id]
	if store == nil and create then
		store = {}
		revealState[id] = store
	end
	return store
end

local function isRevealed(room, uid)
	local store = revealStore(room, false)
	return store ~= nil and store[uid] == true
end

-- 返回 true 表示这一下真的翻开了（第一次点）；之后恒为 false
local function revealItem(room, uid)
	local store = revealStore(room, true)
	if store == nil or uid == nil then
		return false
	end
	if store[uid] == true then
		return false
	end
	store[uid] = true
	return true
end

-- 揭示音效按品质挑：Epic 及以上用 RareReveal，其余用 SlotReveal
local function revealSound(item)
	local quality = item and item.quality
	if quality ~= nil and Quality.indexOf(quality) >= Quality.indexOf("Epic") then
		SoundManager.play("RareReveal", 0.85)
	else
		SoundManager.play("SlotReveal", 0.8)
	end
end

-- 返回 true 表示至少揭开了新的一件
local function revealAllItems(room)
	local store = revealStore(room, true)
	if store == nil then
		return false
	end
	local changed = false
	for _, item in ipairs(room.items or {}) do
		if item.uid ~= nil and store[item.uid] ~= true then
			store[item.uid] = true
			changed = true
		end
	end
	return changed
end

-- 注意：localPlayer.inventory 是服务端下发的"快照表"，不是带方法的对象。
local render
local preselect

local function freeSlots()
	local inv = PlayerState.localPlayer.inventory
	if inv == nil then
		return 0
	end
	local maxSlots = tonumber(inv.maxSlots) or 0
	local stats = inv.stats or {}
	local used = tonumber(stats.usedSlots) or tonumber(inv.usedSlots) or 0
	return math.max(0, maxSlots - used)
end

local function findItem(room, uid)
	for _, item in ipairs(room.items or {}) do
		if item.uid == uid then
			return item
		end
	end
	return nil
end

local function selectedStats(room)
	local used, value, count = 0, 0, 0
	for _, item in ipairs(room.items or {}) do
		if kept[item.uid] then
			used += item.capacity or 1
			value += item.finalPrice or 0
			count += 1
		end
	end
	return used, value, count
end

local function selectedUidList(room)
	local uids = {}
	for _, item in ipairs(room.items or {}) do
		if kept[item.uid] then
			table.insert(uids, item.uid)
		end
	end
	return uids
end

-- 尝试切换一件物品的保留状态，返回 true 表示成功
local function toggleKeep(uid)
	local room = PlayerState.room
	if room == nil or committed then
		return false
	end
	if kept[uid] then
		kept[uid] = nil
		return true
	end
	local item = findItem(room, uid)
	if item == nil then
		return false
	end
	local used = selectedStats(room)
	if used + (item.capacity or 1) > freeSlots() then
		local elements = HaulPage.elements
		if elements then
			elements.statusLabel.Text = Loc.get("HAUL_NOSPACE")
		end
		return false
	end
	kept[uid] = true
	return true
end

local function openDetail(uid)
	local room = PlayerState.room
	local elements = HaulPage.elements
	if room == nil or elements == nil then
		return
	end
	local item = findItem(room, uid)
	if item == nil then
		return
	end
	elements.itemPopup.show(item, {
		showPaid = false,
		actionText = kept[uid] and Loc.get("HAUL_UNTAKE") or Loc.get("HAUL_TAKE"),
		actionColor = kept[uid] and Config.UI.COLORS.SurfaceHi or Config.UI.COLORS.Positive,
		actionTextColor = kept[uid] and Config.UI.COLORS.Text or Config.UI.COLORS.Background,
		onAction = function()
			if toggleKeep(uid) then
				SoundManager.play(kept[uid] and "ItemCollect" or "UIToggle", 0.8)
			end
			elements.itemPopup.hide()
			render(elements)
		end,
	})
end

local function paintRow(row, item, index)
	local isKept = kept[item.uid] == true
	local revealed = isRevealed(PlayerState.room, item.uid)
	row.row.Visible = true
	row.row.LayoutOrder = index
	row.uid = item.uid
	if revealed then
		row.nameLabel.Text = item.name or "-"
		row.nameLabel.TextColor3 = Config.UI.COLORS.Text
		row.payoutLabel.Text = Util.commaFormat(math.floor((item.finalPrice or 0) * (Config.Economy and Config.Economy.SELL_REFUND_RATIO or 0.85)))
		row.payoutLabel.TextColor3 = Config.UI.COLORS.Text
		row.icon.Image = item.image or ""
	else
		-- 盲盒：名称与图标都藏起来，只留品质色做线索
		row.nameLabel.Text = Loc.get("HAUL_HIDDEN")
		row.nameLabel.TextColor3 = UIBuilder.readableQualityColor(item.quality)
		row.payoutLabel.Text = Loc.get("HAUL_HIDDEN")
		row.payoutLabel.TextColor3 = Config.UI.COLORS.TextDim
		row.icon.Image = ""
	end
	row.qualityLabel.Text = Quality.label(item.quality)
	row.qualityLabel.TextColor3 = UIBuilder.readableQualityColor(item.quality)
	row.setSelected(isKept)
end

render = function(elements)
	elements = elements or HaulPage.elements
	if elements == nil then
		return
	end
	local room = PlayerState.room
	if room == nil then
		return
	end

	elements.haulTimer.Text = Loc.get("HAUL_TIME", { tostring(math.floor(room.haulTimeLeft or 0)) })
	elements.paidLabel.Text = Loc.get("HAUL_PAID", { Util.commaFormat(room.highestBid or 0) })

	local free = freeSlots()
	local used, value, count = selectedStats(room)
	elements.spaceLabel.Text = Loc.get("HAUL_SPACE", { tostring(used), tostring(free) })
	elements.selectionLabel.Text = Loc.get("HAUL_SELECTED", { tostring(count), Util.commaFormat(value) })

	local over = used > free
	elements.spaceLabel.TextColor3 = over and Config.UI.COLORS.Negative or Config.UI.COLORS.Text
	if over or free <= 0 then
		elements.statusLabel.Text = Loc.get("HAUL_NOSPACE")
	elseif count <= 0 then
		elements.statusLabel.Text = Loc.get("HAUL_SELECT_ONE")
	else
		elements.statusLabel.Text = ""
	end

	elements.commitButton.Text = (count == 1)
		and Loc.get("HAUL_COMMIT_ONE")
		or Loc.get("HAUL_COMMIT", { tostring(count) })
	local canCommit = (not over) and (not committed) and (room.phase == "HaulSelection") and count > 0
	elements.commitButton.Active = canCommit
	elements.commitButton.AutoButtonColor = canCommit
	elements.commitButton.BackgroundColor3 = canCommit and Config.UI.COLORS.Positive or Config.UI.COLORS.SurfaceHi

	-- 左：仓库格子（揭示态）
	if grid == nil and elements.gridArea then
		grid = WarehouseGrid.mount(elements.gridArea, {
			revealed = true,
			-- 盲盒：每格是否露出图案由这里决定，揭示状态不存在 grid 里
			revealFilter = function(item)
				return isRevealed(PlayerState.room, item.uid)
			end,
			onCellClick = function(item)
				if item == nil or item.uid == nil then
					return
				end
				-- 第一次点：只翻开这一格；已翻开的格子再点才进详情
				if revealItem(PlayerState.room, item.uid) then
					revealSound(item)
					if grid then
						grid:refresh()
					end
					render(HaulPage.elements)
					return
				end
				openDetail(item.uid)
			end,
		})
	end
	if grid then
		grid:setData(room.gridW or 0, room.gridH or 0, room.items or {})
		grid:setSelectedUids(kept)
	end

	-- 右：保留清单
	local items = room.items or {}
	for index, item in ipairs(items) do
		local row = rowPool[index]
		if row == nil then
			row = UIBuilder.createBulkRow(elements.listScroll)
			local uidRef = { value = nil }
			row.uidRef = uidRef
			row.row.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1
					and input.UserInputType ~= Enum.UserInputType.Touch then
					return
				end
				local uid = uidRef.value
				if uid == nil or committed then
					return
				end
				-- 第一次点行：先揭示（不改变保留状态），已揭示的行才切换保留
				if revealItem(PlayerState.room, uid) then
					revealSound(findItem(PlayerState.room, uid))
					render(HaulPage.elements)
					return
				end
				if toggleKeep(uid) then
					SoundManager.play(kept[uid] and "ItemCollect" or "UIToggle", 0.75)
				end
				render(HaulPage.elements)
			end)
			rowPool[index] = row
		end
		row.uidRef.value = item.uid
		paintRow(row, item, index)
	end
	for index = #items + 1, #rowPool do
		rowPool[index].row.Visible = false
		rowPool[index].uidRef.value = nil
	end
end

-- 默认预选：按"单位容量价值"从高到低贪心装入
preselect = function(room)
	kept = {}
	if room == nil or room.items == nil then
		return
	end
	local free = freeSlots()
	if free <= 0 then
		return
	end
	local candidates = {}
	for _, item in ipairs(room.items) do
		table.insert(candidates, item)
	end
	table.sort(candidates, function(a, b)
		local av = (a.finalPrice or 0) / math.max(1, a.capacity or 1)
		local bv = (b.finalPrice or 0) / math.max(1, b.capacity or 1)
		return av > bv
	end)
	local used = 0
	for _, item in ipairs(candidates) do
		local capacity = item.capacity or 1
		if used + capacity <= free then
			kept[item.uid] = true
			used += capacity
		end
	end
end

function HaulPage.onRegistered(frame, elements)
	HaulPage.frame = frame
	HaulPage.elements = elements

	elements.commitButton.MouseButton1Click:Connect(function()
		local room = PlayerState.room
		if room == nil or committed then
			return
		end
		local uids = selectedUidList(room)
		if #uids == 0 then
			return
		end
		committed = true
		commitRequestedAt = os.clock()
		SoundManager.play("HaulConfirm", 0.9)
		Net.fireServer("CommitHaul", { uids = uids })
		render(elements)
	end)

	elements.takeAllButton.MouseButton1Click:Connect(function()
		if committed then
			return
		end
		preselect(PlayerState.room)
		SoundManager.play("ItemCollect", 0.8)
		render(elements)
	end)

	elements.clearButton.MouseButton1Click:Connect(function()
		if committed then
			return
		end
		kept = {}
		SoundManager.play("UIToggle", 0.7)
		render(elements)
	end)

	elements.revealAllButton.MouseButton1Click:Connect(function()
		local room = PlayerState.room
		if room == nil then
			return
		end
		if revealAllItems(room) then
			SoundManager.play("RareReveal", 0.8)
			if grid then
				grid:refresh()
			end
			render(elements)
		end
	end)

	table.insert(connections, PlayerState.subscribe("room", function(room)
		if room == nil then
			return
		end
		if room.roomId ~= lastRoomId then
			lastRoomId = room.roomId
			-- 盲盒状态按 roomId 分组；换到新房只保留新房的那一份
			revealState = { [tostring(room.roomId)] = {} }
			kept = {}
			committed = false
			commitRequestedAt = 0
			preselect(room)
		elseif committed and room.haulCommitted ~= true and os.clock() - commitRequestedAt > 1.0 then
			-- 服务端拒绝/超时：允许重试，不要把确认按钮永久锁死
			committed = false
			commitRequestedAt = 0
			elements.statusLabel.Text = Loc.get("TOAST_HAUL_FAILED")
			SoundManager.play("UIError", 0.8)
		end
		if room.haulCommitted == true then
			committed = true
		end
		render(elements)
	end))
end

function HaulPage.onShow(frame, elements)
	HaulPage.elements = elements
	local room = PlayerState.room
	lastRoomId = room and room.roomId or nil
	committed = false
	commitRequestedAt = 0
	preselect(room)
	render(elements)
	SoundManager.play("SlotReveal", 0.9)
end

function HaulPage.onHide()
	if HaulPage.elements and HaulPage.elements.itemPopup then
		HaulPage.elements.itemPopup.hide()
	end
	-- 盲盒状态只活在本次清点内：离开页面即清空
	revealState = {}
	if grid then
		grid:refresh()
	end
end


return HaulPage
