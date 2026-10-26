--[[
	PlayerInventory
	玩家物品栏（服务端权威，V2 改为容量制）。

	与 V1 的区别：
	  * 不再是"件数上限"，而是"格子容量制"：每件物品有 capacity，占用若干格子
	  * usedSlots = 所有物品 capacity 之和；isFull 判定 usedSlots + 新增 > maxSlots
	  * maxSlots 可由商城升级（每次 +5），随存档持久化

	ItemStack 字段：
	  { uid, itemId, name, quality, basePrice, finalPrice, integrity, capacity,
	    paidPrice, acquiredAt, roundId, source, listed, locked, metadata }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))

local PlayerInventory = {}
local StackClass = {}
StackClass.__index = StackClass
PlayerInventory.Stack = StackClass

-- ===== ItemStack =====

function PlayerInventory.newStack(payload)
	local data = type(payload) == "table" and payload or {}
	local self = setmetatable({}, StackClass)

	self.uid = data.uid or HttpService:GenerateGUID(false)
	self.itemId = tostring(data.itemId or "unknown")
	self.name = tostring(data.name or "Unknown Item")
	self.quality = Quality.isValid(data.quality) and data.quality or (data.rarity or Quality.Common)

	self.basePrice = math.max(0, math.floor(tonumber(data.basePrice) or 0))
	-- 兼容旧存档：没有 finalPrice 就用 marketValue，再退回 basePrice
	local market = tonumber(data.finalPrice) or tonumber(data.marketValue) or self.basePrice
	self.finalPrice = math.max(0, math.floor(market))
	self.integrity = math.clamp(math.floor(tonumber(data.integrity) or Config.Integrity.DEFAULT), 1, 100)
	self.capacity = math.max(1, math.floor(tonumber(data.capacity) or 1))

	self.paidPrice = math.max(0, math.floor(tonumber(data.paidPrice) or 0))
	self.acquiredAt = tonumber(data.acquiredAt) or os.time()
	self.roundId = tonumber(data.roundId) or 0
	self.source = tostring(data.source or "Auction")

	self.listed = data.listed == true
	self.locked = data.locked == true
	self.metadata = Util.deepCopy(data.metadata) or {}

	return self
end

function StackClass:isTradeable()
	return (not self.listed) and (not self.locked)
end

--[[ 相对买入价的盈亏 ]]
function StackClass:getProfit()
	return self.finalPrice - self.paidPrice
end

function StackClass:toClientSnapshot()
	return {
		uid = self.uid,
		itemId = self.itemId,
		name = self.name,
		quality = self.quality,
		qualityLabel = Quality.label(self.quality),
		qualityColor = Quality.color(self.quality):ToHex(),
		initial = Quality.initial(self.name),
		basePrice = self.basePrice,
		finalPrice = self.finalPrice,
		integrity = self.integrity,
		capacity = self.capacity,
		paidPrice = self.paidPrice,
		acquiredAt = self.acquiredAt,
		roundId = self.roundId,
		source = self.source,
		listed = self.listed,
		locked = self.locked,
	}
end

function StackClass:toSaveData()
	return {
		uid = self.uid,
		itemId = self.itemId,
		name = self.name,
		quality = self.quality,
		basePrice = self.basePrice,
		finalPrice = self.finalPrice,
		integrity = self.integrity,
		capacity = self.capacity,
		paidPrice = self.paidPrice,
		acquiredAt = self.acquiredAt,
		roundId = self.roundId,
		source = self.source,
		listed = self.listed,
		locked = self.locked,
		metadata = Util.deepCopy(self.metadata),
	}
end

-- ===== PlayerInventory =====

