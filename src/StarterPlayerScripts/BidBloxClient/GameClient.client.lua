--[[
	GameClient（客户端入口 / LocalScript，V2）

	职责：
	  1. 运行时构建 9 个页面并注册
	  2. 接收服务端权威推送并渲染
	  3. 严格按服务端的 view 字段切换页面
	  4. 数据未就绪时显示"加载中"遮罩，就绪后才进主界面
	  5. 音效：按钮点击 / 竞拍事件（占位音效静默降级）

	铁律：本脚本不改金币、房间、竞拍、物品栏、等级等任何权威数据。
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local SoundManager = require(BidBlox:WaitForChild("Util"):WaitForChild("SoundManager"))
local UIBuilder = require(BidBlox:WaitForChild("UI"):WaitForChild("UIBuilder"))
local UIManager = require(BidBlox:WaitForChild("UI"):WaitForChild("UIManager"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))

local localPlayer = Players.LocalPlayer

print(string.format("BidBlox: Client booting (v%s)", Config.VERSION))

-- ===== 0. 依赖 =====
local pageRoot = Util.waitForPath(BidBlox, "UI.Pages", 20)
if pageRoot == nil then
	error("BidBlox: UI.Pages not available")
end

local Controllers = {}
for _, name in ipairs({
	"MenuPage", "RoomsPage", "RoomPage", "AuctionPage", "HaulPage",
	"InventoryPage", "ShopPage", "SettingsPage", "ResultPage", "CharacterPage",
}) do
	local module = Util.waitForPath(pageRoot, name, 10)
	if module == nil then
		error(string.format("BidBlox: page controller [%s] not available", name))
	end
	Controllers[name] = require(module)
end

-- ===== 1. 构建界面 =====
local playerGui = localPlayer:WaitForChild("PlayerGui", 15)
if playerGui == nil then
	error("BidBlox: PlayerGui not available")
end

local screenGui = UIBuilder.buildScreenGui(playerGui)
local pagesFolder = screenGui:WaitForChild("Pages", 5)
if pagesFolder == nil then
	error("BidBlox: Pages folder missing")
end

UIManager.init(screenGui)
SoundManager.init()

local function buildPage(pageName, builderFn)
	local existing = pagesFolder:FindFirstChild(pageName)
	if existing then existing:Destroy() end
	local page, elements = builderFn(pagesFolder)
	page.Name = pageName
	return page, elements
end

local built = {
	{ "MenuPage", UIBuilder.buildMenuPage, Controllers.MenuPage },
	{ "RoomsPage", UIBuilder.buildRoomsPage, Controllers.RoomsPage },
	{ "RoomPage", UIBuilder.buildRoomPage, Controllers.RoomPage },
	{ "AuctionPage", UIBuilder.buildAuctionPage, Controllers.AuctionPage },
	{ "HaulPage", UIBuilder.buildHaulPage, Controllers.HaulPage },
	{ "InventoryPage", UIBuilder.buildInventoryPage, Controllers.InventoryPage },
	{ "ShopPage", UIBuilder.buildShopPage, Controllers.ShopPage },
	{ "SettingsPage", UIBuilder.buildSettingsPage, Controllers.SettingsPage },
	{ "ResultPage", UIBuilder.buildResultPage, Controllers.ResultPage },
	{ "CharacterPage", UIBuilder.buildCharacterPage, Controllers.CharacterPage },
}

for _, entry in ipairs(built) do
	local _, elements = buildPage(entry[1], entry[2])
	UIManager.registerPage(entry[1], entry[3], elements)
end

-- ===== 2. 音效：全局按钮点击 / 悬停 =====
--[[ 给所有 TextButton 挂点击与悬停音效（惰性、失败静默）]]
local lastHoverAt = 0
local function hookButtonExtras(button)
	button.MouseButton1Click:Connect(function()
		SoundManager.play("ButtonClick")
	end)
	button.MouseEnter:Connect(function()
		local now = os.clock()
		if now - lastHoverAt < 0.08 then return end
		lastHoverAt = now
		SoundManager.play("UIHover", 0.7)
	end)
end

for _, descendant in ipairs(screenGui:GetDescendants()) do
	if descendant:IsA("TextButton") then hookButtonExtras(descendant) end
end
screenGui.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("TextButton") then hookButtonExtras(descendant) end
end)

-- ===== 3. 服务端推送 =====

Net.onClientEvent("SyncPlayerData", function(payload)
	PlayerState.applyServerData(payload)
	SoundManager.applySettings(payload and payload.settings)
end)

Net.onClientEvent("UpdateRoomState", function(payload)
	PlayerState.applyRoomState(payload)
end)

Net.onClientEvent("AuctionResult", function(payload)
	if payload == nil then
		PlayerState.result = nil
		return
	end
	PlayerState.applyResult(payload)
	if payload.isLocalWinner ~= true and (payload.reason == "NpcWon" or payload.reason == "NoBidder") then
		SoundManager.play("AuctionLose", 0.9)
	end
end)

Net.onClientEvent("BidFeed", function(entry)
	-- #32：补一个本地时间戳，供出价流水做 4 秒淡出（服务端不参与 UI 计时）
	if type(entry) == "table" then
		entry.receivedAt = os.clock()
	end
	PlayerState.pushFeed(entry)
end)

Net.onClientEvent("GameEvent", function(eventName, payload)
	if eventName == "Toast" then
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
	elseif eventName == "RoomList" then
		if type(payload) == "table" then PlayerState.applyRoomList(payload.rooms) end
	elseif eventName == "RoomJoined" then
		SoundManager.play("RoomJoin")
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
	elseif eventName == "RoomLeft" then
		SoundManager.play("RoomLeave")
		PlayerState.applyRoomState(nil)
		PlayerState.result = nil
		PlayerState.clearFeed()
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
	elseif eventName == "RoomExpired" then
		SoundManager.play("RoomLeave")
		PlayerState.applyRoomState(nil)
		PlayerState.result = nil
		PlayerState.clearFeed()
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
	elseif eventName == "FeedClear" then
		PlayerState.clearFeed()
		PlayerState.result = nil
	elseif eventName == "RoomActionFailed" or eventName == "InventoryActionFailed" then
		if type(payload) == "table" and payload.text then
			UIManager.showToast(payload.text)
			SoundManager.play("UIError")
		end
	elseif eventName == "ItemLockChanged" then
		-- 批 3：服务端已确认锁定状态，弹一条轻提示（状态本身已随 SyncPlayerData 回来）
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text, 1.2) end
	elseif eventName == "SortModeChanged" then
		-- 排序偏好已落盘：刻意不提示，否则每点一次排序都刷屏
	elseif eventName == "BidAccepted" then
		if type(payload) == "table" then
			UIManager.showHint(payload.text or Loc.get("TOAST_BID_ACCEPTED", { tostring(payload.amount) }))
		end
		SoundManager.play("BidPlaced")
	elseif eventName == "BidRejected" then
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
		SoundManager.play("BidRejected")
	elseif eventName == "NpcDroppedOut" then
		if type(payload) == "table" and payload.npcName then
			UIManager.showHint(Loc.get("TOAST_NPC_DROPPED", { tostring(payload.npcName) }), 1.4)
		end
	elseif eventName == "WarehouseWon" then
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
		SoundManager.play("AuctionWin")
	elseif eventName == "HaulCommitted" then
		if type(payload) == "table" then
			UIManager.showHint(Loc.get("TOAST_HAUL_KEPT", { tostring(payload.kept or 0) }), 2.2)
		end
		SoundManager.play("CoinEarn")
	elseif eventName == "AuctionStarted" then
		if type(payload) == "table" and payload.text then UIManager.showHint(payload.text) end
		SoundManager.play("AuctionStart")
	elseif eventName == "ItemSold" or eventName == "ItemsSold" then
		if type(payload) == "table" and payload.text then UIManager.showToast(payload.text) end
		SoundManager.play("CoinEarn")
	elseif eventName == "LevelUp" then
		if type(payload) == "table" and payload.level then
			UIManager.showToast(Loc.get("RESULT_LEVELUP", { tostring(payload.level) }), 2.6)
		end
		SoundManager.play("LevelUp")
	elseif eventName == "UpgradeBought" then
		if type(payload) == "table" and payload.text then UIManager.showToast(payload.text) end
		SoundManager.play("CoinEarn")
	elseif eventName == "ProfilePending" then
		UIManager.showHint(Loc.get("TOAST_PROFILE_LOAD"))
	elseif eventName == "ProfileLoaded" then
		task.spawn(function()
			local ok, snapshot = pcall(function()
				return Net.invokeServer("RequestSnapshot", "current")
			end)
			if ok and type(snapshot) == "table" then
				if snapshot.player then
					PlayerState.applyServerData(snapshot.player)
					SoundManager.applySettings(snapshot.player.settings)
				end
				if snapshot.rooms then PlayerState.applyRoomList(snapshot.rooms) end
			if snapshot.leaderboard then PlayerState.applyLeaderboard(snapshot.leaderboard) end
				if snapshot.room then PlayerState.applyRoomState(snapshot.room) end
			end
			UIManager.setDataReady(true)
		end)
	elseif eventName == "Ready" then
		if type(payload) == "table" and payload.isNewProfile then
			UIManager.showHint(Loc.get("TOAST_PROFILE_NEW"))
		end
		UIManager.setDataReady(true)
	elseif eventName == "Welcome" then
		UIManager.showHint(Loc.get("TOAST_WELCOME"))
	end
end)

