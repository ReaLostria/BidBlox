-- MenuPage：主菜单枢纽（7 个入口 + 排行榜面板）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local UIManager = require(BidBlox:WaitForChild("UI"):WaitForChild("UIManager"))

local MenuPage = {}
local connections = {}
local lastFetch = 0

local VIEWS = {
	Play = "Rooms", Inventory = "Inventory", Shop = "Shop",
	Character = "Character", Settings = "Settings",
}

--[[ 渲染右上角排行榜：名次 / 名字 / 总资产 ]]
local function renderLeaderboard(elements)
	local entry = elements.cards and elements.cards.Leaderboard
	if entry == nil or entry.rows == nil then return end

	local list = PlayerState.leaderboard or {}
	local localUserId = PlayerState.localPlayer.userId

	for index, row in ipairs(entry.rows) do
		local item = list[index]
		if item then
			row.Text = Loc.get("LEADERBOARD_ROW", {
				tostring(item.rank or index),
				tostring(item.name),
				Util.commaFormat(item.totalAssets or 0),
			})
			if item.userId == localUserId then
				row.TextColor3 = Config.UI.COLORS.Accent
			else
				row.TextColor3 = Config.UI.COLORS.TextMuted
			end
			row.Visible = true
		else
			row.Text = ""
			row.Visible = false
		end
	end

	if #list == 0 and entry.rows[1] then
		entry.rows[1].Text = Loc.get("LEADERBOARD_EMPTY")
		entry.rows[1].Visible = true
	end
end

local function refresh(elements)
	local state = PlayerState.localPlayer

	if elements.cards.Play then
		-- #29：原来写死 10；优先用服务端实际下发的房间数，拿不到再退回 Config.Rooms.ROOM_COUNT
		local open = type(PlayerState.rooms) == "table" and #PlayerState.rooms or nil
		elements.cards.Play.descLabel.Text = Loc.get("MENU_PLAY_DESC", {
			tostring(open or (Config.Rooms and Config.Rooms.ROOM_COUNT) or 10),
		})
	end
	if elements.cards.Inventory then
		local inv = state.inventory
		if inv then
			local used = (inv.stats and inv.stats.usedSlots) or 0
			elements.cards.Inventory.descLabel.Text = Loc.get("HUD_SLOTS", { tostring(used), tostring(inv.maxSlots or 0) })
		end
	end
	renderLeaderboard(elements)
end

--[[ 主动拉一次快照，让排行榜保持最新（限流 3 秒）]]
local function requestLeaderboard()
	local now = os.clock()
	if now - lastFetch < 3 then return end
	lastFetch = now
	task.spawn(function()
		local ok, snapshot = pcall(function()
			return Net.invokeServer("RequestSnapshot", "current")
		end)
		if ok and type(snapshot) == "table" and snapshot.leaderboard then
			PlayerState.applyLeaderboard(snapshot.leaderboard)
			if MenuPage.elements then renderLeaderboard(MenuPage.elements) end
		end
	end)
end

function MenuPage.onRegistered(frame, elements)
	MenuPage.frame = frame
	MenuPage.elements = elements

	for id, view in pairs(VIEWS) do
		local entry = elements.cards[id]
		if entry and entry.hit then
			entry.hit.MouseButton1Click:Connect(function()
				PlayerState.requestView(view)
			end)
		end
	end
	if elements.cards.Redeem and elements.cards.Redeem.hit then
		elements.cards.Redeem.hit.MouseButton1Click:Connect(function()
			UIManager.showHint(Loc.get("REDEEM_EMPTY"))
		end)
	end
	if elements.cards.Trade and elements.cards.Trade.hit then
		elements.cards.Trade.hit.MouseButton1Click:Connect(function() end)
	end

	table.insert(connections, PlayerState.subscribe("localPlayer", function()
		refresh(elements)
	end))
	table.insert(connections, PlayerState.subscribe("leaderboard", function()
		renderLeaderboard(elements)
	end))
end

function MenuPage.onShow(frame, elements)
	MenuPage.elements = elements
	refresh(elements)
	requestLeaderboard()
end

function MenuPage.onHide() end

return MenuPage
