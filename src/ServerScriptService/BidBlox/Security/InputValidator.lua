--[[
	InputValidator
	远程事件入参校验层。永远不信任客户端传来的任何值。

	统一返回格式： ok(boolean), valueOrReason
	  * 成功：true, 清洗后的安全值
	  * 失败：false, 原因字符串（同时会写反作弊日志）
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Skill = require(BidBlox:WaitForChild("Modules"):WaitForChild("Skill"))

local AntiCheatLogger = require(script.Parent:WaitForChild("AntiCheatLogger"))
local InputValidator = {}
local Reasons = AntiCheatLogger.Reasons

--[[
	校验出价金额。
	拦截：nil / 字符串 / boolean / table / NaN / ±inf / 负数 / 0 / 小数 / 超上限 / 超余额
]]
function InputValidator.validateBidAmount(rawAmount, player, limitBalance)
	local amountType = typeof(rawAmount)

	if amountType ~= "number" then
		AntiCheatLogger.logSuspicious(player, Reasons.NonNumberBid, { receivedType = amountType, value = tostring(rawAmount) })
		return false, "InvalidType"
	end

	if not Util.isFiniteNumber(rawAmount) then
		AntiCheatLogger.logSuspicious(player, Reasons.NaNBid, { value = tostring(rawAmount) })
		return false, "NotFinite"
	end

	if rawAmount <= 0 then
		AntiCheatLogger.logSuspicious(player, Reasons.NegativeBid, { value = rawAmount })
		return false, "NotPositive"
	end

	if rawAmount % 1 ~= 0 then
		AntiCheatLogger.logSuspicious(player, Reasons.NaNBid, { value = rawAmount, note = "non-integer" })
		return false, "NotInteger"
	end

	if rawAmount < Config.Economy.MIN_BID_AMOUNT then
		AntiCheatLogger.logSuspicious(player, Reasons.BidBelowMinimum, { value = rawAmount, min = Config.Economy.MIN_BID_AMOUNT })
		return false, "BelowMinimum"
	end

	if rawAmount > Config.Economy.MAX_BID_AMOUNT then
		AntiCheatLogger.logSuspicious(player, Reasons.BidAboveMaximum, { value = rawAmount, max = Config.Economy.MAX_BID_AMOUNT })
		return false, "AboveMaximum"
	end

	if limitBalance ~= nil then
		if not Util.isFiniteNumber(limitBalance) then
			return false, "InvalidBalance"
		end
		if rawAmount > limitBalance then
			AntiCheatLogger.logSuspicious(player, Reasons.NotEnoughCoins, { value = rawAmount, balance = limitBalance })
			return false, "NotEnoughCoins"
		end
	end

	return true, rawAmount
end

--[[ 校验房间 ID：必须是已登记的房间，杜绝客户端伪造房间名 ]]
function InputValidator.validateRoomId(rawRoomId, player, knownRoomIds)
	if type(rawRoomId) ~= "string" then
		AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, { receivedType = typeof(rawRoomId) })
		return false, "InvalidType"
	end
	if #rawRoomId > 64 then
		AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, { length = #rawRoomId })
		return false, "TooLong"
	end
	for _, id in ipairs(knownRoomIds or {}) do
		if id == rawRoomId then
			return true, rawRoomId
		end
	end
	AntiCheatLogger.logSuspicious(player, Reasons.RoomNotFound, { roomId = rawRoomId })
	return false, "RoomNotFound"
end

function InputValidator.validateSkillId(rawSkillId, player)
	if type(rawSkillId) ~= "string" then
		AntiCheatLogger.logSuspicious(player, Reasons.UndefinedSkill, { receivedType = typeof(rawSkillId) })
		return false, "InvalidType"
	end
	if not Skill.isValidSkillId(rawSkillId) then
		AntiCheatLogger.logSuspicious(player, Reasons.UndefinedSkill, { skillId = rawSkillId })
		return false, "UndefinedSkill"
	end
	return true, rawSkillId
end

function InputValidator.validateAction(rawAction, allowedActions, player)
	if type(rawAction) ~= "string" then
		AntiCheatLogger.logSuspicious(player, Reasons.UndefinedAction, { receivedType = typeof(rawAction) })
		return false, "InvalidType"
	end
	for _, action in ipairs(allowedActions or {}) do
		if action == rawAction then
			return true, rawAction
		end
	end
	AntiCheatLogger.logSuspicious(player, Reasons.UndefinedAction, { action = rawAction })
	return false, "UndefinedAction"
end

--[[ 载荷结构：必须为 table，且字段数量有限（防止超大表攻击）]]
function InputValidator.validateTablePayload(rawPayload, player)
	if type(rawPayload) ~= "table" then
		AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, { receivedType = typeof(rawPayload) })
		return false, "NotTable"
	end
	local count = 0
	for _ in pairs(rawPayload) do
		count += 1
		if count > 32 then
			AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, { note = "payload too large" })
			return false, "PayloadTooLarge"
		end
	end
	return true, rawPayload
end

function InputValidator.validateOwnership(player, claimedUserId)
	if not Util.isFiniteNumber(claimedUserId) then
		AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, { claimedUserId = tostring(claimedUserId) })
		return false, "InvalidType"
	end
	if math.floor(claimedUserId) ~= player.UserId then
		AntiCheatLogger.logSuspicious(player, Reasons.OwnershipViolation, {
			claimed = math.floor(claimedUserId), actual = player.UserId,
		})
		return false, "NotOwner"
	end
	return true, player.UserId
end

--[[ 竞价规则：必须高于当前最高价 ]]
function InputValidator.validateBidBeatsHighest(amount, highestBid, player)
	if not Util.isFiniteNumber(highestBid) then
		return true, amount
	end
	if amount <= highestBid then
		AntiCheatLogger.logSuspicious(player, Reasons.BidNotHigher, { amount = amount, highestBid = highestBid })
		return false, "NotHigher"
	end
	return true, amount
end

--[[
	校验 uid 数组（批量售卖 / 清点确认共用）。
	拦截：非 table / 元素非 string / 空串 / 超长 / 重复 / 超过上限。
	返回: ok(boolean), cleanUids|reason
]]
function InputValidator.validateUidList(rawUids, player, maxCount, label)
	if type(rawUids) ~= "table" then
		AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, {
			action = tostring(label), uidsType = typeof(rawUids),
		})
		return false, "InvalidType"
	end

	local limit = tonumber(maxCount) or 50
	local seen = {}
	local clean = {}
	local total = 0
	for _, uid in ipairs(rawUids) do
		total += 1
		if total > limit then
			AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, {
				action = tostring(label), note = "too many uids", limit = limit,
			})
			return false, "TooManyUids"
		end
		if type(uid) ~= "string" then
			AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, {
				action = tostring(label), uidType = typeof(uid),
			})
			return false, "InvalidUid"
		end
		if #uid == 0 or #uid > 64 then
			AntiCheatLogger.logSuspicious(player, Reasons.MalformedPayload, {
				action = tostring(label), uidLength = #uid,
			})
			return false, "InvalidUid"
		end
		if seen[uid] then
			return false, "DuplicateUid"
		end
		seen[uid] = true
		table.insert(clean, uid)
	end

	if #clean == 0 then
		return false, "EmptyUids"
	end
	return true, clean
end

return InputValidator
