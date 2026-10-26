--[[
	MarketplaceService
	物品流通层（市场售卖）。

	分两级能力，避免"要么没有、要么全开"：
	  A. 系统回收（立即可用）
	     玩家把物品卖给系统，按市场价值 × Config.Inventory.SELL_REFUND_RATIO 返金币。
	     这是物品栏的兜底出口，保证玩家永远能把东西变成钱。
	  B. 玩家挂单（已实现骨架，默认关闭）
	     Config.Marketplace.ENABLED = true 后开放：
	       listItem / cancelListing / buyListing / getListings
	     挂单数据当前存在内存里；接入持久化时把 listings 写进 DataStore 的独立键，
	     并把 PlayerInventory 的物品标为 listed 防止重复出售。

	所有金币变动都走 PlayerData:addCoins / spendCoins（服务端权威）。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))

local Marketplace = {}

Marketplace.listings = {}        -- listingId -> listing
Marketplace.listingsBySeller = {}-- userId -> { listingId, ... }
Marketplace.stats = { sold = 0, bought = 0, coinsMoved = 0 }

--[[
	A. 卖给系统。
	返回: ok(boolean), resultOrReason
	result = { coins, stack }
]]
function Marketplace.sellToSystem(playerData, uid)
	assert(playerData ~= nil, "sellToSystem requires playerData")

	local stack = playerData.inventory:getByUid(uid)
	if stack == nil then
		return false, "ItemNotFound"
	end
	if not stack:isTradeable() then
		return false, "ItemLocked"
	end

	local payout = math.floor(stack.finalPrice * Config.Inventory.SELL_REFUND_RATIO)
	payout = math.max(1, payout)

	-- #4：addCoins 到顶会截断（返回实际入账），但物品已经被移除 → 静默少给钱。
	-- 装不下就整笔拒绝并保留物品，玩家至少不会"东西没了钱也没加"。
	local headroom = (Config.Economy.MAX_COINS or math.huge) - (playerData.coins or 0)
	if payout > headroom then
		return false, "WalletFull"
	end

	-- 先移除物品，再加钱：避免加钱成功但移除失败导致刷钱
	local removed, stackOrReason = playerData.inventory:remove(uid, true)
	if not removed then
		return false, tostring(stackOrReason)
	end

	local paid = playerData:addCoins(payout, "SellToSystem")
	if not paid then
		-- 理论不会发生；真发生了就把物品放回去
		playerData.inventory:add(stackOrReason)
		return false, "PayoutFailed"
	end

	Marketplace.stats.sold += 1
	Marketplace.stats.coinsMoved += payout
	print(string.format("BidBlox: [%s] sold %s to system for %d (market %d)",
		playerData.name, stack.name, payout, stack.finalPrice))

	return true, { coins = payout, stack = stack:toClientSnapshot(), ratio = Config.Inventory.SELL_REFUND_RATIO }
end

--[[ 预估回收价（UI 展示用，不做任何写入）]]
function Marketplace.quoteSellPrice(stack)
	if stack == nil then return 0 end
	return math.max(1, math.floor((stack.finalPrice or 0) * Config.Inventory.SELL_REFUND_RATIO))
end

-- ===== B. 玩家挂单（预留，默认关闭）=====

local function newListingId()
	return string.format("lst_%d_%d", os.time(), math.random(100000, 999999))
end

