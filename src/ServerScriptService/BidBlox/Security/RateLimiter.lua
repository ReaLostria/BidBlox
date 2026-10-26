--[[
	RateLimiter
	服务端频率限制器（按玩家 + 按通道）。
	通道（bucket）各自独立计数，例如：
	  SubmitBid        最短间隔 0.15s / 窗口 8 次
	  RequestStartAuction / JoinRoom / LeaveRoom  最短间隔 0.4s

	设计要点：状态用 {bucket, shard} 复合键存储，玩家离开时必须清理。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("BidBlox"):WaitForChild("Config"))

local RateLimiter = {}

--[[ 每个通道的限额；未登记的通道会使用默认值 ]]
RateLimiter.BUCKETS = {
	SubmitBid = { minInterval = Config.Security.BID_MIN_INTERVAL, burstLimit = Config.Security.BID_BURST_LIMIT, window = Config.Security.BID_BURST_WINDOW },
	RequestStartAuction = { minInterval = 1.0, burstLimit = 3, window = 4.0 },
	JoinRoom = { minInterval = Config.Security.ROOM_ACTION_INTERVAL, burstLimit = 6, window = 3.0 },
	LeaveRoom = { minInterval = Config.Security.ROOM_ACTION_INTERVAL, burstLimit = 6, window = 3.0 },
	SellItem = { minInterval = Config.Security.INVENTORY_ACTION_INTERVAL, burstLimit = 5, window = 3.0 },
	SellItems = { minInterval = 0.5, burstLimit = 3, window = 3.0 },
	ViewSelf = { minInterval = 0.1, burstLimit = 20, window = 2.0 },
	SelectLot = { minInterval = Config.Security.ROOM_ACTION_INTERVAL, burstLimit = 6, window = 3.0 },
	BuyUpgrade = { minInterval = 0.6, burstLimit = 4, window = 3.0 },
	UpdateSettings = { minInterval = 0.2, burstLimit = 12, window = 3.0 },
	RedeemCode = { minInterval = 1.0, burstLimit = 3, window = 5.0 },
	CommitHaul = { minInterval = 0.5, burstLimit = 6, window = 3.0 },
	-- 批 3：锁定/排序偏好（都是点击型操作，允许连点几次但要有上限）
	LockItem = { minInterval = 0.12, burstLimit = 20, window = 3.0 },
	SetSortMode = { minInterval = 0.3, burstLimit = 6, window = 3.0 },
	-- 只读快照：RemoteFunction 也要限流，否则可以无限拉全量数据
	RequestSnapshot = { minInterval = 0.1, burstLimit = 15, window = 2.0 },
}
RateLimiter.DEFAULT_BUCKET = { minInterval = 0.2, burstLimit = 10, window = 2.0 }

-- 复合键 -> { timestamps, head, count, lastRequestAt, cooldownUntil, totalRequests, totalRejected }
RateLimiter.states = {}

local function stateKey(userId, bucket)
	return string.format("%d\0%s", userId, bucket)
end

local function createState()
	return {
		timestamps = {},
		head = 1,
		count = 0,
		lastRequestAt = 0,
		cooldownUntil = 0,
		totalRequests = 0,
		totalRejected = 0,
	}
end

local function resolveUserId(playerOrId)
	if typeof(playerOrId) == "Instance" then
		return playerOrId.UserId
	end
	return tonumber(playerOrId)
end

function RateLimiter.getState(playerOrId, bucket)
	local userId = resolveUserId(playerOrId)
	assert(userId ~= nil, "RateLimiter.getState requires a Player or userId")
	local key = stateKey(userId, bucket or "default")
	local state = RateLimiter.states[key]
	if state == nil then
		state = createState()
		RateLimiter.states[key] = state
	end
	return state
end

--[[ 玩家离开时清理全部通道，避免内存随玩家数增长 ]]
function RateLimiter.clearState(playerOrId)
	local userId = resolveUserId(playerOrId)
	if userId == nil then return end
	local prefix = string.format("%d\0", userId)
	for key in pairs(RateLimiter.states) do
		if string.sub(key, 1, #prefix) == prefix then
			RateLimiter.states[key] = nil
		end
	end
end

--[[
	检查一次请求是否放行。
	返回: allowed(boolean), reason(string?)
]]
function RateLimiter.check(playerOrId, bucket)
	local bucketName = bucket or "default"
	local limits = RateLimiter.BUCKETS[bucketName] or RateLimiter.DEFAULT_BUCKET
	local state = RateLimiter.getState(playerOrId, bucketName)
	local now = os.clock()
	state.totalRequests += 1

	-- 1) 业务冷却（显式写入的，例如出价成功后）
	if now < state.cooldownUntil then
		state.totalRejected += 1
		return false, "OnCooldown"
	end

	-- 2) 最短间隔
	if now - state.lastRequestAt < limits.minInterval then
		state.totalRejected += 1
		return false, "TooFast"
	end

	-- 3) 移动窗口突发检测
	while state.head <= state.count do
		local oldest = state.timestamps[state.head]
		if oldest ~= nil and now - oldest <= limits.window then
			break
		end
		state.timestamps[state.head] = nil
		state.head += 1
	end

	local activeCount = state.count - state.head + 1
	if activeCount >= limits.burstLimit then
		state.totalRejected += 1
		return false, "BurstLimit"
	end

	-- 4) 记录本次
	state.count += 1
	state.timestamps[state.count] = now
	state.lastRequestAt = now
	return true, nil
end

function RateLimiter.setCooldown(playerOrId, duration, bucket)
	local state = RateLimiter.getState(playerOrId, bucket or "SubmitBid")
	state.cooldownUntil = os.clock() + (tonumber(duration) or Config.Security.BID_COOLDOWN)
	return state.cooldownUntil
end

function RateLimiter.getCooldownRemaining(playerOrId, bucket)
	local state = RateLimiter.getState(playerOrId, bucket or "SubmitBid")
	return math.max(0, state.cooldownUntil - os.clock())
end

function RateLimiter.getStats(playerOrId, bucket)
	local state = RateLimiter.getState(playerOrId, bucket or "SubmitBid")
	return {
		totalRequests = state.totalRequests,
		totalRejected = state.totalRejected,
		windowCount = math.max(0, state.count - state.head + 1),
		cooldownRemaining = RateLimiter.getCooldownRemaining(playerOrId, bucket),
	}
end

return RateLimiter
