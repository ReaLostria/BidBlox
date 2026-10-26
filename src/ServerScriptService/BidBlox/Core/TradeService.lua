--[[
	TradeService
	玩家间交易（预留骨架，默认关闭：Config.Trading.ENABLED）。

	完整流程已经搭好，开启开关并接好 UI 就能用：
	  1. propose(initiator, target, offerItems, offerCoins, requestItems, requestCoins)
	  2. 被邀请方 accept / decline
	  3. 双方 confirm（Config.Trading.REQUIRE_CONFIRM_BOTH）
	  4. execute：双向原子交换（任一步失败则整体回滚）
	  5. 超时自动取消（Config.Trading.EXPIRY）

	安全性：
	  * 交易中的物品会被 locked，期间不能被卖掉或再次交易
	  * 金币与物品在 execute 里先全部校验，再统一落地
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local TradeService = {}

TradeService.trades = {}        -- tradeId -> trade
TradeService.tradeByUser = {}   -- userId -> tradeId
TradeService.stats = { completed = 0, cancelled = 0, declined = 0 }

local function newTradeId()
	return string.format("trd_%d_%d", os.time(), math.random(100000, 999999))
end

local function validateSide(items, coins, label)
	if type(items) ~= "table" then
		return false, label .. ":ItemsNotTable"
	end
	if #items > Config.Trading.MAX_ITEMS_PER_TRADE then
		return false, label .. ":TooManyItems"
	end
	local numericCoins = tonumber(coins) or 0
	if not Util.isFiniteNumber(numericCoins) or numericCoins < 0 then
		return false, label .. ":InvalidCoins"
	end
	if numericCoins > Config.Trading.MAX_COINS_PER_TRADE then
		return false, label .. ":CoinsOverLimit"
	end
	return true, numericCoins
end

--[[
	发起交易请求。
	返回: ok(boolean), tradeOrReason
]]
function TradeService.propose(initiatorData, targetData, offerItems, offerCoins, requestItems, requestCoins)
	if Config.Trading.ENABLED ~= true then
		return false, "TradingDisabled"
	end
	if initiatorData == nil or targetData == nil then
		return false, "InvalidPlayer"
	end
	if initiatorData.userId == targetData.userId then
		return false, "CannotTradeSelf"
	end
	if TradeService.tradeByUser[initiatorData.userId] or TradeService.tradeByUser[targetData.userId] then
		return false, "AlreadyTrading"
	end

	local okA, coinsA = validateSide(offerItems, offerCoins, "Offer")
	if not okA then return false, coinsA end
	local okB, coinsB = validateSide(requestItems, requestCoins, "Request")
	if not okB then return false, coinsB end

	if initiatorData.coins < coinsA then
		return false, "InitiatorNotEnoughCoins"
	end
	if targetData.coins < coinsB then
		return false, "TargetNotEnoughCoins"
	end

	-- 校验物品归属与可交易状态
	for _, uid in ipairs(offerItems) do
		local stack = initiatorData.inventory:getByUid(uid)
		if stack == nil then return false, "OfferItemNotFound" end
		if not stack:isTradeable() then return false, "OfferItemLocked" end
	end
	for _, uid in ipairs(requestItems) do
		local stack = targetData.inventory:getByUid(uid)
		if stack == nil then return false, "RequestItemNotFound" end
		if not stack:isTradeable() then return false, "RequestItemLocked" end
	end

	local trade = {
		id = newTradeId(),
		status = "Pending",
		initiatorUserId = initiatorData.userId,
		initiatorName = initiatorData.name,
		targetUserId = targetData.userId,
		targetName = targetData.name,
		offer = { items = Util.deepCopy(offerItems), coins = coinsA, confirmed = false },
		request = { items = Util.deepCopy(requestItems), coins = coinsB, confirmed = false },
		createdAt = os.time(),
		expiresAt = os.time() + Config.Trading.EXPIRY,
	}

	TradeService.trades[trade.id] = trade
	TradeService.tradeByUser[initiatorData.userId] = trade.id
	TradeService.tradeByUser[targetData.userId] = trade.id

	-- 锁定双方物品，防止交易期间被卖掉
	for _, uid in ipairs(offerItems) do initiatorData.inventory:setLocked(uid, true) end
	for _, uid in ipairs(requestItems) do targetData.inventory:setLocked(uid, true) end

	print(string.format("BidBlox: Trade %s proposed by [%s] to [%s]", trade.id, initiatorData.name, targetData.name))
	return true, trade
end

function TradeService.getTrade(userId)
	local tradeId = TradeService.tradeByUser[userId]
	if tradeId == nil then return nil end
	return TradeService.trades[tradeId]
end

local function unlockSide(playerData, side)
	if playerData == nil or side == nil then return end
	for _, uid in ipairs(side.items or {}) do
		playerData.inventory:setLocked(uid, false)
	end
end

local function cleanup(trade, initiatorData, targetData)
	unlockSide(initiatorData, trade.offer)
	unlockSide(targetData, trade.request)
	TradeService.tradeByUser[trade.initiatorUserId] = nil
	TradeService.tradeByUser[trade.targetUserId] = nil
end

local function resolvePlayers(trade, provider)
	return provider(trade.initiatorUserId), provider(trade.targetUserId)
end

function TradeService.accept(trade, provider)
	if trade == nil then return false, "NoTrade" end
	if trade.status ~= "Pending" then return false, "TradeNotPending" end
	if trade.expiresAt <= os.time() then
		trade.status = "Expired"
		local a, b = resolvePlayers(trade, provider)
		cleanup(trade, a, b)
		return false, "TradeExpired"
	end
	trade.status = "Accepted"
	trade.acceptedAt = os.time()
	return true, trade
end

function TradeService.decline(trade, provider)
	if trade == nil then return false, "NoTrade" end
	if trade.status ~= "Pending" then return false, "TradeNotPending" end
	trade.status = "Declined"
	local a, b = resolvePlayers(trade, provider)
	cleanup(trade, a, b)
	TradeService.stats.declined += 1
	return true, trade
end

function TradeService.confirm(trade, userId, provider)
	if trade == nil then return false, "NoTrade" end
	if trade.status ~= "Accepted" and trade.status ~= "Confirming" then
		return false, "TradeNotAccepted"
	end

	if userId == trade.initiatorUserId then
		trade.offer.confirmed = true
	elseif userId == trade.targetUserId then
		trade.request.confirmed = true
	else
		return false, "NotParticipant"
	end

	local bothConfirmed = trade.offer.confirmed and trade.request.confirmed
	if not bothConfirmed then
		trade.status = "Confirming"
		return true, { waiting = true }
	end

	-- 双方都确认 → 执行交换
	return TradeService.execute(trade, provider)
end

--[[
	执行交换。先做全量校验，再统一落地；任何一步失败都整体回滚。
]]
function TradeService.execute(trade, provider)
	local initiatorData, targetData = resolvePlayers(trade, provider)
	if initiatorData == nil or targetData == nil then
		trade.status = "Cancelled"
		cleanup(trade, initiatorData, targetData)
		return false, "PlayerOffline"
	end

	-- 1) 余额复核
	if initiatorData.coins < trade.offer.coins then
		return false, "InitiatorNotEnoughCoins"
	end
	if targetData.coins < trade.request.coins then
		return false, "TargetNotEnoughCoins"
	end
	-- 2) 空间复核
	local neededA = #trade.request.items - #trade.offer.items
	local neededB = #trade.offer.items - #trade.request.items
	if neededA > targetData.inventory:getFreeSlots() then return false, "TargetInventoryFull" end
	if neededB > initiatorData.inventory:getFreeSlots() then return false, "InitiatorInventoryFull" end

	-- 3) 取出双方物品
	local okA, takenA = initiatorData.inventory:takeMany(trade.offer.items, true)
	if not okA then return false, "OfferTakeFailed:" .. tostring(takenA) end
	local okB, takenB = targetData.inventory:takeMany(trade.request.items, true)
	if not okB then
		-- 回滚 A 侧
		for _, stack in ipairs(takenA) do initiatorData.inventory:add(stack) end
		return false, "RequestTakeFailed:" .. tostring(takenB)
	end

	-- 4) 金币划转
	if trade.offer.coins > 0 then
		initiatorData:spendCoins(trade.offer.coins, "TradeOut")
		targetData:addCoins(trade.offer.coins, "TradeIn")
	end
	if trade.request.coins > 0 then
		targetData:spendCoins(trade.request.coins, "TradeOut")
		initiatorData:addCoins(trade.request.coins, "TradeIn")
	end

	-- 5) 物品交付
	for _, stack in ipairs(takenA) do
		stack.locked = false
		stack.source = "Trade"
		targetData.inventory:add(stack)
	end
	for _, stack in ipairs(takenB) do
		stack.locked = false
		stack.source = "Trade"
		initiatorData.inventory:add(stack)
	end

	trade.status = "Completed"
	trade.completedAt = os.time()
	TradeService.stats.completed += 1
	cleanup(trade, initiatorData, targetData)

	print(string.format("BidBlox: Trade %s completed between [%s] and [%s]",
		trade.id, initiatorData.name, targetData.name))
	return true, trade
end

--[[ 清理超时交易（由定时任务调用）]]
function TradeService.sweepExpired(provider)
	local now = os.time()
	for _, trade in pairs(TradeService.trades) do
		if trade.status == "Pending" and trade.expiresAt <= now then
			trade.status = "Expired"
			local a, b = resolvePlayers(trade, provider)
			cleanup(trade, a, b)
			TradeService.stats.cancelled += 1
		end
	end
end

function TradeService.isEnabled()
	return Config.Trading.ENABLED == true
end

return TradeService