--[[
	挂单出售。
	返回: ok(boolean), listingOrReason
]]
function Marketplace.listItem(playerData, uid, price)
	if Config.Marketplace.ENABLED ~= true then
		return false, "MarketplaceDisabled"
	end

	local numericPrice = tonumber(price)
	if not Util.isFiniteNumber(numericPrice) then
		return false, "InvalidPrice"
	end
	numericPrice = math.floor(numericPrice)
	if numericPrice < Config.Marketplace.MIN_PRICE or numericPrice > Config.Marketplace.MAX_PRICE then
		return false, "PriceOutOfRange"
	end

	local stack = playerData.inventory:getByUid(uid)
	if stack == nil then
		return false, "ItemNotFound"
	end
	if not stack:isTradeable() then
		return false, "ItemLocked"
	end

	local mine = Marketplace.listingsBySeller[playerData.userId] or {}
	if #mine >= Config.Marketplace.MAX_ACTIVE_LISTINGS then
		return false, "TooManyListings"
	end

	local listing = {
		id = newListingId(),
		sellerUserId = playerData.userId,
		sellerName = playerData.name,
		uid = stack.uid,
		itemId = stack.itemId,
		name = stack.name,
		quality = stack.quality,
		basePrice = stack.basePrice,
		finalPrice = stack.finalPrice,
		integrity = stack.integrity,
		capacity = stack.capacity,
		price = numericPrice,
		status = "Active",
		createdAt = os.time(),
		expiresAt = os.time() + Config.Marketplace.LISTING_DURATION,
	}

	Marketplace.listings[listing.id] = listing
	table.insert(mine, listing.id)
	Marketplace.listingsBySeller[playerData.userId] = mine

	-- 标记物品为挂单中，防止重复出售
	playerData.inventory:setListed(uid, true)
	playerData:markDirty()

	print(string.format("BidBlox: [%s] listed %s for %d (listing %s)", playerData.name, stack.name, numericPrice, listing.id))
	return true, listing
end

function Marketplace.cancelListing(playerData, listingId)
	local listing = Marketplace.listings[listingId]
	if listing == nil then
		return false, "ListingNotFound"
	end
	if listing.sellerUserId ~= playerData.userId then
		return false, "NotOwner"
	end
	if listing.status ~= "Active" then
		return false, "ListingNotActive"
	end

	listing.status = "Cancelled"
	playerData.inventory:setListed(listing.uid, false)
	playerData:markDirty()
	return true, listing
end

--[[
	购买挂单。
	买家扣款、卖家收款（扣手续费）、物品转移。
]]
function Marketplace.buyListing(buyerData, listingId)
	if Config.Marketplace.ENABLED ~= true then
		return false, "MarketplaceDisabled"
	end

	local listing = Marketplace.listings[listingId]
	if listing == nil then return false, "ListingNotFound" end
	if listing.status ~= "Active" then return false, "ListingNotActive" end
	if listing.sellerUserId == buyerData.userId then return false, "CannotBuyOwn" end
	if listing.expiresAt <= os.time() then
		listing.status = "Expired"
		return false, "ListingExpired"
	end
	if buyerData.inventory:isFull() then return false, "InventoryFull" end

	local paid, payResult = buyerData:spendCoins(listing.price, "MarketplaceBuy")
	if not paid then
		return false, tostring(payResult)
	end

	local buyerOk, buyerResult = buyerData:grantItem({
		itemId = listing.itemId,
		name = listing.name,
		quality = listing.quality,
		finalPrice = listing.finalPrice,
		paidPrice = listing.price,
		source = "Marketplace",
	})
	if not buyerOk then
		buyerData:addCoins(listing.price, "MarketplaceRefund")
		return false, tostring(buyerResult)
	end

	listing.status = "Sold"
	listing.buyerUserId = buyerData.userId
	listing.soldAt = os.time()

	-- 卖家收款（这里需要拿到卖家的 PlayerData；由调用方注入 provider）
	local fee = math.floor(listing.price * Config.Marketplace.FEE_RATIO)
	Marketplace.stats.bought += 1
	Marketplace.stats.coinsMoved += listing.price

	return true, { listing = listing, fee = fee, netToSeller = listing.price - fee }
end

function Marketplace.getListings(filter)
	local result = {}
	for _, listing in pairs(Marketplace.listings) do
		if listing.status == "Active" then
			if filter == nil or filter.itemId == nil or listing.itemId == filter.itemId then
				table.insert(result, {
					id = listing.id,
					sellerName = listing.sellerName,
					name = listing.name,
					quality = listing.quality,
					finalPrice = listing.finalPrice,
					price = listing.price,
					expiresAt = listing.expiresAt,
				})
			end
		end
	end
	table.sort(result, function(a, b) return a.price < b.price end)
	return result
end

function Marketplace.isEnabled()
	return Config.Marketplace.ENABLED == true
end

return Marketplace
