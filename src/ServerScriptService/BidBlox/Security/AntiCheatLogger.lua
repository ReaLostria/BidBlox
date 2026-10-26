--[[
	AntiCheatLogger
	服务端可疑行为日志与处罚接口。
	当前阶段：只打印日志 + 内存流水，不真正踢人 / 封禁。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("BidBlox"):WaitForChild("Config"))

local AntiCheatLogger = {}

AntiCheatLogger.Reasons = {
	NegativeBid = "NegativeBid",
	NaNBid = "NaNBid",
	NonNumberBid = "NonNumberBid",
	BidAboveMaximum = "BidAboveMaximum",
	BidBelowMinimum = "BidBelowMinimum",
	RapidFire = "RapidFire",
	InvalidGameState = "InvalidGameState",
	NotEnoughCoins = "NotEnoughCoins",
	BidNotHigher = "BidNotHigher",
	OwnershipViolation = "OwnershipViolation",
	UndefinedAction = "UndefinedAction",
	UndefinedSkill = "UndefinedSkill",
	MalformedPayload = "MalformedPayload",
	ForgedReward = "ForgedReward",   -- 重复领奖 / 伪造奖励请求
	ForgedServerEvent = "ForgedServerEvent",   -- 客户端对 ServerToClient Remote 发起 FireServer
	RemoteSpam = "RemoteSpam",
	-- 房间相关
	RoomNotFound = "RoomNotFound",
	RoomFull = "RoomFull",
	NotInRoom = "NotInRoom",
	RoomStateConflict = "RoomStateConflict",
}

AntiCheatLogger.Severity = { Info = "Info", Warn = "Warn", Critical = "Critical" }

local severityByReason = {
	[AntiCheatLogger.Reasons.NaNBid] = "Critical",
	[AntiCheatLogger.Reasons.NegativeBid] = "Critical",
	[AntiCheatLogger.Reasons.NonNumberBid] = "Critical",
	[AntiCheatLogger.Reasons.BidAboveMaximum] = "Critical",
	[AntiCheatLogger.Reasons.RapidFire] = "Critical",
	[AntiCheatLogger.Reasons.UndefinedAction] = "Critical",
	[AntiCheatLogger.Reasons.UndefinedSkill] = "Critical",
	[AntiCheatLogger.Reasons.OwnershipViolation] = "Critical",
	[AntiCheatLogger.Reasons.RemoteSpam] = "Critical",
	[AntiCheatLogger.Reasons.RoomStateConflict] = "Critical",
	[AntiCheatLogger.Reasons.MalformedPayload] = "Warn",
	[AntiCheatLogger.Reasons.ForgedReward] = "Warn",
	[AntiCheatLogger.Reasons.ForgedServerEvent] = "Warn",
	[AntiCheatLogger.Reasons.RoomNotFound] = "Warn",
	[AntiCheatLogger.Reasons.RoomFull] = "Info",
	[AntiCheatLogger.Reasons.NotInRoom] = "Warn",
	[AntiCheatLogger.Reasons.BidNotHigher] = "Info",
	[AntiCheatLogger.Reasons.BidBelowMinimum] = "Info",
	[AntiCheatLogger.Reasons.NotEnoughCoins] = "Info",
	[AntiCheatLogger.Reasons.InvalidGameState] = "Info",
}

AntiCheatLogger.history = {}
AntiCheatLogger.maxHistoryPerPlayer = Config.Security.SUSPICIOUS_LOG_LIMIT
AntiCheatLogger.counters = {}
AntiCheatLogger.reportCallback = nil

--[[ 把任意 payload 压成单行可读字符串，避免刷屏 ]]
local function summarize(payload)
	if payload == nil then return "nil" end
	if type(payload) ~= "table" then
		return string.format("%s(%s)", typeof(payload), tostring(payload))
	end
	local parts, inspected = {}, 0
	for key, value in pairs(payload) do
		inspected += 1
		if inspected > 12 then
			table.insert(parts, "...")
			break
		end
		table.insert(parts, string.format("%s=%s", tostring(key), tostring(value)))
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end
AntiCheatLogger.summarize = summarize

function AntiCheatLogger.logSuspicious(player, reason, payload)
	local userId = (typeof(player) == "Instance" and player.UserId) or 0
	local playerName = (typeof(player) == "Instance" and player.Name) or "Unknown"
	local severity = severityByReason[reason] or AntiCheatLogger.Severity.Warn

	local entry = {
		userId = userId, playerName = playerName, reason = tostring(reason),
		severity = severity, payload = payload, clock = os.clock(), timestamp = os.time(),
	}

	local history = AntiCheatLogger.history[userId]
	if history == nil then
		history = {}
		AntiCheatLogger.history[userId] = history
	end
	table.insert(history, entry)
	while #history > AntiCheatLogger.maxHistoryPerPlayer do
		table.remove(history, 1)
	end

	AntiCheatLogger.counters[entry.reason] = (AntiCheatLogger.counters[entry.reason] or 0) + 1

	local message = string.format("BidBlox AntiCheat [%s] player=%s(%d) reason=%s payload=%s",
		severity, playerName, userId, entry.reason, summarize(payload))
	if severity == "Critical" then
		warn(message)
	else
		print(message)
	end

	if AntiCheatLogger.reportCallback then
		task.spawn(AntiCheatLogger.reportCallback, entry)
	end
	return entry
end

function AntiCheatLogger.getHistory(playerOrId)
	local userId = (typeof(playerOrId) == "Instance" and playerOrId.UserId) or tonumber(playerOrId) or 0
	return AntiCheatLogger.history[userId] or {}
end

function AntiCheatLogger.clearHistory(playerOrId)
	local userId = (typeof(playerOrId) == "Instance" and playerOrId.UserId) or tonumber(playerOrId)
	if userId ~= nil then
		AntiCheatLogger.history[userId] = nil
	end
end

--[[
	记录一次“常规拒绝强”——不进入可疑流水，只打一条 Info 日志。
	用于正常竞态（例如玩家在房间已开局时又点了开始），
	避免把无害的时序竞争淹没在反作弊告警里。
]]
function AntiCheatLogger.logRoutine(player, reason, payload)
	local playerName = (typeof(player) == "Instance" and player.Name) or "Unknown"
	local userId = (typeof(player) == "Instance" and player.UserId) or 0
	print(string.format("BidBlox: Request declined player=%s(%d) reason=%s payload=%s",
		playerName, userId, tostring(reason), summarize(payload)))
	return true
end

-- ===== 处罚接口（当前阶段只记录，不真正执行） =====

function AntiCheatLogger.warnPlayer(player, reason)
	print(string.format("BidBlox: warnPlayer -> %s reason=%s (placeholder, not enforced)",
		tostring(player and player.Name), tostring(reason)))
end

function AntiCheatLogger.kickPlayer(player, reason)
	print(string.format("BidBlox: kickPlayer -> %s reason=%s (placeholder, not enforced)",
		tostring(player and player.Name), tostring(reason)))
end

function AntiCheatLogger.banPlayer(player, reason)
	print(string.format("BidBlox: banPlayer -> %s reason=%s (placeholder, not enforced)",
		tostring(player and player.Name), tostring(reason)))
end

function AntiCheatLogger.getSummary()
	local tracked = 0
	for _ in pairs(AntiCheatLogger.history) do tracked += 1 end
	return { counters = AntiCheatLogger.counters, trackedPlayers = tracked }
end

return AntiCheatLogger
