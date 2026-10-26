--[[
	LeaderboardManager
	服务器排行榜（Roblox 原生 Leaderstats，提示词 14）。

	创建：player.Leaderstats（名称必须严格为 "leaderstats"）下三个 IntValue：
	  Level         玩家等级
	  MostExpensive 历史最贵拍出物品的成交价
	  TotalAssets   金币 + 物品栏市值

	数据完全由服务端写入，客户端无法篡改；Roblox 自动渲染排行榜 UI。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
-- 测试账号名单在 ServerStorage，客户端看不到
local ServerConfig = require(game:GetService("ServerStorage"):WaitForChild("BidBlox"):WaitForChild("ServerConfig"))

local LeaderboardManager = {}

LeaderboardManager.getPlayerData = nil

function LeaderboardManager.init(getPlayerData)
	assert(type(getPlayerData) == "function", "LeaderboardManager.init requires a data provider")
	LeaderboardManager.getPlayerData = getPlayerData
	return true
end

--[[ 给玩家建立 Leaderstats（若已存在则复用）]]
function LeaderboardManager.create(player)
	-- 测试账号不进排行榜：直接不创建 leaderstats
	if ServerConfig.Testing.HIDE_FROM_LEADERBOARD and ServerConfig.isTestAccount(player.UserId) then
		return nil
	end

	local existing = player:FindFirstChild("leaderstats")
	if existing then
		return existing
	end

	local folder = Instance.new("Folder")
	-- 名称大小写敏感：必须是 "leaderstats"
	folder.Name = "leaderstats"
	folder.Parent = player

	-- 创建顺序决定默认排序：Level 放第一个
	local level = Instance.new("IntValue")
	level.Name = "Level"
	level.Value = 1
	level.Parent = folder

	local mostExpensive = Instance.new("IntValue")
	mostExpensive.Name = "MostExpensive"
	mostExpensive.Value = 0
	mostExpensive.Parent = folder

	local totalAssets = Instance.new("IntValue")
	totalAssets.Name = "TotalAssets"
	totalAssets.Value = Config.Economy.STARTING_COINS
	totalAssets.Parent = folder

	return folder
end

--[[
	把玩家数据同步到 Leaderstats。
	任何可能改变等级 / 最贵成交 / 总资产的操作后都应调用。
]]
function LeaderboardManager.update(player, data)
	if data == nil then
		data = LeaderboardManager.getPlayerData and LeaderboardManager.getPlayerData(player) or nil
	end
	if data == nil then return false end

	local folder = player:FindFirstChild("leaderstats")
	if folder == nil then
		folder = LeaderboardManager.create(player)
	end
	if folder == nil then
		return false
	end

	local level = folder:FindFirstChild("Level")
	if level then
		level.Value = math.max(1, math.floor(data.level or 1))
	end

	local mostExpensive = folder:FindFirstChild("MostExpensive")
	if mostExpensive then
		local value = tonumber(data.stats and data.stats.mostExpensiveAuction) or 0
		mostExpensive.Value = math.max(0, math.floor(value))
	end

	local totalAssets = folder:FindFirstChild("TotalAssets")
	if totalAssets then
		-- 总资产 = 金币 + 物品栏市值
		local inventoryValue = 0
		if data.inventory then
			inventoryValue = data.inventory:getStats().totalMarketValue
		end
		totalAssets.Value = math.max(0, math.floor((data.coins or 0) + inventoryValue))
	end

	return true
end

--[[
	取排行榜前 N 名。
	数据完全来自服务端权威 profile，客户端无法伪造。
	单机时只会返回自己（仍然照常显示，方便验证）。
]]
function LeaderboardManager.getTop(count)
	count = math.max(1, math.floor(tonumber(count) or 5))

	local Players = game:GetService("Players")
	local entries = {}

	for _, player in ipairs(Players:GetPlayers()) do
		local data = LeaderboardManager.getPlayerData and LeaderboardManager.getPlayerData(player) or nil
		local excluded = ServerConfig.Testing.HIDE_FROM_LEADERBOARD and ServerConfig.isTestAccount(player.UserId)
		if data ~= nil and not excluded then
			local inventoryValue = 0
			if data.inventory then
				inventoryValue = data.inventory:getStats().totalMarketValue
			end
			table.insert(entries, {
				userId = player.UserId,
				name = player.Name,
				level = math.max(1, math.floor(data.level or 1)),
				coins = math.floor(data.coins or 0),
				totalAssets = math.floor((data.coins or 0) + inventoryValue),
				mostExpensive = math.floor(tonumber(data.stats and data.stats.mostExpensiveAuction) or 0),
				wins = math.floor(tonumber(data.wins) or 0),
			})
		end
	end

	table.sort(entries, function(a, b)
		if a.totalAssets == b.totalAssets then
			return a.mostExpensive > b.mostExpensive
		end
		return a.totalAssets > b.totalAssets
	end)

	local top = {}
	for index = 1, math.min(count, #entries) do
		local entry = entries[index]
		entry.rank = index
		table.insert(top, entry)
	end
	return top
end

function LeaderboardManager.remove(player)
	local folder = player:FindFirstChild("leaderstats")
	if folder then
		folder:Destroy()
	end
end

return LeaderboardManager
