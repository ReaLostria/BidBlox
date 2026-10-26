--[[
	RoomManager
	Garage 房间管理器（V2）。

	职责：
	  * 维护最多 Config.Rooms.ROOM_COUNT（10）间房间，覆盖 3 个 Tier
	  * 房间超时销毁后，按 3~10 秒随机防抖重建（避免瞬间刷出、也避免空场太久）
	  * 处理进房（含入场费校验）/ 退房 / 选择拍品 / 出价路由
	  * 向客户端同步房间列表

	边界：玩家不主动进房 → roomId 为 nil → 永远不会被扣款、不会被结算。
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local AuctionRoom = require(script.Parent:WaitForChild("AuctionRoom"))
local PlayerData = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerData"))

local RoomManager = {}

RoomManager.rooms = {}         -- roomId -> AuctionRoom
RoomManager.roomOrder = {}     -- 稳定展示顺序
RoomManager.playerRoom = {}    -- userId -> roomId
RoomManager.spawnCounter = 0
RoomManager.ready = false

-- 由 Bootstrap 注入
RoomManager.providers = {
	getPlayerData = nil,
	pushPlayerData = nil,
	pushInventory = nil,
	saveProfile = nil,
	onRoomExpired = nil,
}

function RoomManager.inject(dependencies)
	assert(type(dependencies) == "table", "RoomManager.inject expects a table")
	for key, value in pairs(dependencies) do
		RoomManager.providers[key] = value
	end
end

-- ===== registry：传给 AuctionRoom 的查询回调 =====
local registry = {}

function registry.getPlayer(userId)
	return Players:GetPlayerByUserId(userId)
end

function registry.getAllPlayers()
	return Players:GetPlayers()
end

function registry.getPlayerData(player)
	if RoomManager.providers.getPlayerData == nil then return nil end
	return RoomManager.providers.getPlayerData(player)
end

function registry.pushPlayerData(player)
	if RoomManager.providers.pushPlayerData then
		RoomManager.providers.pushPlayerData(player)
	end
end

function registry.pushInventory(player)
	if RoomManager.providers.pushInventory then
		RoomManager.providers.pushInventory(player)
	end
end

function registry.saveProfile(player, reason)
	if RoomManager.providers.saveProfile then
		RoomManager.providers.saveProfile(player, reason)
	end
end

--[[ 供 AuctionRoom 关闭已售出的房间并补新房间 ]]
function registry.removeRoom(roomId)
	RoomManager.removeRoom(roomId)
end

function registry.releasePlayer(player, targetView)
	RoomManager.releasePlayer(player, targetView)
end

function registry.ensureRooms()
	RoomManager.ensureRooms()
end

function registry.pushRoomListToAll()
	RoomManager.pushRoomListToAll()
end

function registry.onRoomExpired(room)
	if RoomManager.providers.onRoomExpired then
		RoomManager.providers.onRoomExpired(room)
	end
end

RoomManager.registry = registry

-- ===== 建房 / 销毁 =====

--[[ 按档位建一间房并登记 ]]
function RoomManager.createRoom(tier)
	RoomManager.spawnCounter += 1
	local room = AuctionRoom.new(tier, registry, RoomManager.spawnCounter)

	RoomManager.rooms[room.id] = room
	table.insert(RoomManager.roomOrder, room.id)
	room:startLoop()
	return room
end

--[[ 从登记表移除并销毁 ]]
function RoomManager.removeRoom(roomId)
	local room = RoomManager.rooms[roomId]
	if room == nil then return end
	room:destroy()
	RoomManager.rooms[roomId] = nil
	for index, id in ipairs(RoomManager.roomOrder) do
		if id == roomId then
			table.remove(RoomManager.roomOrder, index)
			break
		end
	end
end

--[[
	保证房间数量达到 ROOM_COUNT 上限。
	优先补足"当前数量最少的档位"，让三个档位都能被玩家看到。
]]
function RoomManager.ensureRooms()
	local target = Config.Rooms.ROOM_COUNT
	while #RoomManager.roomOrder < target do
		-- 统计各档现有数量
		local countByTier = {}
		for _, tier in ipairs(Config.Rooms.TIERS) do
			countByTier[tier.tier] = 0
		end
		for _, roomId in ipairs(RoomManager.roomOrder) do
			local room = RoomManager.rooms[roomId]
			if room then
				countByTier[room.tierNumber] = (countByTier[room.tierNumber] or 0) + 1
			end
		end

		-- 选数量最少的档位（并列时随机，避免永远先补 Tier1）
		local minCount = math.huge
		local candidates = {}
		for _, tier in ipairs(Config.Rooms.TIERS) do
			local count = countByTier[tier.tier] or 0
			if count < minCount then
				minCount = count
				candidates = { tier }
			elseif count == minCount then
				table.insert(candidates, tier)
			end
		end

		local tier = candidates[math.random(1, #candidates)]
		RoomManager.createRoom(tier)
	end
end

--[[ 房间超时后的重建（带 3~10 秒防抖）]]
function RoomManager.scheduleRespawn()
	local delay = Util.randomRange(Config.Rooms.RESPAWN_DELAY_MIN, Config.Rooms.RESPAWN_DELAY_MAX)
	task.delay(delay, function()
		if not RoomManager.ready then return end
		RoomManager.ensureRooms()
		RoomManager.pushRoomListToAll()
	end)
	return delay
end

-- ===== 初始化 =====

function RoomManager.init()
	RoomManager.ready = true
	RoomManager.ensureRooms()

	local byTier = {}
	for _, roomId in ipairs(RoomManager.roomOrder) do
		local room = RoomManager.rooms[roomId]
		if room then
			byTier[room.tierNumber] = (byTier[room.tierNumber] or 0) + 1
		end
	end
	print(string.format("BidBlox: RoomManager created %d rooms (Tier1=%d Tier2=%d Tier3=%d)",
		#RoomManager.roomOrder,
		byTier[1] or 0, byTier[2] or 0, byTier[3] or 0))

	-- 定期清理过期房间并补齐
	task.spawn(function()
		while true do
			task.wait(2)
			if not RoomManager.ready then continue end

			local expired = {}
			for roomId, room in pairs(RoomManager.rooms) do
				if room.phase == AuctionRoom.Phases.Expired then
					table.insert(expired, roomId)
				end
			end

			for _, roomId in ipairs(expired) do
				RoomManager.removeRoom(roomId)
			end

			if #RoomManager.roomOrder < Config.Rooms.ROOM_COUNT then
				RoomManager.ensureRooms()
				RoomManager.pushRoomListToAll()
			end
		end
	end)

	return true
end

-- ===== 查询 =====

function RoomManager.getRoom(roomId)
	if type(roomId) ~= "string" then return nil end
	return RoomManager.rooms[roomId]
end

function RoomManager.getRoomSummaries()
	local list = {}
	for _, roomId in ipairs(RoomManager.roomOrder) do
		local room = RoomManager.rooms[roomId]
		if room and room.phase ~= AuctionRoom.Phases.Expired then
			table.insert(list, room:getSummary())
		end
	end
	return list
end

function RoomManager.getPlayerRoomId(player)
	return RoomManager.playerRoom[player.UserId]
end

function RoomManager.getPlayerRoom(player)
	local roomId = RoomManager.playerRoom[player.UserId]
	if roomId == nil then return nil end
	local room = RoomManager.rooms[roomId]
	if room == nil or room.phase == AuctionRoom.Phases.Expired then
		--[[
			批 3 修复：以前这里只清了 playerRoom，
			玩家数据里的 roomId 和房间 occupant 计数都留着 ——
			结果玩家卡在 InRoom 状态、房间的 occupantCount 永远不归零（房间永远显示满员）。
			统一走 releasePlayer（清 playerRoom + data.roomId + 状态/视图），
			并且把残留的占位从房间里摘掉。
		]]
		if room and room.occupants and room.occupants[player.UserId] then
			local okRemove, removeError = pcall(function()
				room:removePlayer(player, true)
			end)
			if not okRemove then
				-- 过期房间的 removePlayer 可能因为结算态报错：至少别把计数留着
				room.occupants[player.UserId] = nil
				room.occupantCount = math.max(0, (room.occupantCount or 1) - 1)
				warn(string.format("BidBlox: [%s] stale-room cleanup failed - %s",
					tostring(room.id), tostring(removeError)))
			end
		end
		RoomManager.releasePlayer(player, PlayerData.Views.Rooms)
		return nil
	end
	return room
end

-- ===== 同步 =====

function RoomManager.pushRoomList(player)
	Net.fireClient(player, "GameEvent", "RoomList", { rooms = RoomManager.getRoomSummaries() })
end

function RoomManager.pushRoomListToAll()
	local summaries = RoomManager.getRoomSummaries()
	for _, player in ipairs(Players:GetPlayers()) do
		Net.fireClient(player, "GameEvent", "RoomList", { rooms = summaries })
	end
end

-- ===== 请求处理 =====

--[[ 加入房间（入场费在 AuctionRoom:addPlayer 内扣除）]]
function RoomManager.joinRoom(player, roomId)
	local data = RoomManager.providers.getPlayerData and RoomManager.providers.getPlayerData(player)
	if data == nil then
		return false, "NoPlayerData"
	end

	-- 已经在房内：同房直接返回，异房先退出
	if data.roomId ~= nil then
		if data.roomId == roomId then
			return false, "AlreadyInRoom"
		end
		RoomManager.leaveRoom(player, true)
	end

	local room = RoomManager.getRoom(roomId)
	if room == nil then
		return false, "RoomNotFound"
	end
	if room.phase == AuctionRoom.Phases.Expired then
		return false, "RoomExpired"
	end
	if room.phase == AuctionRoom.Phases.Done then
		return false, "RoomSold"
	end

	local ok, reason = room:addPlayer(player)
	if not ok then
		return false, tostring(reason)
	end

	RoomManager.playerRoom[player.UserId] = room.id
	data:enterRoom(room.id)

	Net.fireClient(player, "GameEvent", "FeedClear", {})
	Net.fireClient(player, "AuctionResult", nil)
	Net.fireClient(player, "UpdateRoomState", room:getSnapshotFor(player))
	RoomManager.providers.pushPlayerData(player)
	Net.fireClient(player, "GameEvent", "RoomJoined", {
		roomId = room.id,
		text = Loc.get("TOAST_ROOM_JOINED", { room.name }),
	})

	room:broadcastState()
	RoomManager.pushRoomListToAll()
	return true, room
end

--[[ 离开房间。不结算任何金币（入场费不退）]]
--[[ 释放玩家与房间的绑定（售出关闭 / 过期时使用）]]
function RoomManager.releasePlayer(player, targetView)
	RoomManager.playerRoom[player.UserId] = nil
	local data = RoomManager.providers.getPlayerData and RoomManager.providers.getPlayerData(player)
	if data then
		data.roomId = nil
		data:setState(PlayerData.States.Lobby)
		data:setView(targetView or PlayerData.Views.Lobby)
		RoomManager.providers.pushPlayerData(player)
	end
	return true
end

function RoomManager.leaveRoom(player, silent)
	local data = RoomManager.providers.getPlayerData and RoomManager.providers.getPlayerData(player)
	local roomId = RoomManager.playerRoom[player.UserId]
	if roomId == nil then
		return false, "NotInRoom"
	end

	local room = RoomManager.rooms[roomId]
	if room then
		room:removePlayer(player, silent)
	end

	RoomManager.playerRoom[player.UserId] = nil
	if data then
		data:leaveRoom()
		RoomManager.providers.pushPlayerData(player)
	end

	Net.fireClient(player, "UpdateRoomState", nil)
	if not silent then
		Net.fireClient(player, "GameEvent", "RoomLeft", { text = Loc.get("TOAST_ROOM_LEFT") })
		RoomManager.pushRoomList(player)
	end

	return true
end

--[[ 开始对整仓竞价（V3：一个房间 = 一个仓库）]]
function RoomManager.openBid(player)
	local room = RoomManager.getPlayerRoom(player)
	if room == nil then
		return false, "NotInRoom"
	end
	if room.phase == AuctionRoom.Phases.Done then
		return false, "RoomSold"
	end
	return room:openBid(player)
end

--[[ 兼容旧入口名 ]]
function RoomManager.startAuction(player)
	return RoomManager.openBid(player)
end

function RoomManager.selectLot(player)
	return RoomManager.openBid(player)
end

--[[ 提交清点结果：玩家选择保留哪些物品 ]]
function RoomManager.commitHaul(player, uids)
	local room = RoomManager.getPlayerRoom(player)
	if room == nil then
		return false, "NotInRoom"
	end
	return room:commitHaul(player, uids)
end

function RoomManager.onPlayerAdded(player)
	local data = RoomManager.providers.getPlayerData and RoomManager.providers.getPlayerData(player)
	if data then
		data:setState(PlayerData.States.Lobby)
		data:setView(PlayerData.Views.Lobby)
		data.roomId = nil
	end
	RoomManager.playerRoom[player.UserId] = nil
	RoomManager.pushRoomList(player)
end

function RoomManager.onPlayerRemoving(player)
	local roomId = RoomManager.playerRoom[player.UserId]
	local room = roomId and RoomManager.rooms[roomId] or nil
	if room then
		room:removePlayer(player, true)
	end
	RoomManager.playerRoom[player.UserId] = nil
end

--[[ 调试用：当前房间概况 ]]
function RoomManager.describe()
	local lines = {}
	for _, roomId in ipairs(RoomManager.roomOrder) do
		local room = RoomManager.rooms[roomId]
		if room then
			table.insert(lines, string.format("[%s] tier=%d phase=%s lots=%d npcs=%d left=%ds",
				room.id, room.tierNumber, room.phase, #room.items, #room.npcs,
				math.max(0, math.floor(room.expiresAt - os.clock()))))
		end
	end
	return table.concat(lines, "\n")
end

return RoomManager
