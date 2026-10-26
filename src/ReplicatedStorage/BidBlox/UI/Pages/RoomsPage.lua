-- RoomsPage：10 间 Garage 列表
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local UIBuilder = require(BidBlox:WaitForChild("UI"):WaitForChild("UIBuilder"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))

local RoomsPage = {}
local connections = {}
local pool = {}

local function formatTime(seconds)
	seconds = math.max(0, math.floor(seconds or 0))
	return string.format("%d:%02d", math.floor(seconds / 60) % 60, seconds % 60)
end

local function ensureCard(scroll, index)
	if pool[index] == nil then
		pool[index] = { elements = select(2, UIBuilder.createRoomCard(scroll, index)) }
		local entry = pool[index]
		entry.elements.enterButton.MouseButton1Click:Connect(function()
			local roomId = entry.elements.roomId
			if roomId then Net.fireServer("JoinRoom", { roomId = roomId }) end
		end)
	end
	return pool[index]
end

local function render(elements)
	elements = elements or RoomsPage.elements
	if elements == nil then return end
	local rooms = PlayerState.rooms or {}
	local coins = PlayerState.localPlayer.coins or 0
	local scroll = elements.scroll

	for index, summary in ipairs(rooms) do
		local entry = ensureCard(scroll, index)
		local el = entry.elements
		el.roomId = summary.roomId
		el.card.Visible = true
		el.card.LayoutOrder = index

		el.roomName.Text = summary.roomName or "-"
		local themeColor = UIBuilder.themeColor(summary.theme)
		if el.accent then el.accent.BackgroundColor3 = themeColor end
		if el.tierIcon then el.tierIcon.ImageColor3 = themeColor end
		-- 房名里已含 "Tier N"，这里改显示仓库网格尺寸（8x3 / 9x4 / 12x5），信息量更大
		el.tierPill.Visible = false -- 需求 #4：格数不展示
		el.tierPill.BackgroundColor3 = Config.UI.COLORS.SurfaceHi

		if (summary.entryFee or 0) > 0 then
			el.feeText.Text = Loc.get("ROOMS_FEE", { Util.commaFormat(summary.entryFee) })
			el.feeText.TextColor3 = Config.UI.COLORS.Accent
		else
			el.feeText.Text = Loc.get("ROOMS_FREE")
			el.feeText.TextColor3 = Config.UI.COLORS.Positive
		end

		el.itemsText.Text = Loc.get("WAREHOUSE_ITEMS", { tostring(summary.itemCount or 0) })
		el.startText.Visible = false -- 需求 #2：起拍价不展示
		el.npcText.Text = Loc.get("ROOMS_NPCS", { tostring(summary.npcCount or 0) })
		el.closesText.Text = Loc.get("ROOMS_CLOSES_IN", { formatTime(summary.timeLeft) })

		local affordable = coins >= (summary.entryFee or 0)
		el.enterButton.Active = affordable and not summary.isFull
		el.enterButton.AutoButtonColor = affordable
		if summary.isFull then
			el.enterButton.Text = Loc.get("ROOMS_FULL")
			el.enterButton.BackgroundColor3 = Config.UI.COLORS.SurfaceHi
		elseif not affordable then
			el.enterButton.Text = Loc.get("ROOMS_ENTRY_LOCK", { Util.commaFormat(summary.entryFee) })
			el.enterButton.BackgroundColor3 = Config.UI.COLORS.SurfaceHi
		else
			el.enterButton.Text = Loc.get("ROOMS_ENTER")
			el.enterButton.BackgroundColor3 = Config.UI.COLORS.AccentAlt
		end
	end

	for index = #rooms + 1, #pool do
		pool[index].elements.card.Visible = false
	end
end

function RoomsPage.onRegistered(frame, elements)
	RoomsPage.frame = frame
	RoomsPage.elements = elements
	elements.backButton.MouseButton1Click:Connect(function()
		PlayerState.requestView("Lobby")
	end)
	table.insert(connections, PlayerState.subscribe("rooms", function()
		render(elements)
	end))
end

function RoomsPage.onShow(frame, elements)
	RoomsPage.elements = elements
	render(elements)
end

function RoomsPage.onHide() end
function RoomsPage.refresh() render(RoomsPage.elements) end

return RoomsPage
