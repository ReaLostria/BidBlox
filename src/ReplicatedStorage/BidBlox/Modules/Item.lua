--[[
	Item
	拍品/物品类（V2 重构）。

	相对 V1 的变化：
	  * 新增 quality（7 级品质）替代原来的 rarity
	  * 新增 capacity：占用物品栏的格子数（按现实体积设定）
	  * 新增 integrity：完整度 1%~100%，影响最终价值
	  * 最终价格公式：finalPrice = basePrice * (integrity / 100)
	  * 新增 image：图标资源；暂无素材时 UI 用品质色 + 首字母占位

	竞拍期间对玩家隐藏的物品信息（提示词 9）由 toClientSnapshot 的 mode 控制。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))

local Item = {}
local ItemClass = {}
ItemClass.__index = ItemClass
Item.Class = ItemClass

-- 兼容旧调用：Item.Rarity 指向品质常量
Item.Rarity = Quality

--[[
	构造函数
	definition: { id, name, quality, basePrice, capacity, image, description }
]]
function Item.new(definition)
	local self = setmetatable({}, ItemClass)
	local def = type(definition) == "table" and definition or {}

	self.id = def.id or "unknown_item"
	self.name = def.name or "Unknown Item"
	-- B3：脏数据兜底 —— 品质既不在 Quality.ORDER 里、也不是 "Waste" 时回落 Common（防手工改档）
	local rawQuality = def.quality
	if type(rawQuality) ~= "string" or (rawQuality ~= Quality.Waste and not Quality.isValid(rawQuality)) then
		rawQuality = Quality.Common
	end
	self.quality = rawQuality
	self.basePrice = Util.isFiniteNumber(def.basePrice) and math.max(1, math.floor(def.basePrice)) or 100
	self.capacity = Util.isFiniteNumber(def.capacity) and math.max(1, math.floor(def.capacity)) or 1
	self.image = def.image or ""
	self.description = def.description or ""

	-- 每件实例的随机状态（由 rollStats 填写）
	self.integrity = Config.Integrity.DEFAULT
	self.finalPrice = self.basePrice
	self.startingPrice = 0
	self.rollId = 0

	return self
end

--[[
	掷出完整度并计算最终价格。
	luckPercent: 玩家幸运值（0~50），越高越容易掷到高完整度
	返回 finalPrice
]]
function ItemClass:rollStats(luckPercent)
	local luck = math.clamp(tonumber(luckPercent) or 0, 0, Config.Levels.MAX_LUCK)
	local minI = Config.Integrity.MIN
	local maxI = Config.Integrity.MAX

	-- 用两次随机取较大值模拟"幸运偏向"：幸运越高，偏向越强
	local first = math.random(minI, maxI)
	local second = math.random(minI, maxI)
	local bias = luck / 100

	local raw = first
	if math.random() < bias then
		raw = math.max(first, second)
	end
	-- 再叠一点向上的推力，避免幸运完全没感觉
	raw = math.floor(raw + (maxI - raw) * bias * 0.35)
	raw = math.clamp(raw, minI, maxI)

	self.integrity = raw
	self.finalPrice = math.max(1, math.floor(self.basePrice * (raw / 100)))

	-- 起拍价：按最终价格的固定比例，保证永远能起步
	self.startingPrice = math.max(
		Config.Economy.MIN_BID_AMOUNT,
		math.floor(self.finalPrice * 0.35)
	)

	self.rollId += 1
	return self.finalPrice
end

--[[
	NPC 看到的价格上限（提示词 3g）：
	不超过【基础价格】的 105% ~ 115%，而不是当前最高出价。
	返回该 NPC 的单场上限
]]
function ItemClass:getNpcCeiling()
	local ratio = Util.randomRange(Config.Npc.MAX_PRICE_RATIO_MIN, Config.Npc.MAX_PRICE_RATIO_MAX)
	return math.max(1, math.floor(self.basePrice * ratio))
end

--[[
	下发客户端的快照。
	mode:
	  "bidding"  —— 竞拍中：隐藏名称、基础价、完整度与总价值（提示词 9）
	  "revealed" —— 竞拍成功后揭示完整度
	  "full"     —— 物品栏 / 详情展示
]]
function ItemClass:toClientSnapshot(mode)
	local base = {
		id = self.id,
		quality = self.quality,
		qualityLabel = Quality.label(self.quality),
		qualityColor = Quality.color(self.quality):ToHex(),
		capacity = self.capacity,
		image = (function()
			local broken = (tonumber(self.integrity) or 100) < 30
			if broken then
				local CA = _G.__BidBloxConfigAssets
				if CA then
					local worn = CA.itemImage(self.id .. "__worn")
					if worn and worn ~= "" then return worn end
				end
			end
			return self.image
		end)(),
		initial = Quality.initial(self.name),
		integrity = self.integrity,
		startingPrice = self.startingPrice,
	}

	if mode == "bidding" then
		-- 竞拍中暴露：品质、占格、起拍价、完整度
		-- （完整度是产品明确要求可在格子弹窗里查看的，用于判断值不值得拍）
		-- 仍然隐藏：名称、基础价、最终价值、描述
		base.name = nil
		base.basePrice = nil
		base.finalPrice = nil
		base.description = nil
		base.startingPrice = nil
		return base
	end

	base.name = self.name
	base.description = self.description
	base.basePrice = self.basePrice
	base.finalPrice = self.finalPrice
	return base
