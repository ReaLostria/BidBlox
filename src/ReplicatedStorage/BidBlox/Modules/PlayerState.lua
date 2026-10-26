--[[
	PlayerState
	客户端只读投影层。只保存"服务端告诉我"的数据，用来渲染 UI。
	任何写入都必须来自服务端推送；客户端代码严禁直接改这里来"赢下竞拍"。

	与旧版的关键区别：不再有"全局竞拍状态"，而是"当前所在房间的状态"。
	没进房间时 room = nil，UI 只能显示房间列表。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local PlayerState = {}

-- 本地玩家（服务端 SyncPlayerData 写入）
PlayerState.localPlayer = {
	userId = 0,
	name = "",
	coins = 0,
	roomId = nil,          -- nil 表示不在任何房间
	view = "Lobby",        -- 服务端权威决定显示哪个页面
	trustScore = Config.Security.MAX_TRUST_SCORE,

	-- V2：等级与幸运
	level = 1,
	xp = 0,
	xpNeeded = 100,
	xpPercent = 0,
	luck = 0,
	characterId = "",
	-- 角色拥有制：默认只拥有 Bacon Hair，其余角色需购买解锁
	ownedCharacters = { [Config.Characters.DEFAULT_ID] = true },

	-- V2：设置（音量 / 静音），跨会话持久化
	settings = { sfxVolume = 1, musicVolume = 0.5, muted = false },

	stats = {},            -- 胜负 / 拍品统计（服务端下发）
	inventory = nil,       -- 物品栏快照（服务端下发，未收到前为 nil）
	persistence = nil,     -- 存档状态（仅用于调试展示）
}

-- 房间列表（服务端推送，未进房时用于选房）
PlayerState.rooms = {}

-- 排行榜快照（服务端权威，只读）
PlayerState.leaderboard = {}

-- 当前房间状态（服务端 UpdateRoomState 写入）
PlayerState.room = nil

-- 最近一次结算（服务端 AuctionResult 写入）
PlayerState.result = nil

-- 出价流水（服务端 BidFeed 写入，仅用于展示）
PlayerState.feed = {}

local listeners = {}

function PlayerState.subscribe(key, callback)
	listeners[key] = listeners[key] or {}
	table.insert(listeners[key], callback)
	return {
		Disconnect = function()
			local list = listeners[key]
			if not list then return end
			for index, fn in ipairs(list) do
				if fn == callback then
					table.remove(list, index)
					break
				end
			end
		end,
	}
end

local function notify(key)
	local list = listeners[key]
	if not list then return end
	for _, callback in ipairs(list) do
		task.spawn(callback, PlayerState[key])
	end
end

--[[
	请求切换自己的界面视图（Lobby / Inventory）。
	这只是"请求"：服务端校验通过后会通过 SyncPlayerData 回推真实 view，
	客户端不允许自行改写 PlayerState.localPlayer.view。
]]
function PlayerState.requestView(view)
	if type(view) ~= "string" then return false end
	local Net = require(ReplicatedStorage:WaitForChild("BidBlox"):WaitForChild("Util"):WaitForChild("Net"))
	Net.fireServer("ViewSelf", { view = view })
	return true
end


function PlayerState.applyServerData(payload)
	if type(payload) ~= "table" then
		warn("BidBlox: SyncPlayerData payload must be a table")
		return false
	end
	local current = PlayerState.localPlayer
	if type(payload.coins) == "number" then current.coins = payload.coins end
	if type(payload.userId) == "number" then current.userId = payload.userId end
	if type(payload.name) == "string" then current.name = payload.name end
	if type(payload.view) == "string" then current.view = payload.view end
	if type(payload.trustScore) == "number" then current.trustScore = payload.trustScore end

	-- V2：等级与幸运（HUD 的 Lv / 幸运百分比 / XP 条都靠这几个字段）
	if type(payload.level) == "number" then current.level = payload.level end
	if type(payload.xp) == "number" then current.xp = payload.xp end
	if type(payload.xpNeeded) == "number" then current.xpNeeded = payload.xpNeeded end
	if type(payload.xpPercent) == "number" then current.xpPercent = payload.xpPercent end
	if type(payload.luck) == "number" then current.luck = payload.luck end
	if type(payload.characterId) == "string" then current.characterId = payload.characterId end
	if type(payload.ownedCharacters) == "table" then
		current.ownedCharacters = Util.deepCopy(payload.ownedCharacters)
	end

	-- V2：设置（音量 / 静音）
	if type(payload.settings) == "table" then current.settings = Util.deepCopy(payload.settings) end

	-- 批 3：物品栏排序偏好（InventoryPage 的 SORT 面板进入时按这个初始化）
	if type(payload.sortMode) == "table" and type(payload.sortMode.key) == "string" then
		current.sortMode = {
			key = payload.sortMode.key,
			desc = payload.sortMode.desc == true,
		}
	end

	if type(payload.stats) == "table" then current.stats = Util.deepCopy(payload.stats) end
	-- 物品栏随玩家快照一起下发（服务端权威）。
	-- 曾经漏了这一行，导致"服务端已经入栏、客户端物品栏却是空的"。
	if type(payload.inventory) == "table" then
		current.inventory = Util.deepCopy(payload.inventory)
	end
	if type(payload.persistence) == "table" then
		current.persistence = Util.deepCopy(payload.persistence)
	end
	-- 完整玩家快照（带 userId）才允许显式清空 roomId；
	-- 局部 view 更新不能误清房间绑定。
	if type(payload.roomId) == "string" or payload.userId ~= nil then
		current.roomId = payload.roomId
	end
	notify("localPlayer")
	return true
end

--[[ 房间列表同步 ]]
--[[ 应用排行榜快照 ]]
function PlayerState.applyLeaderboard(list)
	PlayerState.leaderboard = type(list) == "table" and list or {}
	notify("leaderboard")
	return PlayerState.leaderboard
end

function PlayerState.applyRoomList(list)
	if type(list) ~= "table" then
		warn("BidBlox: room list must be a table")
		return false
	end
	PlayerState.rooms = Util.deepCopy(list)
	notify("rooms")
	return true
end

--[[ 当前房间状态同步 ]]
function PlayerState.applyRoomState(payload)
	if payload == nil then
		PlayerState.room = nil
		notify("room")
		return true
	end
	if type(payload) ~= "table" then
		warn("BidBlox: room state must be a table")
		return false
	end
	PlayerState.room = Util.deepCopy(payload)
	notify("room")
	return true
end

--[[ 单条房间摘要更新（服务端定时广播，用于房间列表实时刷新）]]
function PlayerState.applyRoomSummary(summary)
	if type(summary) ~= "table" or type(summary.roomId) ~= "string" then
		return false
	end
	local list = PlayerState.rooms
	for index, existing in ipairs(list) do
		if existing.roomId == summary.roomId then
			list[index] = Util.deepCopy(summary)
			notify("rooms")
			return true
		end
	end
	table.insert(list, Util.deepCopy(summary))
	notify("rooms")
	return true
end

function PlayerState.applyResult(payload)
	if type(payload) ~= "table" then
		warn("BidBlox: AuctionResult payload must be a table")
		return false
	end
	PlayerState.result = Util.deepCopy(payload)
	notify("result")
	return true
end

--[[ 出价流水：只保留最近若干条，避免长局内存增长 ]]
function PlayerState.pushFeed(entry)
	if type(entry) ~= "table" then return false end
	table.insert(PlayerState.feed, entry)
	while #PlayerState.feed > 8 do
		table.remove(PlayerState.feed, 1)
	end
	notify("feed")
	return true
end

function PlayerState.clearFeed()
	PlayerState.feed = {}
	notify("feed")
end

return PlayerState