function PlayerInventory.new(ownerName, options)
	local self = setmetatable({}, { __index = PlayerInventory })
	self.ownerName = tostring(ownerName or "Unknown")

	local opts = type(options) == "table" and options or {}
	self.maxSlots = math.max(1, math.floor(tonumber(opts.maxSlots) or Config.Inventory.BASE_SLOTS))
	self.upgradeLevel = math.max(0, math.floor(tonumber(opts.upgradeLevel) or 0))

	self.stacks = {}
	self.indexByUid = {}
	self.dirty = false
	self.totalSpent = 0
	self.totalEarned = 0

	self.usedSlots = 0
	return self
end

function PlayerInventory:getCount()
	return #self.stacks
end

function PlayerInventory:getUsedSlots()
	return self.usedSlots
end

function PlayerInventory:getFreeSlots()
	return math.max(0, self.maxSlots - self.usedSlots)
end

--[[
	能否再放进 capacity 个格子。
	返回: ok, remainingSlots
]]
function PlayerInventory:canFit(capacity)
	local need = math.max(1, math.floor(tonumber(capacity) or 1))
	return (self.usedSlots + need) <= self.maxSlots, self:getFreeSlots()
end

function PlayerInventory:isFull()
	return self.usedSlots >= self.maxSlots
end

--[[ 重新累加已占用格子（读档 / 升级后调用）]]
function PlayerInventory:recount()
	local total = 0
	for _, stack in ipairs(self.stacks) do
		total += stack.capacity
	end
	self.usedSlots = total
	return total
end

--[[
	加入一件物品（容量不足时拒绝）。
	返回: ok, stackOrReason
]]
function PlayerInventory:add(stackOrPayload)
	local stack = stackOrPayload
	if not getmetatable(stack) or getmetatable(stack).__index ~= StackClass then
		stack = PlayerInventory.newStack(stackOrPayload)
	end

	if self.indexByUid[stack.uid] ~= nil then
		return false, "DuplicateUid"
	end
	if (self.usedSlots + stack.capacity) > self.maxSlots then
		return false, "InventoryFull"
	end

	table.insert(self.stacks, stack)
	self.indexByUid[stack.uid] = stack
	self.usedSlots += stack.capacity
	self.totalSpent += stack.paidPrice
	self.dirty = true

	print(string.format("BidBlox: [%s] inventory +%s (%s) slots=%d/%d",
		self.ownerName, stack.name, stack.quality, self.usedSlots, self.maxSlots))

	return true, stack
end

function PlayerInventory:getByUid(uid)
	if type(uid) ~= "string" then return nil end
	return self.indexByUid[uid]
end

function PlayerInventory:getAll()
	return self.stacks
end

function PlayerInventory:remove(uid, requireTradeable)
	local stack = self:getByUid(uid)
	if stack == nil then
		return false, "NotFound"
	end
	if requireTradeable and not stack:isTradeable() then
		return false, "ItemLocked"
	end

	self.indexByUid[uid] = nil
	for index, candidate in ipairs(self.stacks) do
		if candidate.uid == uid then
			table.remove(self.stacks, index)
			break
		end
	end
	self.usedSlots = math.max(0, self.usedSlots - stack.capacity)
	self.dirty = true
	return true, stack
end

function PlayerInventory:setListed(uid, isListed)
	local stack = self:getByUid(uid)
	if stack == nil then return false, "NotFound" end
	if stack.locked then return false, "ItemLocked" end
	stack.listed = isListed == true
	self.dirty = true
	return true, stack
end

function PlayerInventory:setLocked(uid, isLocked)
	local stack = self:getByUid(uid)
	if stack == nil then return false, "NotFound" end
	stack.locked = isLocked == true
	self.dirty = true
	return true, stack
end

function PlayerInventory:takeMany(uids, requireTradeable)
	assert(type(uids) == "table", "uids must be a table")

	local resolved = {}
	for _, uid in ipairs(uids) do
		local stack = self:getByUid(uid)
		if stack == nil then return false, "NotFound:" .. tostring(uid) end
		if requireTradeable and not stack:isTradeable() then
			return false, "ItemLocked:" .. tostring(uid)
		end
		table.insert(resolved, stack)
	end

	for _, stack in ipairs(resolved) do
		self:remove(stack.uid, false)
	end
	return true, resolved
