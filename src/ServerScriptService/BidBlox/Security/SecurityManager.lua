--[[
	SecurityManager
	服务端安全总控。业务层只需要调用这里，避免校验逻辑散落各处。

	出价校验链（executeBid）：
	  1. 玩家数据存在
	  2. 玩家确实在某个房间里（不在房间 = 无权出价）
	  3. 房间处于竞价阶段
	  4. 参数校验（类型 / NaN / 负数 / 上下限 / 余额）
	  5. 竞价规则（是否高于当前最高价）
	  6. 冷却写入

	任何一步失败都会：拒绝请求 + 同步最新权威状态 + 记录日志。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local RateLimiter = require(script.Parent:WaitForChild("RateLimiter"))
local InputValidator = require(script.Parent:WaitForChild("InputValidator"))
local AntiCheatLogger = require(script.Parent:WaitForChild("AntiCheatLogger"))

local SecurityManager = {}
SecurityManager.Reasons = AntiCheatLogger.Reasons

-- 由 Bootstrap 注入（避免 Security 反向依赖 Manager 造成循环 require）
SecurityManager.providers = {
	getPlayerData = nil,   -- function(player) -> PlayerData
	getPlayerRoom = nil,   -- function(player) -> AuctionRoom | nil
	getRoomIds = nil,      -- function() -> { roomId }
}

function SecurityManager.inject(dependencies)
	assert(type(dependencies) == "table", "SecurityManager.inject expects a table")
	for key, value in pairs(dependencies) do
		SecurityManager.providers[key] = value
	end
	return true
end

--[[ 处罚流程（占位）]]
function SecurityManager.reportViolation(player, reason, payload)
	local entry = AntiCheatLogger.logSuspicious(player, reason, payload)

	local getPlayerData = SecurityManager.providers.getPlayerData
	local playerData = getPlayerData and getPlayerData(player)
	if playerData then
		playerData:penalizeTrust(Config.Security.TRUST_PENALTY)
		entry.trustScore = playerData.trustScore
		if playerData.trustScore <= 0 then
			AntiCheatLogger.warnPlayer(player, reason)
		end
	end
	return entry
end

--[[
	通用请求前置校验：限流 + 载荷结构。
	bucket: 限流通道（SubmitBid / JoinRoom / LeaveRoom / RequestStartAuction）
	返回: allowed(boolean), reason(string?)
]]
function SecurityManager.screenRequest(player, bucket, payload)
	local allowed, rateReason = RateLimiter.check(player, bucket)
	if not allowed then
		if rateReason == "BurstLimit" or rateReason == "TooFast" then
			SecurityManager.reportViolation(player, AntiCheatLogger.Reasons.RapidFire, {
				remote = bucket, rateReason = rateReason,
			})
		end
		return false, rateReason
	end

	if payload ~= nil then
		local okPayload, payloadReason = InputValidator.validateTablePayload(payload, player)
		if not okPayload then
			return false, payloadReason
		end
	end

	return true, nil
end

--[[
	出价完整校验链。
	返回: ok(boolean), resultOrReason(table|string)
	  * 成功: true, { amount = <cleaned>, playerData = <PlayerData>, room = <AuctionRoom> }
	  * 失败: false, <reasonCode>
]]
function SecurityManager.executeBid(player, rawAmount)
	local getPlayerData = SecurityManager.providers.getPlayerData
	assert(getPlayerData, "SecurityManager: getPlayerData provider not injected")

	-- 1) 玩家数据
	local playerData = getPlayerData(player)
	if playerData == nil then
		SecurityManager.reportViolation(player, AntiCheatLogger.Reasons.OwnershipViolation, { note = "no playerData" })
		return false, "NoPlayerData"
	end

	-- 2) 必须在房间里 —— 这是"没参拍却拿到金币"的核心防线
	local getPlayerRoom = SecurityManager.providers.getPlayerRoom
	local room = getPlayerRoom and getPlayerRoom(player) or nil
	if room == nil then
		SecurityManager.reportViolation(player, AntiCheatLogger.Reasons.NotInRoom, {
			note = "bid without room", playerRoomId = tostring(playerData.roomId),
		})
		return false, "NotInRoom"
	end

	-- 3) 房间必须正处于"整仓竞价"阶段，且玩家确实是房内成员
	--    V3：一个房间 = 一个仓库，竞价状态挂在房间上
	if room.phase ~= "Bidding" then
		SecurityManager.reportViolation(player, AntiCheatLogger.Reasons.InvalidGameState, {
			roomId = room.id, roomPhase = tostring(room.phase),
		})
		return false, "InvalidGameState"
	end
	if not room:hasPlayer(player.UserId) then
		SecurityManager.reportViolation(player, AntiCheatLogger.Reasons.NotInRoom, { roomId = room.id })
		return false, "NotInRoom"
	end

	-- 4) 参数校验
	local okAmount, amountOrReason = InputValidator.validateBidAmount(rawAmount, player, playerData.coins)
	if not okAmount then
		return false, amountOrReason
	end
	local amount = amountOrReason

	-- 5) 竞价规则：必须高于仓库当前最高价
	local okRule, ruleReason = InputValidator.validateBidBeatsHighest(amount, room.highestBid, player)
	if not okRule then
		return false, ruleReason
	end

	-- 6) 冷却
	playerData:applyBidCooldown(Config.Security.BID_COOLDOWN)
	RateLimiter.setCooldown(player, Config.Security.BID_COOLDOWN, "SubmitBid")

	return true, { amount = amount, playerData = playerData, room = room }
end

--[[ 校验房间请求（进房/退房/开局）：必须在场、房间合法 ]]
function SecurityManager.validateRoomAction(player, rawRoomId, requireRoom)
	assert(type(requireRoom) == "boolean", "requireRoom must be boolean")

	local getRoomIds = SecurityManager.providers.getRoomIds
	local knownIds = getRoomIds and getRoomIds() or {}

	if rawRoomId ~= nil then
		local okRoom, roomOrReason = InputValidator.validateRoomId(rawRoomId, player, knownIds)
		if not okRoom then
			return false, roomOrReason
		end
		return true, roomOrReason
	end

	if requireRoom then
		return false, "RoomIdRequired"
	end
	return true, nil
end

function SecurityManager.verifyOwnership(player, claimedUserId)
	return InputValidator.validateOwnership(player, claimedUserId)
end

function SecurityManager.onPlayerRemoving(player)
	RateLimiter.clearState(player)
	AntiCheatLogger.clearHistory(player)
end

function SecurityManager.getStatus(player)
	return {
		rateLimit = RateLimiter.getStats(player, "SubmitBid"),
		suspicious = #AntiCheatLogger.getHistory(player),
	}
end

return SecurityManager
