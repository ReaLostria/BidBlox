-- RoomPage：仓库预览（格子化）
-- 竞价期间：每件物品只显示「品质色边框 + 问号」，点击看品质/完整度/占格
-- 拍成后（reveal）：显示真实图标
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local Quality = require(BidBlox.Modules:WaitForChild("Quality"))
local PlayerState = require(BidBlox.Modules:WaitForChild("PlayerState"))
local UIBuilder = require(BidBlox.UI:WaitForChild("UIBuilder"))

local RoomPage = {}
local connections = {}
local lastRoomId = nil
local selectedUid = nil

local function formatTime(seconds)
	seconds = math.max(0, math.floor(seconds or 0))
	return string.format("%d:%02d", math.floor(seconds / 60) % 60, seconds % 60)
end

-- 品质分布条
local function renderBreakdown(bar, breakdown)
	for _, child in ipairs(bar:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end
	local x = 0
	for _, entry in ipairs(breakdown or {}) do
		local width = math.max(0.02, entry.percent or 0)
		local seg = Instance.new("Frame")
		seg.Name = entry.quality
		seg.BackgroundColor3 = Quality.color(entry.quality)
		seg.BorderSizePixel = 0
		seg.Size = UDim2.fromScale(width, 1)
		seg.Position = UDim2.fromScale(x, 0)
		seg.ZIndex = bar.ZIndex + 1
		seg.Parent = bar
		x += width
	end
	if x < 1 then
		local rest = Instance.new("Frame")
		rest.Name = "Remainder"
		rest.BackgroundColor3 = Config.UI.COLORS.Surface
		rest.BorderSizePixel = 0
		rest.Size = UDim2.fromScale(1 - x, 1)
		rest.Position = UDim2.fromScale(x, 0)
		rest.ZIndex = bar.ZIndex + 1
		rest.Parent = bar
	end
end

-- 打开某件物品的详情弹窗
local function showPopup(elements, item)
	if item == nil then return end
	selectedUid = item.uid

	local revealed = item.name ~= nil
	local color = Quality.color(item.quality)

	elements.popupQuality.Text = Quality.label(item.quality)
	elements.popupQuality.TextColor3 = color
	elements.popupTitle.Text = revealed and tostring(item.name) or Loc.get("TEXT_UNKNOWN")
	elements.popupIntegrity.Text = Loc.get("INV_INTEGRITY", { tostring(item.integrity or 0) })
	elements.popupSlots.Text = Loc.get("ROOM_CAPACITY", { tostring(item.capacity or 1) })
	elements.popupHint.Text = revealed and "" or Loc.get("WAREHOUSE_HIDDEN")
	elements.popup.Visible = true
end

local function hidePopup(elements)
	selectedUid = nil
	elements.popup.Visible = false
end

-- 渲染仓库网格
--[[ 仓库格子视图：抽到 UI/WarehouseGrid，拍卖页与清点页共用 ]]
local WarehouseGrid = require(script.Parent.Parent:WaitForChild("WarehouseGrid"))

local function renderGrid(elements, room)
	local area = elements.warehouseArea
	if area == nil then
		return
	end
	if elements.warehouseGrid == nil then
		elements.warehouseGrid = WarehouseGrid.mount(area, {
			revealed = false,
			onCellClick = function(item)
				showPopup(elements, item)
			end,
		})
	end
	elements.warehouseGrid:setData(room.gridW, room.gridH, room.items)
end

local function render(elements)
	elements = elements or RoomPage.elements
	if elements == nil then return end
	local room = PlayerState.room
	if room == nil then return end

	elements.roomName.Text = room.roomName or "-"
	local themeColor = UIBuilder.themeColor(room.theme)
	elements.roomName.TextColor3 = themeColor

	local feeText = (room.entryFee or 0) > 0
		and Loc.get("ROOMS_FEE", { Util.commaFormat(room.entryFee) })
		or Loc.get("ROOMS_FREE")
	elements.tierText.Text = Loc.get("TEXT_SEP_DASH", { feeText, Loc.get("ROOM_TIER", { tostring(room.tier) }) })
	elements.closesText.Text = Loc.get("ROOMS_CLOSES_IN", { formatTime(room.timeLeft) })

	elements.itemsText.Text = Loc.get("WAREHOUSE_ITEMS", { tostring(room.itemCount or 0) })
	elements.spaceText.Text = string.format("%s  (%s)",
		Loc.get("WAREHOUSE_SPACE", { tostring(room.totalCapacity or 0) }),
		Loc.get("ROOM_GRID_DIMS", { tostring(room.gridW or 0), tostring(room.gridH or 0) }))
	elements.startText.Text = Loc.get("WAREHOUSE_START") .. "  " .. Util.commaFormat(room.startingPrice or 0)

	renderBreakdown(elements.breakdownBar, room.qualityBreakdown)

	local legendParts = {}
	for _, entry in ipairs(room.qualityBreakdown or {}) do
		table.insert(legendParts, Loc.get("QUALITY_LEGEND", { Quality.label(entry.quality), tostring(entry.count) }))
	end
	elements.breakdownLegend.Text = table.concat(legendParts, "   ") .. "   -   " .. Loc.get("WAREHOUSE_HIDDEN")

	for index, label in ipairs(elements.npcLabels) do
		local npc = room.npcs and room.npcs[index]
		if npc then
			label.Text = tostring(npc.name or "?")
			label.Visible = true
		else
			label.Visible = false
		end
	end

	renderGrid(elements, room)

	-- 弹窗里如果选中的物品还在，刷新一次数据；不在就关掉
	if selectedUid then
		local stillThere = nil
		for _, item in ipairs(room.items or {}) do
			if item.uid == selectedUid then stillThere = item end
		end
		if stillThere then
			showPopup(elements, stillThere)
		else
			hidePopup(elements)
		end
	end

	local canOpen = room.canOpenBid == true
	elements.bidButton.Active = canOpen
	elements.bidButton.AutoButtonColor = canOpen
	elements.bidButton.BackgroundColor3 = canOpen and Config.UI.COLORS.Accent or Config.UI.COLORS.SurfaceHi
	elements.bidButton.Text = canOpen and Loc.get("WAREHOUSE_OPEN_BID") or Loc.get("AUCTION_IN_PROGRESS")
end

function RoomPage.onRegistered(frame, elements)
	RoomPage.frame = frame
	RoomPage.elements = elements

	elements.bidButton.MouseButton1Click:Connect(function()
		Net.fireServer("SelectLot", {})
	end)
	elements.leaveButton.MouseButton1Click:Connect(function()
		local roomId = PlayerState.localPlayer.roomId
		if roomId then Net.fireServer("LeaveRoom", { roomId = roomId }) end
	end)
	elements.popupClose.MouseButton1Click:Connect(function()
		hidePopup(elements)
	end)

	table.insert(connections, PlayerState.subscribe("room", function(newRoom)
		if newRoom and newRoom.roomId ~= lastRoomId then
			lastRoomId = newRoom.roomId
			hidePopup(elements)
		end
		render(elements)
	end))
end

function RoomPage.onShow(frame, elements)
	RoomPage.elements = elements
	lastRoomId = nil
	hidePopup(elements)
	task.defer(render, elements)
end

function RoomPage.onHide(frame, elements)
	if elements and elements.popup then elements.popup.Visible = false end
	selectedUid = nil
end

return RoomPage