end

--[[
	扩容。由商城升级调用。
	返回: ok, newMaxSlots
]]
function PlayerInventory:upgradeSlots(slots)
	local add = math.max(1, math.floor(tonumber(slots) or Config.Inventory.UPGRADE_SLOTS))
	local newMax = math.min(Config.Inventory.MAX_SLOTS, self.maxSlots + add)
	if newMax <= self.maxSlots then
		return false, "MaxSlotsReached"
	end
	self.maxSlots = newMax
	self.upgradeLevel += 1
	self.dirty = true
	print(string.format("BidBlox: [%s] inventory upgraded -> %d slots (level %d)",
		self.ownerName, self.maxSlots, self.upgradeLevel))
	return true, newMax
end

--[[ 汇总：总市值 / 总成本 / 浮动盈亏 / 按品质分类 ]]
function PlayerInventory:getStats()
	local totalMarket, totalPaid = 0, 0
	local byQuality = {}
	for _, stack in ipairs(self.stacks) do
		totalMarket += stack.finalPrice
		totalPaid += stack.paidPrice
		byQuality[stack.quality] = (byQuality[stack.quality] or 0) + 1
	end
	return {
		count = #self.stacks,
		maxSlots = self.maxSlots,
		usedSlots = self.usedSlots,
		freeSlots = self:getFreeSlots(),
		totalMarketValue = totalMarket,
		totalPaidValue = totalPaid,
		profit = totalMarket - totalPaid,
		byQuality = byQuality,
	}
end

function PlayerInventory:toClientSnapshot()
	local list = {}
	for _, stack in ipairs(self.stacks) do
		table.insert(list, stack:toClientSnapshot())
	end
	return {
		count = #list,
		maxSlots = self.maxSlots,
		usedSlots = self.usedSlots,
		upgradeLevel = self.upgradeLevel,
		items = list,
		stats = self:getStats(),
	}
end

function PlayerInventory:toSaveData()
	local list = {}
	for _, stack in ipairs(self.stacks) do
		table.insert(list, stack:toSaveData())
	end
	return {
		maxSlots = self.maxSlots,
		upgradeLevel = self.upgradeLevel,
		stacks = list,
		totalSpent = self.totalSpent,
		totalEarned = self.totalEarned,
	}
end

function PlayerInventory:loadSaveData(data)
	if type(data) ~= "table" then
		return 0
	end

	self.stacks = {}
	self.indexByUid = {}

	if Util.isFiniteNumber(data.maxSlots) then
		self.maxSlots = math.clamp(math.floor(data.maxSlots), 1, Config.Inventory.MAX_SLOTS)
	end
	if Util.isFiniteNumber(data.upgradeLevel) then
		self.upgradeLevel = math.max(0, math.floor(data.upgradeLevel))
	end

	local restored = 0
	self.usedSlots = 0
	for _, raw in ipairs(data.stacks or {}) do
		if type(raw) == "table" then
			local stack = PlayerInventory.newStack(raw)
			if self.usedSlots + stack.capacity <= self.maxSlots then
				-- 批 3：locked 必须跟着存档走（玩家手动锁定的物品重启后仍然锁定）
				stack.locked = raw.locked == true
				-- listed 仍然是会话态：上架中的物品不跨会话恢复
				stack.listed = false
				table.insert(self.stacks, stack)
				self.indexByUid[stack.uid] = stack
				self.usedSlots += stack.capacity
				restored += 1
			end
		end
	end

	self:recount()

	self.totalSpent = Util.isFiniteNumber(data.totalSpent) and math.floor(data.totalSpent) or 0
	self.totalEarned = Util.isFiniteNumber(data.totalEarned) and math.floor(data.totalEarned) or 0
	self.dirty = false
	return restored
end

function PlayerInventory:markClean()
	self.dirty = false
end

function PlayerInventory:isDirty()
	return self.dirty
end

return PlayerInventory
