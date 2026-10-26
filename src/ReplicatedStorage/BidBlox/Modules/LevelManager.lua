--[[
	LevelManager
	玩家等级与幸运值（V2）。

	成长曲线（提示词 13）：
	  XP_needed = floor(100 * 1.5^(currentLevel - 1))
	  Lv1→2 需 100，Lv2→3 需 150，Lv3→4 需 225 …… 与提示词表格一致。

	幸运值：
	  Luck = level * 2（每级 +2%），上限 Config.Levels.MAX_LUCK（默认 50%）
	  影响：物品完整度偏向更高 / 特价概率略升 / NPC 竞争略降

	本模块只做纯计算，不持有玩家状态（状态在 PlayerData.level / PlayerData.xp）。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local LevelManager = {}

--[[ 从 level 升到 level+1 需要的 XP ]]
function LevelManager.xpForLevel(level)
	local current = math.max(1, math.floor(tonumber(level) or 1))
	local base = Config.Levels.XP_BASE or 100
	local growth = Config.Levels.XP_GROWTH or 1.5
	return math.floor(base * (growth ^ (current - 1)))
end

--[[ 幸运值百分比（整数，0~MAX_LUCK）]]
function LevelManager.luckPercent(level)
	local current = math.max(1, math.floor(tonumber(level) or 1))
	local raw = current * (Config.Levels.LUCK_PER_LEVEL or 2)
	return math.clamp(math.floor(raw), 0, Config.Levels.MAX_LUCK or 50)
end

--[[
	给玩家加 XP，自动处理连续升级。
	playerData: PlayerData 实例（需要 level / xp 字段）
	返回: { leveledUp, oldLevel, newLevel, gained }
]]
function LevelManager.addXp(playerData, amount)
	assert(playerData ~= nil, "LevelManager.addXp requires playerData")

	local gained = math.max(0, math.floor(tonumber(amount) or 0))
	if gained == 0 then
		return { leveledUp = false, oldLevel = playerData.level, newLevel = playerData.level, gained = 0 }
	end

	local oldLevel = playerData.level or 1
	playerData.xp = (playerData.xp or 0) + gained

	local levelsGained = 0
	while true do
		local needed = LevelManager.xpForLevel(playerData.level)
		if playerData.xp < needed then
			break
		end
		playerData.xp -= needed
		playerData.level += 1
		levelsGained += 1
		if playerData.level >= (Config.Levels.MAX_DISPLAY_LEVEL or 999) then
			break
		end
	end

	if levelsGained > 0 then
		print(string.format("BidBlox: [%s] level up %d -> %d (+%d XP)",
			tostring(playerData.name), oldLevel, playerData.level, gained))
	end

	return {
		leveledUp = levelsGained > 0,
		levelsGained = levelsGained,
		oldLevel = oldLevel,
		newLevel = playerData.level,
		gained = gained,
	}
end

--[[
	升级进度快照（下发客户端渲染等级条）
]]
function LevelManager.getProgress(playerData)
	local level = math.max(1, math.floor(tonumber(playerData and playerData.level) or 1))
	local xp = math.max(0, math.floor(tonumber(playerData and playerData.xp) or 0))
	local needed = LevelManager.xpForLevel(level)
	return {
		level = level,
		xp = xp,
		xpNeeded = needed,
		percent = needed > 0 and math.clamp(xp / needed, 0, 1) or 0,
		luck = LevelManager.luckPercent(level),
	}
end

--[[ 某档房间成功拍出物品时给的 XP ]]
function LevelManager.xpRewardForTier(tier)
	local rewards = Config.Levels.XP_REWARD or {}
	return rewards[tier] or 0
end

return LevelManager