end

--[[ 该物品是否带某个标签（保留扩展位）]]
function ItemClass:hasTag(tag)
	return false
end

--[[ 物品效果钩子（占位）]]
function ItemClass:applyEffect(playerData)
	warn(string.format("BidBlox: TODO - Implement applyEffect for item [%s]", self.id))
	return false
end

--[[
	物品注册表（数据驱动扩展点）。
	新增物品：往 Catalog 追加一条即可。
	basePrice / capacity 依据提示词第 15 节；Epic/Legendary 已按第 16 节下调。
]]
Item.Catalog = {
	-- ===== Waste（垃圾）=====
	{ id = "broken_chair",  name = "Broken Chair",  quality = Quality.Waste, basePrice = 50,  capacity = 3, description = "One leg short of useful." },
	{ id = "rusted_spoon",  name = "Rusted Spoon",  quality = Quality.Waste, basePrice = 30,  capacity = 1, description = "Bent, flaking, and somehow still shiny." },
	{ id = "cracked_mug",   name = "Cracked Mug",   quality = Quality.Waste, basePrice = 40,  capacity = 1, description = "Holds about half a coffee." },
	{ id = "dented_can",    name = "Dented Can",    quality = Quality.Waste, basePrice = 25,  capacity = 1, description = "The label is gone. So is the contents." },
	{ id = "torn_sock",     name = "Torn Sock",     quality = Quality.Waste, basePrice = 20,  capacity = 1, description = "A single sock. No match to be found." },

	-- ===== Common（普通）=====
	{ id = "wooden_crate",  name = "Wooden Crate",  quality = Quality.Common, basePrice = 200, capacity = 5, description = "Sturdy, plain, and surprisingly heavy." },
	{ id = "glass_bottle",  name = "Glass Bottle",  quality = Quality.Common, basePrice = 150, capacity = 1, description = "A little cloudy, no cracks." },
	{ id = "paper_scroll",  name = "Paper Scroll",  quality = Quality.Common, basePrice = 180, capacity = 1, description = "Flattened and rolled tight." },
	{ id = "iron_nail_box", name = "Iron Nail Box", quality = Quality.Common, basePrice = 250, capacity = 2, description = "Full of nails, half of them straight." },
	{ id = "cotton_shirt",  name = "Cotton Shirt",  quality = Quality.Common, basePrice = 300, capacity = 2, description = "Folded neatly. Slightly yellowed." },

	-- ===== Uncommon（不常见）=====
	{ id = "silver_ring",   name = "Silver Ring",   quality = Quality.Uncommon, basePrice = 800,  capacity = 1, description = "Simple band, no hallmark." },
	{ id = "leather_boots", name = "Leather Boots", quality = Quality.Uncommon, basePrice = 1000, capacity = 3, description = "Broken in by someone else." },
	{ id = "bronze_shield", name = "Bronze Shield", quality = Quality.Uncommon, basePrice = 1200, capacity = 4, description = "Dented in one corner, still solid." },
	{ id = "herbal_potion", name = "Herbal Potion", quality = Quality.Uncommon, basePrice = 900,  capacity = 1, description = "Smells like a garden and a mistake." },
	{ id = "copper_lamp",   name = "Copper Lamp",   quality = Quality.Uncommon, basePrice = 1100, capacity = 2, description = "Still works, mostly." },

	-- ===== Rare（稀有）=====
	{ id = "golden_compass",  name = "Golden Compass",  quality = Quality.Rare, basePrice = 3500, capacity = 2, description = "Points somewhere. Not always north." },
	{ id = "enchanted_dagger",name = "Enchanted Dagger", quality = Quality.Rare, basePrice = 4000, capacity = 2, description = "Hums faintly when held." },
	{ id = "crystal_orb",     name = "Crystal Orb",     quality = Quality.Rare, basePrice = 5000, capacity = 3, description = "Shows the room, slightly delayed." },
	{ id = "ancient_map",     name = "Ancient Map",     quality = Quality.Rare, basePrice = 4500, capacity = 2, description = "Coastlines that no longer exist." },
	{ id = "ruby_necklace",   name = "Ruby Necklace",   quality = Quality.Rare, basePrice = 6000, capacity = 1, description = "Small enough for a pocket, loud enough for a room." },

	-- ===== Epic（史诗，已下调 15~20%）=====
	{ id = "dragon_scale_armor", name = "Dragon Scale Armor", quality = Quality.Epic, basePrice = 10400, capacity = 5, description = "Overlapping scales, still warm." },
	{ id = "phoenix_feather",    name = "Phoenix Feather",    quality = Quality.Epic, basePrice = 12450, capacity = 1, description = "Never burns, never cools." },
	{ id = "shadow_cloak",       name = "Shadow Cloak",       quality = Quality.Epic, basePrice = 13900, capacity = 4, description = "Heavier than it looks in daylight." },
	{ id = "thunder_hammer",     name = "Thunder Hammer",     quality = Quality.Epic, basePrice = 15200, capacity = 6, description = "Leaves a ringing in your teeth." },
	{ id = "arcane_grimoire",    name = "Arcane Grimoire",    quality = Quality.Epic, basePrice = 16000, capacity = 3, description = "The pages turn themselves." },

	-- ===== Legendary（传奇，已下调 18~25%）=====
	{ id = "crown_of_kings",     name = "Crown of Kings",     quality = Quality.Legendary, basePrice = 42900, capacity = 4, description = "Too heavy for a king, perfect for a collector." },
	{ id = "excalibur",          name = "Excalibur",          quality = Quality.Legendary, basePrice = 52500, capacity = 6, description = "Refuses to be appraised." },
	{ id = "eternal_flame",      name = "Eternal Flame",      quality = Quality.Legendary, basePrice = 65400, capacity = 2, description = "Needs no fuel and gives no warmth." },
	{ id = "timekeepers_watch",  name = "Timekeeper's Watch",  quality = Quality.Legendary, basePrice = 68400, capacity = 1, description = "Runs backwards on Thursdays." },
	{ id = "soulbound_amulet",   name = "Soulbound Amulet",   quality = Quality.Legendary, basePrice = 75000, capacity = 1, description = "Belongs to whoever is holding it. Insists on it." },
}