-- ===== 4. view -> 页面 =====

local VIEW_TO_PAGE = {
	Lobby = "MenuPage",
	Rooms = "RoomsPage",
	RoomWaiting = "RoomPage",
	Auction = "AuctionPage",
	HaulSelection = "HaulPage",
	Result = "ResultPage",
	Inventory = "InventoryPage",
	Shop = "ShopPage",
	Settings = "SettingsPage",
	Character = "CharacterPage",
}

local lastPageName = nil

local function decidePage()
	local view = PlayerState.localPlayer.view
	return VIEW_TO_PAGE[view] or "MenuPage"
end

local function applyPageDecision()
	local target = decidePage()
	if target == lastPageName then return end
	lastPageName = target
	UIManager.showPage(target)
end

PlayerState.subscribe("localPlayer", function()
	task.spawn(applyPageDecision)
end)
PlayerState.subscribe("room", function()
	task.spawn(applyPageDecision)
end)

-- ===== 5. 启动 =====

UIManager.setVisible(true)
UIManager.showPage("MenuPage")
UIManager.setDataReady(false)

-- 数据就绪判定：等第一次 SyncPlayerData，或超时后强制放行
task.spawn(function()
	local deadline = os.clock() + (Config.Loading.DATA_WAIT_TIMEOUT or 20)
	while os.clock() < deadline do
		if UIManager.isDataReady() then break end
		if PlayerState.localPlayer.userId ~= 0 then
			UIManager.setDataReady(true)
			break
		end
		task.wait(0.25)
	end
	if not UIManager.isDataReady() then
		warn("BidBlox: data wait timeout - entering UI anyway")
		UIManager.setDataReady(true)
	end
end)

-- 首次拉取权威快照
task.spawn(function()
	local ok, snapshot = pcall(function()
		return Net.invokeServer("RequestSnapshot", "current")
	end)
	if ok and type(snapshot) == "table" then
		if snapshot.player then
			PlayerState.applyServerData(snapshot.player)
			SoundManager.applySettings(snapshot.player.settings)
		end
		if snapshot.rooms then PlayerState.applyRoomList(snapshot.rooms) end
			if snapshot.leaderboard then PlayerState.applyLeaderboard(snapshot.leaderboard) end
		if snapshot.room then PlayerState.applyRoomState(snapshot.room) end
	end
end)

print("BidBlox: Client ready")
