--[[
	NpcBidder
	竞拍者 NPC（批 7：拟人化出价）。

	硬规则（不可破）：
	  * 出价上限基于物品【基础价格】的 105%~115%，任何性格 / 幸运值都不能超过 basePrice * 1.15
	    —— 避免 NPC 互相抬价把价格推到天上，也给玩家留出赢的机会
	  * 每个 NPC 有自己的思考时间（Config.Economy.NPC_THINK_MIN ~ NPC_THINK_MAX）
	  * 加价幅度 = 当前最高价的 4%~9%（不低于 NPC_RAISE_MIN）
	  * 15% 概率犹豫：这一轮不出价，延迟一个思考周期
	  * 三种性格 aggressive / patient / greedy，只影响上限系数与出价节奏，不突破 1.15 硬顶

	所有方法只在服务端调用。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local NpcBidder = {}
local NpcClass = {}
NpcClass.__index = NpcClass
NpcBidder.Class = NpcClass

-- ===== 性格档案 =====
-- 数值全部来自 Config.Economy.NPC_PROFILES；这里只是整理成 id 索引 + 数组，
-- 数组用于 createSquad 洗牌轮转，id 索引用于 new() 指定性格。
-- ceilingFactor：上限系数（0.98~1.15），最终仍会被 MAX_PRICE_RATIO_MAX=1.15 硬顶截断。
-- raiseBias：加价倾向（乘在 4%~9% 上，再夹回 4%~9%）。
-- thinkBias / hesitateScale：思考时间与犹豫概率的个体倾向。
local profileDefs = Config.Economy.NPC_PROFILES
assert(type(profileDefs) == "table" and next(profileDefs) ~= nil,
	"BidBlox: Config.Economy.NPC_PROFILES is missing")

NpcBidder.Profiles = {}
NpcBidder.Archetypes = {}
for id, def in pairs(profileDefs) do
	local profile = {
		id = id,
		label = def.label or id,
		ceilingFactor = def.ceilingFactor or 1,
		raiseBias = def.raiseBias or 1,
		thinkBias = def.thinkBias or 1,
		hesitateScale = def.hesitateScale or 1,
		bidChanceScale = def.bidChanceScale or 1,
	}
	NpcBidder.Profiles[id] = profile
	table.insert(NpcBidder.Archetypes, profile)
end
table.sort(NpcBidder.Archetypes, function(a, b)
	return a.id < b.id
end)

NpcBidder.NAMES = {
	"Marco", "Vera", "Dmitri", "Lucia", "Kenji", "Adele",
	"Rufus", "Nadia", "Otto", "Priya", "Salvo", "Ingrid",
	"Tobias", "Camille", "Hassan", "Bianca", "Yuri", "Maren",
}

local usedNames = {}

local function pickName()
	local candidates = {}
	for _, name in ipairs(NpcBidder.NAMES) do
		if not usedNames[name] then
			table.insert(candidates, name)
		end
	end
	if #candidates == 0 then
		usedNames = {}
		candidates = NpcBidder.NAMES
	end
	local name = candidates[math.random(1, #candidates)]
	usedNames[name] = true
	return name
end

function NpcBidder.releaseName(name)
	if name then usedNames[name] = nil end
end

--[[
	创建 NPC。
	index: 队伍里的序号
	personalityId: 指定性格（aggressive / patient / greedy），nil 随机
	luckPercent: 玩家幸运值，越高 NPC 竞争强度略降
]]
function NpcBidder.new(index, personalityId, luckPercent)
	local self = setmetatable({}, NpcClass)
	self.index = index or 1
	self.name = pickName()
	self.id = string.format("npc_%d_%s", self.index, string.lower(self.name))

	local profile = personalityId and NpcBidder.Profiles[personalityId] or nil
	if profile == nil then
		profile = NpcBidder.Archetypes[math.random(1, #NpcBidder.Archetypes)]
	end
	self.personality = profile
	self.archetype = profile -- 兼容旧字段（部分快照 / 调试代码仍会读 archetype）

	local luck = math.clamp(tonumber(luckPercent) or 0, 0, Config.Levels.MAX_LUCK or 100)
	self.luckDampen = 1 - (luck / 100) * 0.6

	-- 个体差异：同一性格也不是每局一个模子
	local variance = Util.randomRange(Config.Economy.NPC_VARIANCE_MIN, Config.Economy.NPC_VARIANCE_MAX)
	self.thinkBias = profile.thinkBias * variance
	self.raiseJitter = Util.randomRange(Config.Economy.NPC_VARIANCE_MIN, Config.Economy.NPC_VARIANCE_MAX)
	self.hesitateScale = profile.hesitateScale * variance
	self.bidChanceScale = profile.bidChanceScale * variance
	self.reactionScale = 1 / self.thinkBias -- 保留旧字段：越小反应越快
	self.aggression = profile.raiseBias * variance -- 保留旧字段

	self.ceiling = 0
	self.hardCap = 0
	self.hasBidThisRound = false
	self.currentBid = 0
	self.gaveUp = false
	self.hesitations = 0
	self.nextDecisionAt = 0
	self.lastBidAt = 0
	return self
end

--[[ 开拍前按物品基础价计算本 NPC 的上限；返回实际上限 ]]
function NpcClass:prepareForItem(item, now)
	assert(item ~= nil, "BidBlox: NpcBidder:prepareForItem requires an item")

	local basePrice = math.max(1, tonumber(item.basePrice) or 1)
	local minRatio = Config.Npc.MAX_PRICE_RATIO_MIN   -- 1.05
	local maxRatio = Config.Npc.MAX_PRICE_RATIO_MAX   -- 1.15

	-- 硬上限：任何性格、任何幸运值都不能超过 basePrice * 1.15
	-- HARD_PRICE_RATIO_MAX 是独立于性格区间的绝对系数，防止以后调高 MAX_PRICE_RATIO_MAX 把约束冲掉
	local hardRatio = math.min(maxRatio, Config.Npc.HARD_PRICE_RATIO_MAX or maxRatio)
	local hardCap = math.max(1, math.floor(basePrice * hardRatio))

	-- 在 105%~115% 的带内取位，再乘性格上限系数，最后夹回带内
	local pos = Util.randomRange(0.15, 1.0) * (self.luckDampen or 1)
	local ratio = minRatio + (maxRatio - minRatio) * math.clamp(pos, 0, 1)
	ratio = ratio * (self.personality.ceilingFactor or 1)
	ratio = math.clamp(ratio, minRatio, maxRatio)

	self.hardCap = hardCap
	self.ceiling = math.min(hardCap, math.max(1, math.floor(basePrice * ratio)))

	self.hasBidThisRound = false
	self.currentBid = 0
	self.gaveUp = false
	self.hesitations = 0
	self.lastBidAt = 0
	self.nextDecisionAt = (now or os.clock()) + self:rollThinkTime()
	return self.ceiling
end

function NpcClass:isWilling(currentPrice)
	return (not self.gaveUp) and currentPrice < self.ceiling
end

--[[
	下一次加价：当前最高价的 4%~9%（不低于 NPC_RAISE_MIN），
	再夹到自己的 ceiling 与 basePrice*1.15 硬上限之内。
]]
function NpcClass:nextBidAmount(currentPrice)
	local price = math.max(0, tonumber(currentPrice) or 0)
	local cap = math.min(self.ceiling or 0, self.hardCap or self.ceiling or 0)
	if price >= cap then
		return nil
	end

	local pctMin = Config.Economy.NPC_RAISE_PCT_MIN
	local pctMax = Config.Economy.NPC_RAISE_PCT_MAX
	local pct = Util.randomRange(pctMin, pctMax) * (self.personality.raiseBias or 1) * (self.raiseJitter or 1)
	pct = math.clamp(pct, pctMin, pctMax)

	local step = math.max(Config.Economy.NPC_RAISE_MIN, math.floor(price * pct))
	step = math.min(step, Config.Economy.NPC_RAISE_MAX)

	local amount = price + math.max(step, Config.Economy.BID_INCREMENT)
	-- 双保险：既不超过自己的 ceiling，也不超过 basePrice*1.15 的硬上限
	amount = math.min(amount, cap)
	if amount <= price then
		return nil
	end
	return amount
end

--[[ 这一轮是否愿意出价（55% 基础概率，按性格缩放） ]]
function NpcClass:rollIntent()
	local chance = math.clamp(Config.Npc.BID_CHANCE * (self.bidChanceScale or 1), 0.05, 0.95)
	return math.random() < chance
end

--[[ 犹豫：15% 概率这一轮不出价；按性格缩放 ]]
function NpcClass:rollHesitation()
	local chance = math.clamp(Config.Economy.NPC_HESITATE_CHANCE * (self.hesitateScale or 1), 0, 1)
	return math.random() < chance
end

--[[ 犹豫一次：跳过这一轮，下一轮要再等一个完整思考周期 ]]
function NpcClass:hesitate(now)
	self.hesitations = (self.hesitations or 0) + 1
	local at = now or os.clock()
	self.nextDecisionAt = at + self:rollThinkTime()
	return self.nextDecisionAt
end

--[[ 本次决策的思考时间：1.2~3.5 秒随机，按性格 / 个体倾向缩放后仍夹在区间内 ]]
function NpcClass:rollThinkTime()
	local minT = Config.Economy.NPC_THINK_MIN
	local maxT = Config.Economy.NPC_THINK_MAX
	local t = Util.randomRange(minT, maxT) * (self.thinkBias or 1)
	return math.clamp(t, minT, maxT)
end

function NpcClass:scheduleNextDecision(now, urgent)
	local at = now or os.clock()
	local gap = self:rollThinkTime()

	-- 最后几秒的紧迫感：沿用 Config.Npc.URGENCY_MULTIPLIER，但思考时间不跌出下限
	if urgent then
		gap = math.max(Config.Economy.NPC_THINK_MIN, gap * Config.Npc.URGENCY_MULTIPLIER)
	end

	-- 同一次出价后至少隔一个最短思考周期，避免连续刷屏
	if self.lastBidAt > 0 then
		local earliest = self.lastBidAt + Config.Economy.NPC_THINK_MIN
		if at + gap < earliest then
			gap = earliest - at
		end
	end

	self.nextDecisionAt = at + math.max(0.3, gap)
	return self.nextDecisionAt
end

function NpcClass:markBid(amount, now)
	self.hasBidThisRound = true
	self.currentBid = amount
	self.lastBidAt = now or os.clock()
end

function NpcClass:markGaveUp()
	self.gaveUp = true
end

function NpcClass:toClientSnapshot()
	return {
		id = self.id,
		npcId = self.npcId,
		name = self.name,
		index = self.index,
		personality = self.personality.id,
		personalityLabel = self.personality.label,
		-- 兼容旧客户端：archetype / archetypeLabel 仍指向同一个性格
		archetype = self.personality.id,
		archetypeLabel = self.personality.label,
		hasBid = self.hasBidThisRound,
		currentBid = self.currentBid,
		gaveUp = self.gaveUp,
	}
end

function NpcClass:toDebugString()
	return string.format("%s(%s) ceiling=%d hardCap=%d bid=%d gaveUp=%s hesitations=%d",
		self.name, self.personality.id, self.ceiling, self.hardCap, self.currentBid,
		tostring(self.gaveUp), self.hesitations or 0)
end

--[[ 创建一队 NPC；性格尽量轮转覆盖，避免整队同一种脾气 ]]
function NpcBidder.createSquad(count, luckPercent)
	local squad = {}
	local pool = {}
	for _, profile in ipairs(NpcBidder.Archetypes) do
		table.insert(pool, profile.id)
	end
	for index = #pool, 2, -1 do
		local swap = math.random(1, index)
		pool[index], pool[swap] = pool[swap], pool[index]
	end
	for index = 1, count do
		local personalityId = pool[((index - 1) % #pool) + 1]
		table.insert(squad, NpcBidder.new(index, personalityId, luckPercent))
	end
	return squad
end

function NpcBidder.releaseSquad(squad)
	if type(squad) ~= "table" then return end
	for _, npc in ipairs(squad) do
		NpcBidder.releaseName(npc.name)
	end
end

--[[ 拍卖页的 8 个程序化 NPC 模型（ReplicatedStorage.BidBlox.Characters.<id>） ]]
NpcBidder.Models = {
	"npc_rich",
	"npc_dealer",
	"npc_granny",
	"npc_nerd",
	"npc_brawler",
	"npc_butler",
	"npc_kid",
	"npc_ghost",
}

--[[ 给这一队 NPC 各分配一个不重复的模型 id（房间有 N 个 NPC 就抽 N 个）
     洗牌后按顺序取，数量永远不超过模型池；重复开价会重新抽一组，让每轮面孔不一样 ]]
function NpcBidder.assignModels(squad, forced)
	if type(squad) ~= "table" then return end
	local pool = {}
	for _, id in ipairs(NpcBidder.Models) do
		table.insert(pool, id)
	end
	for index = #pool, 2, -1 do
		local swap = math.random(1, index)
		pool[index], pool[swap] = pool[swap], pool[index]
	end
	for index, npc in ipairs(squad) do
		local id = forced and forced[index] or pool[((index - 1) % #pool) + 1]
		npc.npcId = id
	end
end

--[[ 某个 NPC 的模型 id；没有分配过就返回 nil（客户端会跳过这个头像位） ]]
function NpcClass:getModelId()
	return self.npcId
end

return NpcBidder
