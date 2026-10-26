--[[
	PlayerData
	玩家数据类（V2）。

	新增：level / xp（等级与幸运值）、settings（音效/音乐音量）、
	     stats.mostExpensiveAuction / stats.totalAssets（排行榜用）。

	持久化约定：
	  * 任何改变存档的写操作都要 markDirty()
	  * toSaveData() ↔ loadSaveData() 必须无损往返
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local PlayerInventory = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerInventory"))
local LevelManager = require(BidBlox:WaitForChild("Modules"):WaitForChild("LevelManager"))

local PlayerData = {}
local PlayerDataClass = {}
PlayerDataClass.__index = PlayerDataClass
PlayerData.Class = PlayerDataClass

PlayerData.States = {
	Idle = "Idle", Lobby = "Lobby", InRoom = "InRoom", Auction = "Auction", Result = "Result",
}

-- 客户端视图（服务端权威决定显示哪个页面）
PlayerData.Views = {
	Lobby = "Lobby",       -- 主菜单枢纽
	Rooms = "Rooms",       -- 房间列表
	RoomWaiting = "RoomWaiting",
	Auction = "Auction",
	Result = "Result",
	HaulSelection = "HaulSelection",
	Inventory = "Inventory",
	Shop = "Shop",
	Settings = "Settings",
	Character = "Character",
}

-- 物品栏排序键（与客户端 InventoryPage 的 SORT 面板一一对应）
PlayerData.SortKeys = {
	Quality = "quality",
	Value = "value",
	Integrity = "integrity",
	Slots = "slots",
}

local sortKeySet = {}
for _, key in pairs(PlayerData.SortKeys) do
	sortKeySet[key] = true
end

-- 角色拥有制：默认只拥有 Config.Characters.DEFAULT_ID（Bacon Hair）
local characterIdSet = {}
for _, entry in ipairs(Config.Characters.LIST) do
	characterIdSet[entry.id] = true
end

local function defaultOwnedCharacters()
	return { [Config.Characters.DEFAULT_ID] = true }
end

--[[ 只接受 Config.Characters.LIST 里的 id；默认角色永远算已拥有 ]]
local function sanitizeOwnedCharacters(raw)
	local owned = defaultOwnedCharacters()
	if type(raw) ~= "table" then
		return owned
	end
	for id, flag in pairs(raw) do
		if flag == true and type(id) == "string" and characterIdSet[id] then
			owned[id] = true
		end
	end
	return owned
end

function PlayerData.new(player, userId)
	local self = setmetatable({}, PlayerDataClass)

	self.player = player
	self.userId = userId or (player and player.UserId) or 0
	self.name = (player and player.Name) or "Unknown"

	-- 经济
	self.coins = Config.Economy.STARTING_COINS
	self.totalSpent = 0
	self.totalEarned = Config.Economy.STARTING_COINS
	self.isNewProfile = true
	-- 中标预留（会话内瞬时状态）：不写存档、不进 toClientSnapshot。
	-- spendCoins 的可用余额 = coins - reservedCoins，用来单点堵住
	-- "中标后在清点窗口内把钱花掉 → commitHaul 扣款失败" 的洞。
	self.reservedCoins = 0

	-- 等级与幸运
	self.level = 1
	self.xp = 0

	-- 状态
	self.state = PlayerData.States.Idle
	self.roomId = nil
	self.view = PlayerData.Views.Lobby

	-- 物品栏（容量制）
	self.inventory = PlayerInventory.new(self.name, {
		maxSlots = Config.Inventory.BASE_SLOTS,
		upgradeLevel = 0,
	})

	-- 基础属性
	self.attributes = { reputation = 0 }
	self.characterId = Config.Characters.DEFAULT_ID
	-- 拥有制约定：购买只解锁（ownedCharacters[id] = true），绝不自动写 characterId
	self.ownedCharacters = defaultOwnedCharacters()
	self.character = nil
	self.skills = {}

	-- 安全
	self.trustScore = Config.Security.MAX_TRUST_SCORE
	self.violationCount = 0

	-- 出价
	self.lastBidAt = 0
	self.bidCooldownUntil = 0

	-- 统计（排行榜与成就用）
	self.wins = 0
	self.losses = 0
	self.passedRounds = 0
	self.stats = {
		roundsPlayed = 0,
		itemsWon = 0,
		totalPaid = 0,
		biggestWin = 0,
		mostExpensiveAuction = 0,  -- MostExpensive 排行榜
		totalAssets = Config.Economy.STARTING_COINS, -- TotalAssets 排行榜
	}

	-- 设置（跨会话持久化）
	self.settings = {
		sfxVolume = Config.Audio.SFX_VOLUME,
		musicVolume = Config.Audio.MUSIC_VOLUME,
		muted = false,
	}

	-- 物品栏排序偏好（跨会话持久化；默认品质降序）
	self.sortMode = { key = PlayerData.SortKeys.Quality, desc = true }

	-- 持久化标记
	self.dirty = false
	self.lastSavedAt = 0
	-- #1 写入代次：每次 markDirty +1。存档完成时只有"代次没变"才允许 markClean，
	-- 否则会抹掉写盘期间产生的新改动（旧 payload 落盘 + 清 dirty = 静默丢档）。
	self.revision = 0

	return self
end

function PlayerDataClass:markDirty()
	self.dirty = true
	self.revision = (self.revision or 0) + 1
	return true
end

function PlayerDataClass:markClean()
	self.dirty = false
	self.lastSavedAt = os.time()
	return true
end

function PlayerDataClass:isDirty()
	return self.dirty == true
end

function PlayerDataClass:setState(newState)
	if PlayerData.States[newState] == nil then
		warn(string.format("BidBlox: Invalid player state [%s]", tostring(newState)))
		return false
	end
	self.state = newState
	return true
end

function PlayerDataClass:setView(newView)
	if PlayerData.Views[newView] == nil then
		warn(string.format("BidBlox: Invalid player view [%s]", tostring(newView)))
		return false
	end
	self.view = newView
	return true
end

local function sanitizeAmount(amount)
	local value = tonumber(amount)
	if not Util.isFiniteNumber(value) then return nil end
	value = math.floor(value)
	if value <= 0 then return nil end
	return value
end
PlayerData.sanitizeAmount = sanitizeAmount

--[[
	重算总资产（= 金币 + 物品栏市值）。
	排行榜 TotalAssets 与升级判定都依赖它。
]]
function PlayerDataClass:recomputeTotalAssets()
	local inventoryValue = self.inventory:getStats().totalMarketValue
	self.stats.totalAssets = self.coins + inventoryValue
	return self.stats.totalAssets
end

function PlayerDataClass:addCoins(amount, reason)
	local value = sanitizeAmount(amount)
	if value == nil then
		warn(string.format("BidBlox: addCoins rejected invalid amount [%s]", tostring(amount)))
		return false, "InvalidAmount"
	end

	local cap = Config.Economy.MAX_COINS
	if self.coins + value > cap then
		value = cap - self.coins
	end
	self.coins += value
	self.totalEarned += value
	self:recomputeTotalAssets()
	self:markDirty()

	print(string.format("BidBlox: [%s] +%d coins (%s) -> %d", self.name, value, tostring(reason or "unspecified"), self.coins))
	return true, value
end

function PlayerDataClass:spendCoins(amount, reason)
	local value = sanitizeAmount(amount)
	if value == nil then
		warn(string.format("BidBlox: spendCoins rejected invalid amount [%s]", tostring(amount)))
		return false, "InvalidAmount"
	end
	-- 可用余额 = 金币 - 预留；预留是别人（AuctionRoom）圈住的中标款，不能花
	if self.coins < value then
		return false, "NotEnoughCoins"
	end
	if self.coins - (self.reservedCoins or 0) < value then
		-- 钱够但被中标款占住了：给上层一个可区分的理由，好提示「先结束拍卖」而不是「钱不够」
		return false, "CoinsReserved"
	end
	self.coins -= value
	self.totalSpent += value
	self:recomputeTotalAssets()
	self:markDirty()

	print(string.format("BidBlox: [%s] -%d coins (%s) -> %d", self.name, value, tostring(reason or "unspecified"), self.coins))
	return true, value
end

--[[
	预留 / 释放金币（会话内瞬时状态，都不 markDirty）。

	预留语义：reservedCoins 表示"这部分钱已经被某个进行中的交易圈住"。
	spendCoins 只认可用余额，所以预留期间任何花钱入口都会自动返回
	NotEnoughCoins，不需要每个 Remote 各写一遍阶段判断。

	返回值都是调整后的 reservedCoins 总值（便于调用方打日志）。
]]
function PlayerDataClass:reserveCoins(amount)
	local value = sanitizeAmount(amount)
	if value == nil then
		warn(string.format("BidBlox: reserveCoins rejected invalid amount [%s]", tostring(amount)))
		return self.reservedCoins or 0
	end
	self.reservedCoins = math.max(0, (self.reservedCoins or 0) + value)
	return self.reservedCoins
end

--[[ 释放预留（买入/放弃/超时/离开都要走这里，保证不残留）]]
function PlayerDataClass:releaseCoins(amount)
	local value = sanitizeAmount(amount)
	if value == nil then
		warn(string.format("BidBlox: releaseCoins rejected invalid amount [%s]", tostring(amount)))
		return self.reservedCoins or 0
	end
	self.reservedCoins = math.max(0, (self.reservedCoins or 0) - value)
	return self.reservedCoins
end

function PlayerDataClass:canAfford(amount)
	local value = sanitizeAmount(amount)
	if value == nil then return false end
	return self.coins >= value
end

function PlayerDataClass:isBidOnCooldown(now)
	return (now or os.clock()) < self.bidCooldownUntil
end

function PlayerDataClass:applyBidCooldown(duration)
	self.lastBidAt = os.clock()
	self.bidCooldownUntil = self.lastBidAt + (tonumber(duration) or Config.Security.BID_COOLDOWN)
	return self.bidCooldownUntil
end

function PlayerDataClass:penalizeTrust(amount)
	local value = tonumber(amount) or Config.Security.TRUST_PENALTY
	self.trustScore = math.max(Config.Security.MIN_TRUST_SCORE, self.trustScore - math.abs(value))
	self.violationCount += 1
	return self.trustScore
end

function PlayerDataClass:rewardTrust(amount)
	local value = tonumber(amount) or 1
	self.trustScore = math.min(Config.Security.MAX_TRUST_SCORE, self.trustScore + math.abs(value))
	return self.trustScore
end

-- ===== 等级与幸运 =====

function PlayerDataClass:getLuck()
	return LevelManager.luckPercent(self.level)
end

--[[ 加经验，自动处理升级。返回 LevelManager.addXp 的结果 ]]
function PlayerDataClass:addXp(amount)
	local result = LevelManager.addXp(self, amount)
	if result.gained > 0 then
		self:markDirty()
	end
	return result
end

function PlayerDataClass:getLevelProgress()
	return LevelManager.getProgress(self)
end

-- ===== 设置 =====

--[[ 更新音效设置（服务端校验范围）]]
function PlayerDataClass:updateSettings(patch)
	if type(patch) ~= "table" then
		return false, "InvalidPayload"
	end
	local changed = false

	if patch.sfxVolume ~= nil then
		local value = tonumber(patch.sfxVolume)
		if not Util.isFiniteNumber(value) then return false, "InvalidSfxVolume" end
		self.settings.sfxVolume = math.clamp(value, 0, 1)
		changed = true
	end
	if patch.musicVolume ~= nil then
		local value = tonumber(patch.musicVolume)
		if not Util.isFiniteNumber(value) then return false, "InvalidMusicVolume" end
		self.settings.musicVolume = math.clamp(value, 0, 1)
		changed = true
	end
	if patch.muted ~= nil then
		self.settings.muted = patch.muted == true
		changed = true
	end

	if changed then
		self:markDirty()
	end
	return changed, self.settings
end

-- ===== 物品栏排序偏好 =====

--[[
	更新排序模式（只做合法化，不做 UI 逻辑）。
	patch = { key = "quality"|"value"|"integrity"|"slots", desc = boolean }
	返回 changed(boolean), sortMode
	注意：调用方负责 markDirty / scheduleSave，这里不直接写库。
]]
function PlayerDataClass:updateSortMode(patch)
	if type(patch) ~= "table" then
		return false, "InvalidPayload"
	end

	local key = patch.key
	local desc = patch.desc

	if key ~= nil then
		if type(key) ~= "string" or not sortKeySet[key] then
			return false, "InvalidSortKey"
		end
	end
	if desc ~= nil and type(desc) ~= "boolean" then
		return false, "InvalidSortDirection"
	end

	local changed = false
	if key ~= nil and self.sortMode.key ~= key then
		self.sortMode.key = key
		changed = true
	end
	if desc ~= nil and self.sortMode.desc ~= desc then
		self.sortMode.desc = desc
		changed = true
	end

	return changed, self.sortMode
end

-- ===== 物品栏代理 =====

--[[
	把拍得的物品放进物品栏。
	容量不足时返回 false，由调用方决定退款。
]]
function PlayerDataClass:grantItem(payload)
	local ok, result = self.inventory:add(payload)
	if not ok then
		warn(string.format("BidBlox: [%s] grantItem failed - %s", self.name, tostring(result)))
		return false, result
	end

	self.stats.itemsWon += 1
	local value = result.finalPrice or 0
	if value > self.stats.biggestWin then
		self.stats.biggestWin = value
	end
	-- 成交价即"最贵拍出物品"的候选值
	if (result.paidPrice or 0) > self.stats.mostExpensiveAuction then
		self.stats.mostExpensiveAuction = result.paidPrice
	end

	self:recomputeTotalAssets()
	self.dirty = true
	return true, result
end

function PlayerDataClass:getInventory()
	return self.inventory
end

-- ===== 房间 =====

function PlayerDataClass:enterRoom(roomId)
	assert(type(roomId) == "string", "roomId must be a string")
	self.roomId = roomId
	self:setState(PlayerData.States.InRoom)
	self:setView(PlayerData.Views.RoomWaiting)
	return true
end

function PlayerDataClass:leaveRoom()
	self.roomId = nil
	self:setState(PlayerData.States.Lobby)
	self:setView(PlayerData.Views.Rooms)
	return true
end

function PlayerDataClass:attachSkill(skillInstance)
	assert(skillInstance ~= nil, "skillInstance is required")
	table.insert(self.skills, skillInstance)
	return skillInstance
end

function PlayerDataClass:attachCharacter(characterInstance)
	self.character = characterInstance
	return characterInstance
end

-- ===== 序列化 =====

function PlayerDataClass:toClientSnapshot()
	local progress = self:getLevelProgress()
	return {
		userId = self.userId,
		name = self.name,
		coins = self.coins,
		state = self.state,
		view = self.view,
		roomId = self.roomId,
		trustScore = self.trustScore,

		-- 等级 / 幸运
		level = progress.level,
		xp = progress.xp,
		xpNeeded = progress.xpNeeded,
		xpPercent = progress.percent,
		luck = progress.luck,

		-- 角色
		characterId = self.characterId,
		ownedCharacters = Util.deepCopy(self.ownedCharacters),

		-- 统计
		wins = self.wins,
		losses = self.losses,
		stats = Util.deepCopy(self.stats),

		-- 设置
		settings = Util.deepCopy(self.settings),

		-- 物品栏排序偏好（客户端按它初始化 SORT 面板）
		sortMode = { key = self.sortMode.key, desc = self.sortMode.desc },

		-- 物品栏
		inventory = self.inventory:toClientSnapshot(),

		persistence = { dirty = self.dirty, lastSavedAt = self.lastSavedAt },
	}
end

--[[ 兑换码是否已领取过（一次性）]]
function PlayerDataClass:hasRedeemedCode(code)
	local list = self.redeemedCodes
	return type(list) == "table" and list[code] == true
end

--[[ 记录兑换码已领取 ]]
function PlayerDataClass:markCodeRedeemed(code)
	self.redeemedCodes = self.redeemedCodes or {}
	self.redeemedCodes[code] = true
	self:markDirty()
end

function PlayerDataClass:toSaveData()
	self:recomputeTotalAssets()
	return {
		coins = self.coins,
		totalSpent = self.totalSpent,
		totalEarned = self.totalEarned,
		level = self.level,
		xp = self.xp,
		characterId = self.characterId,
		ownedCharacters = Util.deepCopy(self.ownedCharacters),
		attributes = Util.deepCopy(self.attributes),
		wins = self.wins,
		losses = self.losses,
		passedRounds = self.passedRounds,
		stats = Util.deepCopy(self.stats),
		settings = Util.deepCopy(self.settings),
		sortMode = { key = self.sortMode.key, desc = self.sortMode.desc },
		inventory = self.inventory:toSaveData(),
		redeemedCodes = Util.deepCopy(self.redeemedCodes or {}),
	}
end

function PlayerDataClass:loadSaveData(data)
	if type(data) ~= "table" then
		warn("BidBlox: loadSaveData expects a table")
		return false
	end

	if Util.isFiniteNumber(data.coins) then
		self.coins = math.clamp(math.floor(data.coins), 0, Config.Economy.MAX_COINS)
	end
	if Util.isFiniteNumber(data.totalSpent) then self.totalSpent = math.floor(data.totalSpent) end
	if Util.isFiniteNumber(data.totalEarned) then self.totalEarned = math.floor(data.totalEarned) end
	if Util.isFiniteNumber(data.level) then self.level = math.max(1, math.floor(data.level)) end
	if Util.isFiniteNumber(data.xp) then self.xp = math.max(0, math.floor(data.xp)) end
	self.ownedCharacters = sanitizeOwnedCharacters(data.ownedCharacters)
	if type(data.characterId) == "string" and characterIdSet[data.characterId] then
		self.characterId = data.characterId
	end
	-- 拥有制：存档里的已装备角色必须仍然被拥有，否则回退默认角色
	if not self.ownedCharacters[self.characterId] then
		self.characterId = Config.Characters.DEFAULT_ID
	end
	if type(data.attributes) == "table" then self.attributes = Util.deepCopy(data.attributes) end
	if Util.isFiniteNumber(data.wins) then self.wins = math.floor(data.wins) end
	if Util.isFiniteNumber(data.losses) then self.losses = math.floor(data.losses) end
	if Util.isFiniteNumber(data.passedRounds) then self.passedRounds = math.floor(data.passedRounds) end
	if type(data.stats) == "table" then
		for key, value in pairs(data.stats) do
			if Util.isFiniteNumber(value) then self.stats[key] = math.floor(value) end
		end
	end
	if type(data.settings) == "table" then
		local settings = data.settings
		if Util.isFiniteNumber(settings.sfxVolume) then
			self.settings.sfxVolume = math.clamp(settings.sfxVolume, 0, 1)
		end
		if Util.isFiniteNumber(settings.musicVolume) then
			self.settings.musicVolume = math.clamp(settings.musicVolume, 0, 1)
		end
		if settings.muted ~= nil then self.settings.muted = settings.muted == true end
	end
	-- 排序偏好：非法值回退默认（品质降序），不因为脏存档把 UI 卡死
	if type(data.sortMode) == "table" then
		local key = data.sortMode.key
		if type(key) == "string" and sortKeySet[key] then
			self.sortMode.key = key
		end
		if type(data.sortMode.desc) == "boolean" then
			self.sortMode.desc = data.sortMode.desc
		end
	end
	-- 兑换码一次性记录：防止同一码反复领取
	if type(data.redeemedCodes) == "table" then
		self.redeemedCodes = {}
		for code, redeemed in pairs(data.redeemedCodes or {}) do
		if redeemed ~= true then continue end
			if type(code) == "string" and #code <= 64 then
				self.redeemedCodes[code] = true
			end
		end
	end
	if type(data.inventory) == "table" then
		local restored = self.inventory:loadSaveData(data.inventory)
		print(string.format("BidBlox: [%s] inventory restored - %d items, %d slots",
			self.name, restored, self.inventory.maxSlots))
	end

	self:recomputeTotalAssets()
	self.isNewProfile = false
	self.dirty = false
	return true
end

return PlayerData
