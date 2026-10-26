--[[
	Quality
	6 级可 roll 品质（V2；B3 起 Mythic 退出 ORDER，只保留颜色/权重条目做预留）。

	层级（低 → 高）：Waste < Common < Uncommon < Rare < Epic < Legendary
	（Mythic 仍在 Config.Quality.COLORS / WEIGHT 里，但不参与掉落，也不在 ORDER 里）
	颜色取自 Config.Quality.COLORS（提示词指定 Hex）。

	职责：
	  * 按房间档位掷品质（Config.Quality.DROP_TABLE）
	  * 提供颜色 / 顺序 / 权重查询
	  * 生成"占位图标"用的字母（提示词 17：暂无素材时用首字母 + 品质色）
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local Quality = {}

Quality.ORDER = Config.Quality.ORDER
Quality.COLORS = Config.Quality.COLORS
Quality.WEIGHT = Config.Quality.WEIGHT

-- 名称 -> 序号（1 最低）
local indexByName = {}
for index, name in ipairs(Quality.ORDER) do
	indexByName[name] = index
end

Quality.Waste = "Waste"
Quality.Common = "Common"
Quality.Uncommon = "Uncommon"
Quality.Rare = "Rare"
Quality.Epic = "Epic"
Quality.Legendary = "Legendary"
Quality.Mythic = "Mythic"

--[[ 名称 -> 序号；未知返回 1 ]]
function Quality.indexOf(quality)
	return indexByName[quality] or 1
end

function Quality.isValid(quality)
	return indexByName[quality] ~= nil
end

--[[ 品质颜色；未知回退到 Common 白 ]]
function Quality.color(quality)
	return Quality.COLORS[quality] or Quality.COLORS.Common
end

--[[ 该品质的权重（数值越高越稀有，用于派生计算）]]
function Quality.weight(quality)
	return Quality.WEIGHT[quality] or 1
end

--[[ 大写名称（UI 展示用）]]
function Quality.label(quality)
	return string.upper(tostring(quality or "Common"))
end

--[[ 占位图标用的首字母（无真实素材时用）]]
function Quality.initial(name)
	local text = tostring(name or "?")
	return string.upper(string.sub(text, 1, 1))
end

--[[
	按房间档位掷品质。
	roomTier: 1 / 2 / 3
	luckPercent: 玩家幸运值百分比（0~50），会轻微把结果往高品质推
	返回品质名
]]
function Quality.roll(roomTier, luckPercent)
	local table_ = Config.Quality.DROP_TABLE[roomTier] or Config.Quality.DROP_TABLE[1]
	local luck = math.clamp(tonumber(luckPercent) or 0, 0, Config.Levels.MAX_LUCK)

	-- 幸运修正：按品质序号加权，高序号获得更多额外权重
	-- 例如 Luck 20% 时，Rare 以上权重整体上浮，Waste 权重下调
	local total = 0
	local weighted = {}
	for _, name in ipairs(Quality.ORDER) do
		local baseWeight = math.max(0, tonumber(table_[name]) or 0)
		if baseWeight > 0 then
			local index = indexByName[name]
			-- 序号越高，受幸运加成越大：1 + luck% * (index-1) / (总级数-1) * 0.5
			-- B3：分母不再写死 6。ORDER 去掉 Mythic 后只剩 6 项，写死 6 会让
			-- 最高档的幸运上限从 ×1 掉到 ×0.83（幸运被系统性削弱）。
			local span = math.max(1, #Quality.ORDER - 1)
			local bonus = 1 + (luck / 100) * ((index - 1) / span) * 0.5
			-- 低品质（Waste）受幸运负面影响
			if name == "Waste" then
				bonus = 1 - (luck / 100) * 0.35
			end
			local weight = baseWeight * math.max(0.05, bonus)
			weighted[name] = weight
			total += weight
		end
	end

	if total <= 0 then
		return Quality.Common
	end

	local roll = math.random() * total
	local accumulated = 0
	for _, name in ipairs(Quality.ORDER) do
		local weight = weighted[name]
		if weight then
			accumulated += weight
			if roll <= accumulated then
				return name
			end
		end
	end

	-- 浮点兜底：返回最后一个有权重的品质
	for index = #Quality.ORDER, 1, -1 do
		local name = Quality.ORDER[index]
		if weighted[name] then return name end
	end
	return Quality.Common
end

--[[ 掉率表（只读，UI 展示概率用）]]
function Quality.getDropTable(roomTier)
	return Config.Quality.DROP_TABLE[roomTier] or Config.Quality.DROP_TABLE[1]
end

return Quality
