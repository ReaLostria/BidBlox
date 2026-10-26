--[[
	InventoryService
	物品栏业务层（服务端）。

	职责：把"客户端想对物品栏做什么"翻译成经过校验的权威操作，
	     并在改动后同步 UI + 标记存档。

	当前开放：
	  * sellItem  —— 卖给系统换金币（物品栏的兜底出口）
	  * getSnapshot —— 只读查询
	预留（Config.Marketplace / Config.Trading 打开后启用）：
	  * listItem / cancelListing  —— 挂单到市场
	  * proposeTrade / acceptTrade / confirmTrade —— 玩家间交易

	所有入口都返回 ok(boolean), resultOrReason，方便 Bootstrap 统一回包。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Marketplace = require(script.Parent:WaitForChild("MarketplaceService"))
local TradeService = require(script.Parent:WaitForChild("TradeService"))

local InventoryService = {}

-- 由 Bootstrap 注入，避免循环 require
InventoryService.providers = {
	getPlayerData = nil,   -- function(player) -> PlayerData
	pushPlayerData = nil,  -- function(player)
	markDirty = nil,       -- function(player)
	saveNow = nil,         -- function(player, reason)
	scheduleSave = nil,    -- function(player, reason) 合并写盘，不阻塞调用方
}

function InventoryService.inject(dependencies)
	assert(type(dependencies) == "table", "InventoryService.inject expects a table")
	for key, value in pairs(dependencies) do
		InventoryService.providers[key] = value
	end
	return true
end

local function getData(player)
	local provider = InventoryService.providers.getPlayerData
	return provider and provider(player) or nil
end

local function afterChange(player, data, reason)
	if InventoryService.providers.pushPlayerData then
		InventoryService.providers.pushPlayerData(player)
	end
	if data then
		data:markDirty()
	end
	if InventoryService.providers.markDirty then
		InventoryService.providers.markDirty(player)
	end
	-- 不再每次改动都强制写库：交给 GameManager 的合并调度
	if reason and InventoryService.providers.scheduleSave then
		InventoryService.providers.scheduleSave(player, reason)
	end
end

--[[ 只读快照 ]]
function InventoryService.getSnapshot(player)
	local data = getData(player)
	if data == nil then return nil end
	return data.inventory:toClientSnapshot()
end

--[[ 预估回收价，UI 展示用 ]]
function InventoryService.quoteSell(player, uid)
	local data = getData(player)
	if data == nil then return nil end
	local stack = data.inventory:getByUid(uid)
	if stack == nil then return nil end
	return {
		uid = uid,
		payout = Marketplace.quoteSellPrice(stack),
		finalPrice = stack.finalPrice,
		ratio = Config.Inventory.SELL_REFUND_RATIO,
	}
end

--[[
	卖给系统。
	返回: ok(boolean), resultOrReason
]]
function InventoryService.sellItem(player, uid)
	local data = getData(player)
	if data == nil then
		return false, "NoPlayerData"
	end
	if type(uid) ~= "string" then
		return false, "InvalidUid"
	end

	local ok, result = Marketplace.sellToSystem(data, uid)
	if not ok then
		return false, tostring(result)
	end

	-- 卖东西会改金币 + 物品栏：交合并调度，不阻塞调用方
	afterChange(player, data, "SellItem")
	return true, {
		coins = result.coins,
		name = result.stack and result.stack.name or "",
		text = string.format("Sold for %d coins", result.coins),
	}
end
--[[
	批量卖给系统。
	uids: { string }，去重后最多 Config.Inventory.SELL_BATCH_MAX 个。
	整批只触发一次 UI 同步和一次合并写盘 —— 这是"一键售卖"不卡的关键。
	返回: ok(boolean), resultOrReason
	result = { count, coins }
]]
function InventoryService.sellItems(player, uids)
	local data = getData(player)
	if data == nil then
		return false, "NoPlayerData"
	end
	if type(uids) ~= "table" then
		return false, "InvalidPayload"
	end

	local max = Config.Inventory.SELL_BATCH_MAX or 50
	local seen = {}
	local clean = {}
	for _, uid in ipairs(uids) do
		if type(uid) == "string" and not seen[uid] then
			seen[uid] = true
			table.insert(clean, uid)
			if #clean >= max then break end
		end
	end
	if #clean == 0 then
		return false, "NoItems"
	end

	local count = 0
	local totalCoins = 0
	for _, uid in ipairs(clean) do
		local ok, result = Marketplace.sellToSystem(data, uid)
		if ok then
			count += 1
			totalCoins += result.coins
		end
	end

	if count == 0 then
		return false, "NothingSold"
	end

	-- 整批只同步一次界面 / 只在最后请求一次写盘
	afterChange(player, data, "SellItems")
	-- #4：钱包到顶时后面的会卖不出去，把「没卖掉几件」回给调用方提示，别让玩家以为全卖了
	return true, { count = count, coins = totalCoins, skipped = #clean - count }
end

-- ===== 预留：市场挂单 =====

function InventoryService.listItem(player, uid, price)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local ok, result = Marketplace.listItem(data, uid, price)
	if not ok then return false, tostring(result) end

	afterChange(player, data, nil)
	return true, result
end

function InventoryService.cancelListing(player, listingId)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local ok, result = Marketplace.cancelListing(data, listingId)
	if not ok then return false, tostring(result) end

	afterChange(player, data, nil)
	return true, result
end

function InventoryService.getMarketListings(filter)
	return Marketplace.getListings(filter)
end

-- ===== 预留：玩家间交易 =====

function InventoryService.proposeTrade(player, targetUserId, offerItems, offerCoins, requestItems, requestCoins)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local target = game:GetService("Players"):GetPlayerByUserId(tonumber(targetUserId) or 0)
	if target == nil then return false, "TargetOffline" end

	local targetData = getData(target)
	if targetData == nil then return false, "TargetNoPlayerData" end

	local ok, result = TradeService.propose(data, targetData, offerItems, offerCoins, requestItems, requestCoins)
	if not ok then return false, tostring(result) end

	afterChange(player, data, nil)
	afterChange(target, targetData, nil)
	return true, result
end

function InventoryService.acceptTrade(player, provider)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local trade = TradeService.getTrade(player.UserId)
	if trade == nil then return false, "NoTrade" end

	local ok, result = TradeService.accept(trade, provider)
	if not ok then return false, tostring(result) end
	return true, result
end

function InventoryService.confirmTrade(player, provider)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local trade = TradeService.getTrade(player.UserId)
	if trade == nil then return false, "NoTrade" end

	local ok, result = TradeService.confirm(trade, player.UserId, provider)
	if not ok then return false, tostring(result) end
	return true, result
end

function InventoryService.declineTrade(player, provider)
	local data = getData(player)
	if data == nil then return false, "NoPlayerData" end

	local trade = TradeService.getTrade(player.UserId)
	if trade == nil then return false, "NoTrade" end

	local ok, result = TradeService.decline(trade, provider)
	if not ok then return false, tostring(result) end

	afterChange(player, data, nil)
	return true, result
end

function InventoryService.isMarketEnabled()
	return Marketplace.isEnabled()
end

function InventoryService.isTradingEnabled()
	return TradeService.isEnabled()
end

return InventoryService