--[[ 按品质筛选注册表 ]]
function Item.poolForQuality(quality)
	local pool = {}
	for _, def in ipairs(Item.Catalog) do
		if def.quality == quality then
			table.insert(pool, def)
		end
	end
	return pool
end

function Item.fromCatalog(itemId)
	for _, def in ipairs(Item.Catalog) do
		if def.id == itemId then
			-- ===== 图片资产接入 =====
-- 图标由 Python 生成后上传，ID 表在 ConfigAssets 里统一维护。
do
	local okAssets, ConfigAssets = pcall(function()
		return require(ReplicatedStorage:WaitForChild("BidBlox"):WaitForChild("ConfigAssets"))
	end)
	if okAssets and ConfigAssets then
		for _, entry in ipairs(Item.Catalog) do
			local imageId = ConfigAssets.itemImage(entry.id)
			if imageId then
				entry.image = imageId
			end
		end
	end
end


return Item.new(def)
		end
	end
	return nil
end

--[[
	按房间档位与玩家幸运值生成一件完整物品实例（品质 + 完整度 + 价格已掷好）。
	这是竞拍房刷物品的主入口。
]]
function Item.createRandom(roomTier, luckPercent)
	local quality = Quality.roll(roomTier or 1, luckPercent)
	local pool = Item.poolForQuality(quality)

	-- 极低概率的品质可能池子为空（例如某档抽到 Legendary 但没配该品质物品）
	if #pool == 0 then
		quality = Quality.Common
		pool = Item.poolForQuality(quality)
	end
	if #pool == 0 then
		pool = Item.Catalog
	end

	local def = pool[math.random(1, #pool)]
	local item = Item.new(def)
	item:rollStats(luckPercent)
	return item
end

--[[ 兼容旧调用名 ]]
function Item.randomForTier(tier)
	return Item.createRandom(tier or 1, 0)
end

--[[ 图片资产注入：必须在本模块加载时执行。
     Item.createRandom 直接使用 Item.Catalog 里的定义，不走 fromCatalog，
     所以注入若只发生在 fromCatalog 内，随机生成的物品会拿到空 image。 ]]
do
	local okAssets, ConfigAssets = pcall(function()
		return require(game:GetService("ReplicatedStorage"):WaitForChild("BidBlox"):WaitForChild("ConfigAssets"))
	end)
	if okAssets and ConfigAssets and ConfigAssets.itemImage then
		for _, entry in ipairs(Item.Catalog) do
			if entry.image == nil or entry.image == "" then
				local imageId = ConfigAssets.itemImage(entry.id)
				if imageId then
					entry.image = imageId
				end
			end
		end
	end
end

-- 供 toClientSnapshot 判断破损图标用（避免每次 require）
pcall(function()
	_G.__BidBloxConfigAssets = require(script.Parent.Parent:WaitForChild("ConfigAssets"))
end)

return Item
