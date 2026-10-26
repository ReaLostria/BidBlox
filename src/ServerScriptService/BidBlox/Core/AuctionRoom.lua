--[[
	AuctionRoom —— 整仓竞拍（V3 核心改动）

	玩法变更（对应反馈）：
	  * 一个房间 = 一个"拍卖仓库"，玩家拍的是整个仓库，而不是单件物品
	  * 起拍价 = 仓内所有物品起拍价之和
	  * 玩家看不到具体价值，只能根据品质构成 + 起拍价判断值不值
	  * 拍成后进入"清点阶段"：服务端揭示每件物品的完整信息，
	    玩家在物品栏容量允许范围内自选保留哪些、抛弃哪些
	  * 未在时限内清点的物品按"单位容量价值最高"自动保留，其余抛弃

	阶段：
	  Waiting      房间存在，可查看仓库，尚未开拍
	  Bidding      正在竞价（NPC 按基础价总额的 105%~115% 封顶）
	  HaulSelection 已成交，玩家正在挑选要保留的物品
	  Done         本轮结束，等房间倒计时到点

	铁律：只有本房占用者才可能被扣款；未参拍者金币永不变动。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Item = require(BidBlox:WaitForChild("Modules"):WaitForChild("Item"))
local NpcBidder = require(BidBlox:WaitForChild("Modules"):WaitForChild("NpcBidder"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))
local PlayerData = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerData"))
local LevelManager = require(BidBlox:WaitForChild("Modules"):WaitForChild("LevelManager"))
local Bid = require(BidBlox:WaitForChild("Modules"):WaitForChild("Bid"))

local AuctionRoom = {}
local RoomClass = {}
RoomClass.__index = RoomClass
AuctionRoom.Class = RoomClass

AuctionRoom.Phases = {
	Waiting = "Waiting",
	Bidding = "Bidding",
	HaulSelection = "HaulSelection",
	Done = "Done",
	Expired = "Expired",
}

-- ===== 预留余额（单点校验）=====

--[[
	中标之后、真正扣款（commitHaul）之前，这笔钱必须"看得见但花不掉"。

	以前是靠 Bootstrap 里按阶段拒绝 SellItem / SellItems / BuyUpgrade 一个个打补丁：
	堵不全（MarketplaceBuy / TradeOut / RoomEntryFee 都是花钱入口），也会误伤正常操作。
	现在改成 PlayerData.reservedCoins 单点校验 —— spendCoins 只认「可用余额」，
	任何花钱入口都自动被卡住，不需要逐个 Remote 白名单。

	Config.Economy.RESERVE_COINS_ENABLED = false 时整体退回旧语义（不预留、不释放）。
]]
local function reserveEnabled()
	return Config.Economy.RESERVE_COINS_ENABLED ~= false
end

--[[
	释放某个玩家在本房间上的预留。

	容错是必须的：玩家可能已经掉线、档案可能已经被回收（data == nil），
	这种情况下也不许抛错 —— 清理路径往往是在 pcall / 结算尾声里跑的。

	userId == 0（NPC 赢 / 无人出价）或 amount <= 0 时什么都不做。
]]
local function clearReservation(self, userId, amount)
	if not reserveEnabled() then return 0 end

	local uid = tonumber(userId) or 0
	local value = math.floor(tonumber(amount) or 0)
	if uid == 0 or value <= 0 then return 0 end

	local data
	local player = self.registry.getPlayer(uid)
	if player then
		data = self.registry.getPlayerData(player)
	end
	if data == nil then
		-- 玩家没了：退回到结算时抓到的那个 data（同一份内存对象）
		local winner = self.winnerData
		if winner and winner.userId == uid then
			data = winner
		end
	end
	if data == nil or type(data.releaseCoins) ~= "function" then
		return 0
	end

	local total = data:releaseCoins(value)
	print(string.format("[BidBlox][reserve] %s -%d -> %d", tostring(data.name or uid), value, total))
	return value
end

--[[
	记下"谁的多少钱被圈住了"。
	只需要记一笔：一间房同一时刻最多只有一个中标者 + 一笔 pendingPayment。
	这样所有清理路径都只要调一次 releaseReservation() 就不会残留。
]]
function RoomClass:reserveFor(userId, amount)
	if not reserveEnabled() then return 0 end

	local uid = tonumber(userId) or 0
	local value = math.floor(tonumber(amount) or 0)
	if uid == 0 or value <= 0 then return 0 end

	-- 理论上不会有第二笔：先清掉旧的再记新的，绝不叠加
	if (self.reservedAmount or 0) > 0 then
		self:releaseReservation()
	end

	local player = self.registry.getPlayer(uid)
	local data = player and self.registry.getPlayerData(player) or nil
	if data == nil or type(data.reserveCoins) ~= "function" then
		return 0
	end

	local total = data:reserveCoins(value)
	self.reservedUserId = uid
	self.reservedAmount = value
	print(string.format("[BidBlox][reserve] %s +%d -> %d", tostring(data.name or uid), value, total))
	return value
end

--[[
	释放本房间当前那一笔预留（幂等：没有预留时直接返回 0）。

	所有会让中标款"不再欠着"的路径都必须先过这里：
	commitHaul（扣款前）、abandonHaul、removePlayer、resetToWaiting、
	closeAndReplace、expire、destroy、abortBid。
]]
function RoomClass:releaseReservation()
	local uid = self.reservedUserId or 0
	local amount = self.reservedAmount or 0
	self.reservedUserId = 0
	self.reservedAmount = 0
	if uid == 0 or amount <= 0 then return 0 end
	return clearReservation(self, uid, amount)
end

--[[
	提前落锤的最短竞价时长：NPC 全部放弃时，也要"真的拍了一会儿"或"价格被抬过一次"才允许收锤，
	否则玩家出一次价就被秒判赢，体验像"根本没人抢"。
	取 math.min(10, BIDDING_DURATION * 0.4)（当前 Config 下 = 10 秒），不新增 Config 键。
]]
local BIDDING_EARLY_SETTLE_MIN_SECONDS = math.min(10, Config.Auction.BIDDING_DURATION * 0.4)

local itemUidCounter = 0
local function nextItemUid()
	itemUidCounter += 1
	return string.format("wh_%d_%d", os.time(), itemUidCounter)
end

--[[
	构造函数
	tier: Config.Rooms.TIERS 里的一条
	registry: { getPlayer, getPlayerData, pushPlayerData, saveProfile }
	idSuffix: 房间编号
]]
function AuctionRoom.new(tier, registry, idSuffix)
	assert(type(tier) == "table", "AuctionRoom.new requires a tier config")
	assert(type(registry) == "table", "AuctionRoom.new requires a registry")

	local self = setmetatable({}, RoomClass)

	self.tier = tier
	self.tierNumber = tier.tier
	self.id = string.format("garage%d_%s", tier.tier, tostring(idSuffix or math.random(1000, 9999)))
	self.name = tier.name
	self.tierLabel = tier.tierLabel
	self.theme = tier.theme
	self.entryFee = math.max(0, math.floor(tonumber(tier.entryFee) or 0))
	-- B2：谁还握着"这次进房已交、还没退过败局补偿"的房费（房费每次进房只扣一次，
	-- 房间会跨多轮复用，所以必须记账，否则同一笔房费可以反复退）
	self.entryFeePaid = {}
	self.timeLimit = math.max(30, math.floor(tonumber(tier.timeLimit) or 180))

	self.registry = registry
	self.phase = AuctionRoom.Phases.Waiting

	self.occupants = {}
	self.occupantCount = 0

	self.createdAt = os.clock()
	self.expiresAt = self.createdAt + self.timeLimit

	local npcCount = math.random(tier.npcMin or 1, tier.npcMax or 3)
	self.npcs = NpcBidder.createSquad(npcCount, 0)
	-- 建房时先分好模型，开价时再重抽一组（每轮面孔会换）
	NpcBidder.assignModels(self.npcs)

	-- 仓库内容
	self.items = {}
	self.startingPrice = 0
	self.totalBasePrice = 0
	self.totalValue = 0
	self.totalCapacity = 0

	-- 竞价状态
	self.highestBid = 0
	self.highestBidderUserId = 0
	self.highestBidderName = ""
	self.highestBidderKind = ""
	self.bids = {}
	self.startedAt = 0
	self.endsAt = 0
	self.extensionsUsed = 0

	-- 清点阶段
	self.haulEndsAt = 0
	self.haulSelection = {}   -- userId -> { kept = {uid}, committed = bool }
	self.winnerUserId = 0
	self.finalPrice = 0
	self.pendingHaul = {}     -- uid -> item（等待玩家决定去留）

	-- 预留余额（与 pendingPayment 配对）：谁的中标款被圈住了、圈了多少
	self.reservedUserId = 0
	self.reservedAmount = 0

	self.ticking = false
	self.runToken = 0
	self.lastHaulInfo = nil

	self:spawnWarehouse()

	return self
end

-- ===== 仓库生成 =====

--[[
	按档位容量随机刷出物品，构成一个仓库。
	数量 = lotCapacity × [MIN_RATIO, MAX_RATIO]
	起拍价 = 所有物品起拍价之和
]]
--[[ 把 capacity 拆成最接近正方形的整数矩形（严格 w*h == capacity）]]
local function bestRectFor(capacity)
	local cap = math.max(1, math.floor(tonumber(capacity) or 1))
	local bestW, bestH = 1, cap
	for w = 1, math.floor(math.sqrt(cap)) do
		if cap % w == 0 then
			bestW, bestH = w, math.floor(cap / w)
		end
	end
	return bestW, bestH
end
AuctionRoom.bestRectFor = bestRectFor

--[[
	按网格生成仓库。

	规则（已与产品确认）：
	  * 仓库是一个 gridW × gridH 的格子容器，格数由档位决定（24 / 36 / 60）
	  * 每件物品按自身 capacity 占据一个「严格矩形」：w * h == capacity
	  * 物品之间不可重叠、不可越界
	  * 填充比例按「占格数」计算（45%~95%），而不是按件数
	  * 因此：仓库容量 == 所有物品 capacity 之和 == 已占用格数
]]
function RoomClass:spawnWarehouse()
	local gw = math.max(2, math.floor(tonumber(self.tier.gridW) or 6))
	local gh = math.max(2, math.floor(tonumber(self.tier.gridH) or 4))
	self.gridW, self.gridH = gw, gh
	local totalCells = gw * gh

	local ratio = Util.randomRange(Config.Warehouse.FILL_MIN, Config.Warehouse.FILL_MAX)
	local targetCells = math.max(1, math.floor(totalCells * ratio + 0.5))

	self.items = {}
	self.startingPrice = 0
	self.totalBasePrice = 0
	self.totalValue = 0
	self.totalCapacity = 0

	local occupied = {}
	local function isFree(gx, gy, w, h)
		if gx < 0 or gy < 0 or gx + w > gw or gy + h > gh then return false end
		for y = gy, gy + h - 1 do
			local row = occupied[y]
			if row then
				for x = gx, gx + w - 1 do
					if row[x] then return false end
				end
			end
		end
		return true
	end

	local function mark(gx, gy, w, h)
		for y = gy, gy + h - 1 do
			occupied[y] = occupied[y] or {}
			for x = gx, gx + w - 1 do
				occupied[y][x] = true
			end
		end
	end

	local usedCells = 0
	local attempts = 0

	while usedCells < targetCells and attempts < 400 do
		attempts += 1
		local item = Item.createRandom(self.tierNumber, 0)
		local w, h = bestRectFor(item.capacity)

		-- 两种朝向都试，先试宽>高的
		local orientations = { { w, h }, { h, w } }
		local placed = false

		for _, orient in ipairs(orientations) do
			local pw, ph = orient[1], orient[2]
			if pw <= gw and ph <= gh and usedCells + pw * ph <= targetCells then
				for gy = 0, gh - ph do
					for gx = 0, gw - pw do
						if isFree(gx, gy, pw, ph) then
							mark(gx, gy, pw, ph)
							item.uid = nextItemUid()
							item.gx, item.gy = gx, gy
							item.gw, item.gh = pw, ph
							table.insert(self.items, item)

							self.startingPrice += item.startingPrice
							self.totalBasePrice += item.basePrice
							self.totalValue += item.finalPrice
							self.totalCapacity += item.capacity

							usedCells += pw * ph
							placed = true
							break
						end
					end
					if placed then break end
				end
			end
			if placed then break end
		end

		-- 放不下就换一件，不浪费这次尝试
	end

	-- 仓库整体起拍价下限，避免全是垃圾时变成 0
	self.startingPrice = math.max(Config.Economy.MIN_BID_AMOUNT, math.floor(self.startingPrice))
	self.highestBid = self.startingPrice

	-- 按品质降序，便于玩家判断"含金量"
	if Config.LotSpawn.SORT_BY_QUALITY then
		table.sort(self.items, function(a, b)
			return Quality.indexOf(a.quality) > Quality.indexOf(b.quality)
		end)
	end

	local qualityCount = {}
	for _, item in ipairs(self.items) do
		qualityCount[item.quality] = (qualityCount[item.quality] or 0) + 1
	end
	local parts = {}
	for _, name in ipairs(Quality.ORDER) do
		if qualityCount[name] then
			table.insert(parts, string.format("%s:%d", name, qualityCount[name]))
		end
	end

	print(string.format("BidBlox: Room [%s] grid %dx%d | %d/%d cells (%.0f%%) | %d items (%s) | start=%d base=%d",
		self.id, gw, gh, usedCells, totalCells, usedCells / totalCells * 100,
		#self.items, table.concat(parts, " "), self.startingPrice, self.totalBasePrice))
end

-- ===== 成员 =====

function RoomClass:isFull()
	return self.occupantCount >= Config.Rooms.MAX_PLAYERS_PER_ROOM
end

function RoomClass:hasPlayer(userId)
	return self.occupants[userId] == true
end

function RoomClass:getOccupantPlayers()
	local players = {}
	for userId in pairs(self.occupants) do
		local player = self.registry.getPlayer(userId)
		if player then table.insert(players, player) end
	end
	return players
end

function RoomClass:addPlayer(player)
	if self:hasPlayer(player.UserId) then return false, "AlreadyInRoom" end
	if self:isFull() then return false, "RoomFull" end
	if self.phase == AuctionRoom.Phases.Expired then return false, "RoomExpired" end

	local data = self.registry.getPlayerData(player)
	if data == nil then return false, "NoPlayerData" end

	if self.entryFee > 0 then
		local paid, payResult = data:spendCoins(self.entryFee, "RoomEntryFee")
		if not paid then return false, tostring(payResult) end
		-- B2：记下这笔房费，败局补偿最多退一次
		self.entryFeePaid[player.UserId] = true
		print(string.format("BidBlox: [%s] paid entry fee %d for [%s]", player.Name, self.entryFee, self.id))
	end

	self.occupants[player.UserId] = true
	self.occupantCount += 1

	print(string.format("BidBlox: [%s] entered [%s] (%d/%d)",
		player.Name, self.id, self.occupantCount, Config.Rooms.MAX_PLAYERS_PER_ROOM))
	return true
end

--[[ 离开房间：进行中的竞价取消、不扣款 ]]
function RoomClass:removePlayer(player, silent)
	if not self:hasPlayer(player.UserId) then return false end

	if self.phase == AuctionRoom.Phases.Bidding then
		self:abortBid("PlayerLeft")
	elseif self.phase == AuctionRoom.Phases.HaulSelection
		and self.winnerUserId == player.UserId
		and not self.haulSettling then
		local selection = self.haulSelection[player.UserId]
		if selection and not selection.committed then
			self.haulSettling = true
			local ok, err = pcall(function()
				self:autoCommitHaul("PlayerLeft")
			end)
			self.haulSettling = false
			if not ok then
				warn(string.format("BidBlox: [%s] auto-commit on leave failed - %s",
					self.id, tostring(err)))
			end
		end
	end

	self.occupants[player.UserId] = nil
	self.occupantCount = math.max(0, self.occupantCount - 1)
	self.haulSelection[player.UserId] = nil
	self.entryFeePaid[player.UserId] = nil

	-- 【释放预留】预留随人走：赢家离开时，上面可能是 autoCommit 成功（预留已由
	-- commitHaul 清掉），也可能压根没进清点；不管哪种，都不许把他的预留挂在房间上。
	if (self.reservedUserId or 0) == player.UserId then
		self:releaseReservation()
	end

	if not silent then
		print(string.format("BidBlox: [%s] left [%s]", player.Name, self.id))
	end
	self:broadcastState(true)
	return true
end

-- ===== 整仓竞价 =====

--[[ 开始对整仓竞价（由房内玩家触发）]]
function RoomClass:openBid(player)
	if not self:hasPlayer(player.UserId) then return false, "NotInRoom" end
	if self.phase == AuctionRoom.Phases.Expired then return false, "RoomExpired" end
	if self.phase == AuctionRoom.Phases.Bidding then return false, "BiddingInProgress" end
	if self.phase == AuctionRoom.Phases.HaulSelection then return false, "HaulInProgress" end
	if self.phase == AuctionRoom.Phases.Done then return false, "RoomSold" end
	if self.reopenAt and os.clock() < self.reopenAt then return false, "ReopenCooldown" end
	if #self.items == 0 then return false, "WarehouseEmpty" end

	local data = self.registry.getPlayerData(player)
	local luck = data and data:getLuck() or 0

	local now = os.clock()
	-- 【释放预留】开新一轮前兜底清空（正常路径 resetToWaiting 已释放，
	-- 这里只防"上一轮因异常提前 return 而漏清"）。
	self:releaseReservation()
	self.phase = AuctionRoom.Phases.Bidding
	self.startedAt = now
	self.endsAt = now + Config.Auction.BIDDING_DURATION
	self.extensionsUsed = 0
	self.bids = {}
	self.highestBid = self.startingPrice
	self.highestBidderUserId = 0
	self.highestBidderName = ""
	self.highestBidderKind = ""

	-- B1：NPC 用"仓库最终价值总额"(Σ finalPrice) 作为估价基准。
	-- 以前用 totalBasePrice，NPC 上限只按基础价算，玩家鉴宝赚到的差价被系统性压掉了。
	local warehouseProbe = {
		basePrice = math.max(1, self.totalValue),
		integrity = 100,
		capacity = self.totalCapacity,
		quality = "Common",
	}
	-- 每个 NPC 抽一个不重复的程序化模型（拍卖页 NpcCard 里的头像）
	NpcBidder.assignModels(self.npcs)

	for _, npc in ipairs(self.npcs) do
		-- 幸运值影响 NPC 在 105%~115% 区间内的取位（不突破硬上限）
		npc.luckDampen = 1 - (luck / 100) * 0.6
		npc:prepareForItem(warehouseProbe, now)
	end

	print(string.format("BidBlox: Warehouse bidding opened in [%s] by %s | start=%d ceilingBase=%d",
		self.id, player.Name, self.startingPrice, self.totalBasePrice))

	-- 开拍后把所有在房玩家切到竞价页（少了这一步客户端会停在仓库预览页）
	for _, occupant in ipairs(self:getOccupantPlayers()) do
		local occupantData = self.registry.getPlayerData(occupant)
		if occupantData then
			occupantData:setState(PlayerData.States.Auction)
			occupantData:setView(PlayerData.Views.Auction)
			self.registry.pushPlayerData(occupant)
		end
		Net.fireClient(occupant, "GameEvent", "AuctionStarted", {
			text = Loc.get("TOAST_STARTED"),
		})
	end

	self:broadcastState(true)
	self:startLoop()
	return true
end

--[[ 玩家对整仓出价 ]]
function RoomClass:placePlayerBid(player, amount)
	if not self:hasPlayer(player.UserId) then return false, "NotInRoom" end
	if self.phase ~= AuctionRoom.Phases.Bidding then return false, "NotBidding" end
	if not Util.isFiniteNumber(amount) or amount <= 0 then return false, "InvalidAmount" end
	if amount <= self.highestBid then return false, "NotHigher" end

	-- 最小加价：max(BID_INCREMENT, ceil(highest × 2%))，断掉「最后 1 秒 +1」狙击
	local minStep = math.max(Config.Economy.BID_INCREMENT or 1, math.ceil(self.highestBid * 0.02))
	if self.highestBid > 0 and amount < self.highestBid + minStep then
		return false, "IncrementTooLow", minStep
	end

	-- 余额校验：不能等到结算才发现付不起（会产生一次免费流拍）
	local data = self.registry.getPlayerData(self.registry.getPlayer(player.UserId) or player)
	if data ~= nil and data.coins < amount then
		return false, "NotEnoughCoins", data.coins
	end

	local record = Bid.new({
		roundId = self.roundId or 0,
		roomId = self.id,
		bidderUserId = player.UserId,
		bidderName = player.Name,
		bidderKind = "Player",
		amount = amount,
		source = Bid.Sources.Player,
		itemId = "warehouse",
	})
	if record == nil then return false, "RecordFailed" end

	self.highestBid = amount
	self.highestBidderUserId = player.UserId
	self.highestBidderName = player.Name
	self.highestBidderKind = "Player"
	table.insert(self.bids, record)

	self:maybeExtend()

	-- 玩家出手后 NPC 重新评估
	local now = os.clock()
	for _, npc in ipairs(self.npcs) do
		if not npc.gaveUp and npc:isWilling(self.highestBid) then
			npc:scheduleNextDecision(now, false)
		end
	end

	print(string.format("BidBlox: Warehouse bid - %s -> %d", player.Name, amount))
	self:broadcastState()
	return true, record
end

--[[ NPC 出价 ]]
function RoomClass:placeNpcBid(npc, amount)
	if self.phase ~= AuctionRoom.Phases.Bidding then return false end
	-- 最后一道防线：任何 NPC 出价都不得超过 basePrice*1.15（prepareForItem 里算出的 hardCap）
	if npc.hardCap and npc.hardCap > 0 and amount > npc.hardCap then
		warn(string.format("BidBlox: [%s] NPC %s bid %d exceeds hard cap %d, rejected",
			self.id, npc.name, amount, npc.hardCap))
		return false
	end

	local record = Bid.new({
		roundId = self.roundId or 0,
		roomId = self.id,
		bidderUserId = 0,
		bidderName = npc.name,
		bidderKind = "NPC",
		amount = amount,
		source = Bid.Sources.NPC,
		itemId = "warehouse",
	})
	if record == nil then return false end

	local previousLeaderKind = self.highestBidderKind
	local previousLeaderUserId = self.highestBidderUserId

	self.highestBid = amount
	self.highestBidderUserId = 0
	self.highestBidderName = npc.name
	self.highestBidderKind = "NPC"
	table.insert(self.bids, record)
	npc:markBid(amount, os.clock())

	self:maybeExtend()

	if previousLeaderKind == "Player" and previousLeaderUserId ~= 0 then
		local player = self.registry.getPlayer(previousLeaderUserId)
		if player then
			Net.fireClient(player, "GameEvent", "Outbid", {
				text = Loc.get("TOAST_OUTBID", { npc.name }),
				npcName = npc.name,
				amount = amount,
			})
		end
	end

	-- 出价流水：BidFeed 带上 npcName / personality（客户端只读名字也不会坏）
	local personalityId = (npc.personality and npc.personality.id)
		or (npc.archetype and npc.archetype.id)
		or "unknown"
	for _, occupant in ipairs(self:getOccupantPlayers()) do
		Net.fireClient(occupant, "BidFeed", {
			npcName = npc.name,
			name = npc.name,
			personality = personalityId,
			personalityLabel = (npc.personality and npc.personality.label) or personalityId,
			amount = amount,
			bidderKind = "NPC",
		})
	end

	print(string.format("BidBlox: Warehouse NPC bid - %s -> %d", npc.name, amount))
	return true
end

function RoomClass:maybeExtend()
	local now = os.clock()
	local remaining = self.endsAt - now
	if remaining > Config.Auction.EXTEND_ON_LATE_BID then return false end
	if self.extensionsUsed >= Config.Auction.MAX_EXTENSIONS then return false end
	self.extensionsUsed += 1
	self.endsAt = now + Config.Auction.EXTEND_BY
	return true
end

-- ===== 循环 =====

function RoomClass:startLoop()
	if self.ticking then return end
	self.ticking = true
	self.runToken += 1
	local token = self.runToken

	task.spawn(function()
		while self.ticking and token == self.runToken do
			local now = os.clock()

			if now >= self.expiresAt then
				self:expire()
				break
			end

			if self.phase == AuctionRoom.Phases.Bidding then
				self:tickBidding(now)
			elseif self.phase == AuctionRoom.Phases.HaulSelection then
				if now >= self.haulEndsAt then
					self:autoCommitHaul("Timeout")
				else
					self:broadcastState()
				end
			elseif self.phase == AuctionRoom.Phases.Waiting then
				self:broadcastState()
			end

			task.wait(Config.Auction.TICK)
		end
	end)
end

function RoomClass:stopLoop()
	self.ticking = false
	self.runToken += 1
end

function RoomClass:tickBidding(now)
	if now >= self.endsAt then
		self:resolveBid()
		return
	end

	local remaining = self.endsAt - now
	local urgent = remaining <= Config.Npc.URGENCY_WINDOW

	for _, npc in ipairs(self.npcs) do
		if not npc.gaveUp and now >= (npc.nextDecisionAt or 0) then
			local leadingSelf = (self.highestBidderKind == "NPC" and self.highestBidderName == npc.name)

			if leadingSelf then
				npc:scheduleNextDecision(now, urgent)
			elseif not npc:isWilling(self.highestBid) then
				npc:markGaveUp()
				print(string.format("BidBlox: [%s] NPC %s dropped out at %d (ceiling=%d)",
					self.id, npc.name, self.highestBid, npc.ceiling))
				for _, player in ipairs(self:getOccupantPlayers()) do
					Net.fireClient(player, "GameEvent", "NpcDroppedOut", { npcName = npc.name })
				end
			elseif npc:rollIntent() then
				if npc:rollHesitation() then
					-- 犹豫：这一轮不出价，延迟一个思考周期再决定
					npc:hesitate(now)
				else
					local amount = npc:nextBidAmount(self.highestBid)
					if amount then
						self:placeNpcBid(npc, amount)
					end
					npc:scheduleNextDecision(now, urgent)
				end
			else
				npc:scheduleNextDecision(now, urgent)
			end
		end
	end

	-- 全部 NPC 放弃且玩家领先 → 提前收锤
	-- 但要先"拍够"：价格已经被抬过一次，或本轮已经进行了 BIDDING_EARLY_SETTLE_MIN_SECONDS 秒
	if self:allNpcsGaveUp() and self.highestBidderKind == "Player" then
		local bidElapsed = now - (self.startedAt or now)
		local priceRaised = self.highestBid > self.startingPrice
		if remaining < (Config.Auction.BIDDING_DURATION - 2)
			and (priceRaised or bidElapsed >= BIDDING_EARLY_SETTLE_MIN_SECONDS) then
			self:resolveBid()
			return
		end
	end

	self:broadcastState()
end

function RoomClass:allNpcsGaveUp()
	if #self.npcs == 0 then return true end
	for _, npc in ipairs(self.npcs) do
		if not npc.gaveUp then return false end
	end
	return true
end

-- ===== 结算 =====

--[[
	竞价结束：判定赢家。
	  * 玩家赢 → 扣款并进入清点阶段（揭示仓库内容，让玩家自选保留）
	  * NPC 赢 / 无人出价 → 玩家一分钱不扣
]]
function RoomClass:resolveBid()
	if self.phase ~= AuctionRoom.Phases.Bidding then return nil end

	local isPlayerWin = (self.highestBidderKind == "Player" and self.highestBidderUserId ~= 0)
	local price = self.highestBid

	if isPlayerWin then
		local player = self.registry.getPlayer(self.highestBidderUserId)
		local data = player and self.registry.getPlayerData(player) or nil

		if player == nil or data == nil then
			-- 玩家跑了：取消，不扣款
			self:abortBid("PlayerGone")
			return nil
		end

		-- 这里不扣钱：钱在 commitHaul 里和发货一起扣，避免「扣了钱没拿到货」
		-- 但余额必须够，否则等于白送一仓
		if data.coins < price then
			print(string.format("BidBlox: [%s] warehouse payment unaffordable (%d < %d)", player.Name, data.coins, price))
			self:abortBid("PaymentFailed")
			return nil
		end
		self.pendingPayment = price
		self.paymentTaken = false

		-- 单点校验【预留在这里加】：中标即把 price 从"可花费余额"里圈走。
		-- 之后清点窗口内任何 spendCoins（卖/买升级/商城/交易/房费）都碰不到这笔钱，
		-- 所以 commitHaul 的扣款不会再出现"余额被花掉 → 赢了拿不到货"。
		-- 旧预留（理论上不会有）由 reserveFor 内部先释放，不叠加。
		self:reserveFor(player.UserId, price)

		self.phase = AuctionRoom.Phases.HaulSelection
		self.winnerUserId = player.UserId
		self.winnerData = data
		self.finalPrice = price
		self.haulEndsAt = os.clock() + Config.Auction.HAUL_DURATION

		-- 仓库内容进入待清点
		self.pendingHaul = {}
		for _, item in ipairs(self.items) do
			self.pendingHaul[item.uid] = item
		end

		self.haulSelection[player.UserId] = { kept = {}, committed = false }

		print(string.format("BidBlox: [%s] WON warehouse [%s] for %d (%d items, %d total space) - haul selection %ds",
			player.Name, self.id, price, #self.items, self.totalCapacity, Config.Auction.HAUL_DURATION))

		data:setState(PlayerData.States.Auction)
		data:setView(PlayerData.Views.HaulSelection)
		self.registry.pushPlayerData(player)

		Net.fireClient(player, "GameEvent", "WarehouseWon", {
			price = price,
			itemCount = #self.items,
			haulSeconds = Config.Auction.HAUL_DURATION,
		})

		self:broadcastState(true)
		return "PlayerWon"
	end

	-- NPC 赢或无人出价
	local reason = (self.highestBidderKind == "NPC") and "NpcWon" or "NoBidder"
	local result = {
		roomId = self.id,
		tier = self.tierNumber,
		reason = reason,
		highestBid = price,
		winnerKind = self.highestBidderKind,
		winnerName = self.highestBidderName,
		itemCount = #self.items,
		totalValue = self.totalValue,
		isLocalWinner = false,
		localCharged = 0,
		didBid = false,
		xpGained = 0,
	}

	self.phase = AuctionRoom.Phases.Done

	-- 【释放预留】NPC 赢 / 无人出价：本轮没有中标玩家，正常不会有预留；
	-- 这里兜一道，保证不会带着上一轮的残留进结算。
	self:releaseReservation()

	-- B2：败局补偿。房费在进房时（addPlayer → spendCoins "RoomEntryFee"）已按人扣过，
	-- 所以这里对每个在房玩家都给保底经验；房费按 40% 退，但每笔付费只退一次
	-- （房间跨多轮复用，addPlayer 只扣一次，不记账就会变成"留在房里反复输 = 无限退款"）。
	local entryFee = tonumber(self.entryFee) or 0
	local lossXp = math.max(0, math.floor(tonumber(Config.Economy.LOSS_XP) or 0))
	local lossFeeRefund = 0
	if entryFee > 0 then
		lossFeeRefund = math.max(0, math.floor(entryFee * (Config.Economy.LOSS_FEE_REFUND_RATIO or 0)))
	end

	for _, player in ipairs(self:getOccupantPlayers()) do
		local data = self.registry.getPlayerData(player)
		-- 该玩家是否真的出过价（Bid 记录的字段是 bidderUserId，不是 userId）
		local didLocalBid = false
		for _, bid in ipairs(self.bids) do
			if bid.bidderUserId == player.UserId then
				didLocalBid = true
				break
			end
		end
		local xpAwarded = 0

		if data then
			data.losses += 1
			data.stats.roundsPlayed += 1

			-- B2：输也保底给经验 —— 但必须真的出过价。
			-- 否则 Tier1（房费 0）可以进房一直不出价、反复输来白拿 XP。
			if didLocalBid and lossXp > 0 then
				data:addXp(lossXp)
				xpAwarded = lossXp
			end
			-- 房费补偿：同一笔房费只退一次（房间跨多轮复用，退一次就消费掉这个额度）
			local refund = 0
			if lossFeeRefund > 0 and self.entryFeePaid[player.UserId] then
				self.entryFeePaid[player.UserId] = nil
				local paidOk, added = data:addCoins(lossFeeRefund, "LossFeeRefund")
				if paidOk then
					refund = tonumber(added) or 0
				end
			end
			if xpAwarded > 0 or refund > 0 then
				print(string.format("BidBlox: [%s] loss compensation +%d xp%s",
					player.Name, xpAwarded,
					(refund > 0) and string.format(" +%d coins", refund) or ""))
			end

			data:setState(PlayerData.States.Result)
			data:setView(PlayerData.Views.Result)
			self.registry.pushPlayerData(player)
			if self.registry.saveProfile then
				self.registry.saveProfile(player, "WarehouseEnd")
			end
		end
		result.didBid = didLocalBid
		result.xpGained = xpAwarded
		Net.fireClient(player, "AuctionResult", result)
	end

	print(string.format("BidBlox: Warehouse [%s] settled - %s (winner=%s, price=%d, no charge to player)",
		self.id, reason, tostring(self.highestBidderName), price))

	self:broadcastState(true)

	-- 展示结束后回到待机
	local token = self.runToken
	task.delay(Config.Auction.RESULT_DURATION, function()
		if token ~= self.runToken or self.phase == AuctionRoom.Phases.Expired then return end
		if price > 0 and self.winnerUserId ~= 0 then
			self:closeAndReplace()
		else
			self:resetToWaiting()
		end
	end)
	return reason
end

--[[ 异常中断竞价：不结算、不扣款 ]]
function RoomClass:abortBid(reason)
	if self.phase ~= AuctionRoom.Phases.Bidding then return false end
	-- 【释放预留】竞价中断：本房间不再欠任何中标款
	self:releaseReservation()
	self.phase = AuctionRoom.Phases.Waiting
	self.highestBid = self.startingPrice
	self.highestBidderUserId = 0
	self.highestBidderName = ""
	self.highestBidderKind = ""
	self.bids = {}
	print(string.format("BidBlox: [%s] warehouse bidding aborted - %s (no charge)", self.id, tostring(reason)))
	self:broadcastState(true)
	return true
end

-- ===== 清点阶段 =====

--[[
	玩家提交要保留的物品。
	uids: { uid, ... }
	返回: ok, detail
]]
function RoomClass:commitHaul(player, uids)
	if player.UserId ~= self.winnerUserId then
		return false, "NotWinner"
	end
	if self.phase ~= AuctionRoom.Phases.HaulSelection then
		return false, "NotInHaulPhase"
	end

	local selection = self.haulSelection[player.UserId]
	if selection == nil or selection.committed then
		return false, "AlreadyCommitted"
	end

	local data = self.registry.getPlayerData(player)
	if data == nil then return false, "NoPlayerData" end

	if type(uids) ~= "table" then return false, "InvalidPayload" end

	-- 校验：每个 uid 必须在待清点仓库里，不能重复
	local chosen, seen = {}, {}
	local usedSlots = 0
	for _, uid in ipairs(uids) do
		if type(uid) ~= "string" then return false, "InvalidUid" end
		local item = self.pendingHaul[uid]
		if item == nil then return false, "ItemNotInHaul:" .. uid end
		if seen[uid] then return false, "DuplicateUid:" .. uid end
		seen[uid] = true
		usedSlots += item.capacity
		table.insert(chosen, item)
	end

	if usedSlots > data.inventory:getFreeSlots() then
		return false, string.format("NotEnoughSpace: need %d have %d", usedSlots, data.inventory:getFreeSlots())
	end

	-- 成本分摊：整仓只付一次钱，但物品栏需要单件成本才能算盈亏。
	-- 按保留物品的价值比重分摊成交价，使 sum(paidPrice) == finalPrice，
	-- 与结算页的 "profit = keptValue - finalPrice" 口径保持一致。
	local keptValueTotal = 0
	for _, item in ipairs(chosen) do
		keptValueTotal += item.finalPrice
	end

	-- 成本分摊：逐件 floor 会少几枚，余数补给最后一件，保证 Σ paidPrice == finalPrice
	local paidByUid = {}
	local allocated = 0
	for index, item in ipairs(chosen) do
		local share
		if index == #chosen then
			share = self.finalPrice - allocated
		elseif keptValueTotal > 0 then
			share = math.floor(self.finalPrice * item.finalPrice / keptValueTotal)
		else
			share = 0
		end
		share = math.max(0, share)
		paidByUid[item.uid] = share
		allocated += share
	end

	-- 先扣钱（钱货同一次写盘），再发货；扣款失败则整单放弃
	if self.pendingPayment and self.pendingPayment > 0 then
		local price = self.pendingPayment
		-- 顺序关键：【必须先释放预留，再扣款】。预留还挂着时 spendCoins 的
		-- 可用余额是 coins - reserved，等于要 coins >= 2*price 才能过，会把自己卡死。
		self:releaseReservation()
		local paid, payResult = data:spendCoins(price, "WarehouseWin")
		if not paid then
			print(string.format("BidBlox: [%s] commit payment failed - %s", player.Name, tostring(payResult)))
			-- 扣款失败：把预留放回去，交给 abandonHaul / 超时路径统一释放
			self:reserveFor(player.UserId, price)
			return false, "PaymentFailed"
		end
		print(string.format("BidBlox: [%s] paid %d on commit", player.Name, price))
		-- 全服唯一置位点：钱真的扣掉了才置 true，abandonHaul 靠它决定该不该退款
		self.paymentTaken = true
		self.pendingPayment = nil
	end

	-- 兜底：走到这里（无论有没有 pendingPayment）都不该再留着预留
	self:releaseReservation()

	-- 落地：保留的入栏，其余抛弃
	local keptCount, keptValue, discardedCount = 0, 0, 0
	for _, uid in ipairs(uids) do
		local item = self.pendingHaul[uid]
		if item then
			-- 逐件 pcall：发货抛错绝不能冒泡成 abandonHaul（退款+留货=复制）
			local ok, granted = pcall(function()
				return data:grantItem({
				itemId = item.id,
				name = item.name,
				quality = item.quality,
				basePrice = item.basePrice,
				finalPrice = item.finalPrice,
				integrity = item.integrity,
				capacity = item.capacity,
				paidPrice = paidByUid[item.uid] or 0,
				roundId = self.roundId or 0,
				source = "Warehouse",
				})
			end)
			-- #3：pcall 成功只代表没抛异常，grantItem 自己还会返回 false（例如容量满 / 重复 uid）。
			-- 只有真正入栏才计数，否则 keptValue / biggestWin / profit 会一起虚增。
			if ok and granted == true then
				keptCount += 1
				keptValue += item.finalPrice
			else
				warn(string.format("BidBlox: [%s] grantItem failed for %s (%s) - counted as lost",
					(player and player.Name) or "?", tostring(item.id), tostring(granted)))
			end
		end
	end

	for _, item in ipairs(self.items) do
		if not seen[item.uid] then
			discardedCount += 1
		end
	end

	selection.committed = true
	selection.kept = uids
	self.phase = AuctionRoom.Phases.Done

	-- 统计：本轮拍出价值 / 经验
	data.stats.roundsPlayed += 1
	data.wins += 1
	data.stats.totalPaid += self.finalPrice
	if keptValue > data.stats.biggestWin then
		data.stats.biggestWin = keptValue
	end
	if self.finalPrice > (data.stats.mostExpensiveAuction or 0) then
		data.stats.mostExpensiveAuction = self.finalPrice
	end

	local xpAmount = LevelManager.xpRewardForTier(self.tierNumber)
	local xpResult = data:addXp(xpAmount)

	self.lastHaulInfo = {
		keptCount = keptCount,
		discardedCount = discardedCount,
		keptValue = keptValue,
	}

	local result = {
		roomId = self.id,
		tier = self.tierNumber,
		reason = "Sold",
		highestBid = self.finalPrice,
		winnerKind = "Player",
		winnerName = player.Name,
		winnerUserId = player.UserId,
		itemCount = #self.items,
		keptCount = keptCount,
		discardedCount = discardedCount,
		keptValue = keptValue,
		totalValue = self.totalValue,
		isLocalWinner = true,
		localCharged = self.finalPrice,
		didBid = true,
		xpGained = xpAmount,
		leveledUp = xpResult.leveledUp,
		newLevel = xpResult.newLevel,
		profit = keptValue - self.finalPrice,
	}

	-- 先落库再推客户端：玩家在清点阶段掉线时，资产变更也不能丢
	if self.registry.saveProfile then self.registry.saveProfile(player, "HaulCommitted") end

	data:setState(PlayerData.States.Result)
	data:setView(PlayerData.Views.Result)
	self.registry.pushPlayerData(player)

	if self.registry.pushInventory then self.registry.pushInventory(player) end

	Net.fireClient(player, "AuctionResult", result)
	if xpResult.leveledUp then
		Net.fireClient(player, "GameEvent", "LevelUp", { level = xpResult.newLevel })
	end
	Net.fireClient(player, "GameEvent", "HaulCommitted", {
		kept = keptCount, discarded = discardedCount, value = keptValue,
	})

	print(string.format("BidBlox: [%s] haul committed - kept %d (value %d), discarded %d, paid %d, profit %d",
		player.Name, keptCount, keptValue, discardedCount, self.finalPrice, keptValue - self.finalPrice))

	self:broadcastState(true)

	local token = self.runToken
	task.delay(Config.Auction.RESULT_DURATION, function()
		if token ~= self.runToken or self.phase == AuctionRoom.Phases.Expired then return end
		self:closeAndReplace()
	end)
	return true, result
end

--[[
	超时自动清点：按"单位容量价值"从高到低贪心装入，装满为止。
	保证玩家不会因为掉线/超时一件都拿不到（除非仓库里全是塞不下的）。
]]
function RoomClass:autoCommitHaul(reason)
	local player = self.registry.getPlayer(self.winnerUserId)
	if player == nil then
		self:abandonHaul("WinnerOffline")
		return
	end
	local data = self.registry.getPlayerData(player)
	if data == nil then
		self:abandonHaul("NoPlayerData")
		return
	end

	local candidates = {}
	for _, item in ipairs(self.items) do
		table.insert(candidates, item)
	end
	-- 单位容量价值高的优先
	table.sort(candidates, function(a, b)
		return (a.finalPrice / math.max(1, a.capacity)) > (b.finalPrice / math.max(1, b.capacity))
	end)

	local picked, used = {}, 0
	local free = data.inventory:getFreeSlots()
	for _, item in ipairs(candidates) do
		if used + item.capacity <= free then
			used += item.capacity
			table.insert(picked, item.uid)
		end
	end

	print(string.format("BidBlox: [%s] auto haul (%s) - keeping %d/%d items",
		player.Name, tostring(reason), #picked, #self.items))

	if #picked == 0 then
		self:abandonHaul("NoSpace")
		return
	end

	local committed, commitResult = self:commitHaul(player, picked)
	if not committed then
		-- 自动清点失败时走退款，避免扣款后既没物品也没退款
		self:abandonHaul("AutoCommitFailed:" .. tostring(commitResult))
	end
end

--[[ 赢家彻底没来清点：整仓作废，退款（不该让玩家白扣钱） ]]
function RoomClass:abandonHaul(reason)
	-- 【释放预留】不论从哪条路进来（NoSpace / PaymentFailed / WinnerOffline / 超时），
	-- 这轮都作废了：预留必须先还回去，绝不能让 reservedCoins 留在玩家身上。
	self:releaseReservation()

	-- 只在「钱真的扣过」时才退款：NoSpace / PaymentFailed / WinnerOffline 这些路径
	-- 从未扣款（扣款在 commitHaul），无条件退款等于白送一仓并可无限循环
	if self.paymentTaken and self.finalPrice > 0 and self.winnerUserId ~= 0 then
		local player = self.registry.getPlayer(self.winnerUserId)
		local data = player and self.registry.getPlayerData(player) or self.winnerData
		if data then
			data:addCoins(self.finalPrice, "HaulAbandonedRefund")
			if player and self.registry.saveProfile then
				self.registry.saveProfile(player, "HaulRefund")
			end
			print(string.format("BidBlox: [%s] haul abandoned (%s) - refunded %d",
				tostring(player and player.Name or data.name), tostring(reason), self.finalPrice))
		end
	end
	self.paymentTaken = false
	self.phase = AuctionRoom.Phases.Done
	self.pendingHaul = {}
	self.pendingPayment = nil
	self:closeAndReplace()
end

--[[
	关闭一间已经卖出的仓库：把还在里面的人送回大厅，销毁房间并立刻补一间新的。
	这样"拍完的房间"就不会再被人进去重复拍卖。
]]
function RoomClass:closeAndReplace()
	-- 【释放预留】房间要销毁了：先把预留清干净再把人送走，
	-- 否则玩家会带着一笔"看不见的冻结"回到大厅（之后什么都买不了）。
	self:releaseReservation()

	local occupants = self:getOccupantPlayers()
	for _, player in ipairs(occupants) do
		self:removePlayer(player, true)
		if self.registry.releasePlayer then
			self.registry.releasePlayer(player, PlayerData.Views.Lobby)
		else
			local data = self.registry.getPlayerData(player)
			if data then
				data.roomId = nil
				data:setState(PlayerData.States.Lobby)
				data:setView(PlayerData.Views.Lobby)
				self.registry.pushPlayerData(player)
			end
		end
		Net.fireClient(player, "UpdateRoomState", nil)
	end

	local roomId = self.id

	-- 先标记为已结束，防止这一帧内还有人 join/openBid
	self.phase = AuctionRoom.Phases.Done

	if self.registry.onRoomExpired then
		self.registry.onRoomExpired(self)
	end
	if self.registry.removeRoom then
		self.registry.removeRoom(roomId)
	end
	if self.registry.ensureRooms then
		self.registry.ensureRooms()
	end
	if self.registry.pushRoomListToAll then
		self.registry.pushRoomListToAll()
	end

	print(string.format("BidBlox: Room [%s] closed after sale, replacement spawned", roomId))
end

function RoomClass:resetToWaiting()
	self.phase = AuctionRoom.Phases.Waiting
	self.highestBid = self.startingPrice
	self.highestBidderUserId = 0
	self.highestBidderName = ""
	self.highestBidderKind = ""
	self.bids = {}
	self.pendingHaul = {}
	self.winnerUserId = 0
	self.finalPrice = 0
	-- 【释放预留】原地重开：上一轮的任何预留都必须还清再开下一轮
	self:releaseReservation()
	self.pendingPayment = nil
	self.winnerData = nil
	self.reopenAt = os.clock() + Config.Rooms.REOPEN_DELAY

	for _, player in ipairs(self:getOccupantPlayers()) do
		local data = self.registry.getPlayerData(player)
		if data then
			data:setState(PlayerData.States.InRoom)
			data:setView(PlayerData.Views.RoomWaiting)
			self.registry.pushPlayerData(player)
		end
	end
	self:broadcastState(true)
end

-- ===== 房间超时 =====

function RoomClass:expire()
	if self.phase == AuctionRoom.Phases.Expired then return end
	print(string.format("BidBlox: Room [%s] closed", self.id))

	-- 竞价中：取消，不扣款
	if self.phase == AuctionRoom.Phases.Bidding then
		self:abortBid("RoomExpired")
	end
	-- 清点中：自动清点（尽量不让玩家亏）
	if self.phase == AuctionRoom.Phases.HaulSelection then
		self:autoCommitHaul("RoomExpired")
	end

	-- 【释放预留】房间超时：上面可能走了 autoCommit（成功则预留已清、失败则 abandonHaul
	-- 已释放），这里再兜一道 —— 超时是"玩家没有操作"的路径，最容易漏。
	self:releaseReservation()

	self.phase = AuctionRoom.Phases.Expired
	self:stopLoop()

	for _, player in ipairs(self:getOccupantPlayers()) do
		if self.registry.releasePlayer then
			self.registry.releasePlayer(player, PlayerData.Views.Rooms)
		else
			local data = self.registry.getPlayerData(player)
			if data then
				data:leaveRoom()
				self.registry.pushPlayerData(player)
			end
		end
		Net.fireClient(player, "GameEvent", "RoomExpired", {
			roomId = self.id, text = Loc.get("TOAST_ROOM_EXPIRED"),
		})
	end

	self.occupants = {}
	self.occupantCount = 0

	if self.registry.onRoomExpired then
		self.registry.onRoomExpired(self)
	end
end

-- ===== 快照 =====

--[[
	仓内物品快照。
	reveal = true 时给出完整信息（清点阶段 / 结算后）；
	否则只给"品质 + 占格"，隐藏名称与价值（竞价期间）。
]]
function RoomClass:getItemSnapshots(reveal)
	local list = {}
	for _, item in ipairs(self.items) do
		local snapshot = item:toClientSnapshot(reveal and "full" or "bidding")
		snapshot.uid = item.uid
		-- 网格占位（客户端据此画品质色边框）
		snapshot.gx = item.gx
		snapshot.gy = item.gy
		snapshot.gw = item.gw
		snapshot.gh = item.gh
		table.insert(list, snapshot)
	end
	return list
end

--[[ 品质构成直方图（竞价期间给玩家的唯一线索）]]
function RoomClass:getQualityBreakdown()
	local counts = {}
	local total = 0
	for _, item in ipairs(self.items) do
		counts[item.quality] = (counts[item.quality] or 0) + 1
		total += 1
	end
	local list = {}
	for index = #Quality.ORDER, 1, -1 do
		local name = Quality.ORDER[index]
		if counts[name] then
			table.insert(list, {
				quality = name,
				count = counts[name],
				percent = counts[name] / math.max(1, total),
			})
		end
	end
	return list
end

function RoomClass:getSnapshotFor(player)
	local now = os.clock()
	local reveal = (self.phase == AuctionRoom.Phases.HaulSelection)
		or (self.phase == AuctionRoom.Phases.Done)

	local selection = player and self.haulSelection[player.UserId] or nil

	return {
		roomId = self.id,
		roomName = self.name,
		tier = self.tierNumber,
		tierLabel = self.tierLabel,
		theme = self.theme,
		phase = self.phase,
		roundId = self.roundId or 0,

		timeLeft = math.max(0, math.floor(self.expiresAt - now)),
		timeLimit = self.timeLimit,

		occupantCount = self.occupantCount,
		entryFee = self.entryFee,

		npcs = (function()
			local out = {}
			for _, npc in ipairs(self.npcs) do table.insert(out, npc:toClientSnapshot()) end
			return out
		end)(),

		-- 仓库
		items = self:getItemSnapshots(reveal),
		itemCount = #self.items,
		gridW = self.gridW or 0,
		gridH = self.gridH or 0,
		gridCells = (self.gridW or 0) * (self.gridH or 0),
		qualityBreakdown = self:getQualityBreakdown(),
		totalCapacity = self.totalCapacity,
		startingPrice = self.startingPrice,

		-- 竞价
		highestBid = self.highestBid,
		highestBidderName = self.highestBidderName,
		highestBidderUserId = self.highestBidderUserId,
		highestBidderKind = self.highestBidderKind,
		isLocalPlayerHighest = (player ~= nil and self.highestBidderUserId == player.UserId),
		bidTimeLeft = (self.phase == AuctionRoom.Phases.Bidding) and math.max(0, self.endsAt - now) or 0,
		bidDuration = Config.Auction.BIDDING_DURATION,
		bidCount = #self.bids,

		-- 清点
		haulTimeLeft = (self.phase == AuctionRoom.Phases.HaulSelection) and math.max(0, self.haulEndsAt - now) or 0,
		isHaulWinner = (player ~= nil and self.winnerUserId == player.UserId),
		haulCommitted = selection and selection.committed or false,

		canOpenBid = (self.phase ~= AuctionRoom.Phases.Bidding
			and self.phase ~= AuctionRoom.Phases.HaulSelection
			and self.phase ~= AuctionRoom.Phases.Expired
			and self.phase ~= AuctionRoom.Phases.Done
			and (not self.reopenAt or now >= self.reopenAt)
			and self.occupantCount > 0),
		reopenWait = self.reopenAt and math.max(0, math.ceil(self.reopenAt - now)) or 0,

		lastHaul = self.lastHaulInfo,
	}
end

function RoomClass:getSummary()
	local now = os.clock()
	return {
		roomId = self.id,
		roomName = self.name,
		tier = self.tierNumber,
		tierLabel = self.tierLabel,
		theme = self.theme,
		phase = self.phase,
		occupantCount = self.occupantCount,
		maxPlayers = Config.Rooms.MAX_PLAYERS_PER_ROOM,
		isFull = self:isFull(),
		entryFee = self.entryFee,
		npcCount = #self.npcs,
		itemCount = #self.items,
		gridW = self.gridW or 0,
		gridH = self.gridH or 0,
		startingPrice = self.startingPrice,
		timeLeft = math.max(0, math.floor(self.expiresAt - now)),
		timeLimit = self.timeLimit,
		lastHaul = self.lastHaulInfo,
	}
end

-- 状态广播：默认走 0.1 秒合并窗口。
-- 一次出价会让 tick、NPC 决策、玩家出价多处同时触发广播，合并后同一帧只发一份完整快照。
-- 阶段切换（Bidding → HaulSelection → Done）必须传 immediate=true，否则结算那一帧会晚 100ms 才到客户端。
-- 注意：payload 形状完全没变（仍是 getSnapshotFor 的全量），所以客户端不需要改；真正的增量（RoomStatic/RoomDelta）留到下一轮。
local BROADCAST_COALESCE = 0.10

function RoomClass:broadcastState(immediate)
	local players = self:getOccupantPlayers()
	if immediate then
		self._broadcastPending = false
		self._broadcastEpoch = (self._broadcastEpoch or 0) + 1
		for _, player in ipairs(players) do
			Net.fireClient(player, "UpdateRoomState", self:getSnapshotFor(player))
		end
		return
	end

	if self._broadcastPending then return end
	self._broadcastPending = true
	local epoch = (self._broadcastEpoch or 0) + 1
	self._broadcastEpoch = epoch

	task.delay(BROADCAST_COALESCE, function()
		if not self._broadcastPending then return end
		if self._broadcastEpoch ~= epoch then return end
		self._broadcastPending = false
		if self.phase == AuctionRoom.Phases.Expired then return end
		for _, player in ipairs(self:getOccupantPlayers()) do
			Net.fireClient(player, "UpdateRoomState", self:getSnapshotFor(player))
		end
	end)
end

function RoomClass:destroy()
	self:stopLoop()
	-- 【释放预留】销毁前最后一件事：把预留还回去
	self:releaseReservation()
	self.phase = AuctionRoom.Phases.Expired
	NpcBidder.releaseSquad(self.npcs)
	self.occupants = {}
	self.occupantCount = 0
	self.items = {}
	self.pendingHaul = {}
	self.winnerData = nil
	self.haulSettling = false
end

return AuctionRoom
