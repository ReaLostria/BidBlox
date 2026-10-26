--[[
	Persistence
	服务端数据持久化层（DataStore）。

	设计要点：
	  * 保存内容：金币、物品栏、胜负统计、角色 / 技能等（由 PlayerData:toSaveData 决定）
	  * 自动保存：Config.Persistence.AUTOSAVE_INTERVAL（默认 180 秒）+ 随机抖动，
	    避免所有玩家在同一秒集中写盘。只有"数据变脏"的玩家才会真正写入。
	  * 关键节点立即保存：竞拍结算后（赢家必存）、玩家离开时
	  * 会话锁：同一玩家在别的服务器有活跃会话时拒绝覆盖，避免双服回档
	  * 重试：写失败按次数递增退避重试
	  * 离线兜底：DataStore 不可用（Studio API 关闭 / 临时故障）时，
	    允许以新档继续游戏，只在日志里告警，绝不让玩家卡在加载界面

	注意：本模块只负责"存取"，业务逻辑（金币怎么变）不在这里。
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local Persistence = {}

Persistence.store = nil
Persistence.available = false
-- userId -> { loaded, neverLoaded, dirty, lastSaveAt, saving, failures, loadedAt, sessionId,
--             heartbeatRunning, heartbeatToken }
Persistence.sessions = {}
Persistence.stats = { saves = 0, loads = 0, failures = 0, skipped = 0 }

--[[ 保存节流：同一玩家两次写盘的最小间隔，防止短时间重复写 ]]
Persistence.MIN_SAVE_INTERVAL = 5

-- 只告警一次的标记，避免 DataStore 不可用时刷屏
Persistence.warnedUnavailable = false

-- ===== 初始化 =====

function Persistence.init()
	if Config.Persistence.ENABLED ~= true then
		warn("BidBlox: Persistence is DISABLED in Config - data will not be saved")
		Persistence.available = false
		return false
	end

	local ok, storeOrError = pcall(function()
		return DataStoreService:GetDataStore(Config.Persistence.DATASTORE_NAME)
	end)

	if not ok then
		warn(string.format("BidBlox: Failed to get DataStore - %s", tostring(storeOrError)))
		Persistence.available = false
		return false
	end

	Persistence.store = storeOrError
	Persistence.available = true
	print(string.format("BidBlox: Persistence ready (store=%s, autosave=%ds+jitter, key=user/<id>)",
		Config.Persistence.DATASTORE_NAME, Config.Persistence.AUTOSAVE_INTERVAL))
	return true
end

local function sessionKey(userId)
	return "user/" .. tostring(userId)
end

--[[
	A2：会话 ID。
	每次 load 都生成一个全新的随机 ID，永远不继承存档里的 sessionId ——
	否则两个服务器会拿着同一个 ID，锁检查 lockId ~= myId 恒为假，等于没有锁。
]]
local function newSessionId()
	local ok, guid = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	if ok and type(guid) == "string" and guid ~= "" then
		return guid
	end
	-- 理论上走不到：GenerateGUID 不依赖网络。兜底保证 sessionId 非空且唯一
	return string.format("%d-%d-%d", os.time(), math.random(100000, 999999), math.random(100000, 999999))
end

--[[ 与 Config.SAVE_SCHEMA_VERSION 对比，决定是否需要迁移。当前只需要补齐默认值 ]]
local function migrate(data)
	if type(data) ~= "table" then
		return nil
	end
	local schema = tonumber(data.schemaVersion) or 0
	if schema < Config.SAVE_SCHEMA_VERSION then
		-- 预留：在此按版本号逐级迁移字段
		data.schemaVersion = Config.SAVE_SCHEMA_VERSION
	end
	return data
end

-- ===== 读取 =====

--[[
	读取玩家存档。
	返回: data(table?) , err(string?)
	失败且 ALLOW_OFFLINE_FALLBACK = true 时返回 nil, "Offline"，由上层开新档
	该账号在别的服务器还有活跃会话时返回 nil, "SessionLocked"（由上层决定踢人）
]]
function Persistence.load(player)
	if not Persistence.available then
		return nil, "Unavailable"
	end

	local userId = player.UserId
	local attempts = Config.Persistence.LOAD_RETRY_COUNT
	local delay = Config.Persistence.LOAD_RETRY_DELAY

	for attempt = 1, attempts do
		-- #2：原子取得会话租约 —— 读档与写锁必须在同一次 UpdateAsync 内完成。
		-- 旧写法是 GetAsync + advisory 检查：两个服务器可能同时通过检查，
		-- 于是同账号双开，后写的那个被拒写，玩家却已经在第二个会话里玩了（看起来像回档）。
		local leaseId = newSessionId()
		local lockedByOther = false
		local ok, result = pcall(function()
			return Persistence.store:UpdateAsync(sessionKey(userId), function(old)
				local existing = migrate(old)
				local lockUntil, lockId = 0, ""
				if type(existing) == "table" then
					lockUntil = tonumber(existing.sessionLockUntil) or 0
					lockId = tostring(existing.sessionId or "")
				end
				if lockUntil > os.time() and lockId ~= "" then
					lockedByOther = true
					return nil   -- 不写：把锁留给真正在玩的那个会话
				end
				local base = existing
				-- 全新账号：先写一条纯租约记录占住锁，第一次真存档会整条覆盖它
				if type(base) ~= "table" then base = { __leaseOnly = true } end
				base.sessionId = leaseId
				base.sessionLockUntil = os.time() + (Config.Persistence.SESSION_LOCK_TIMEOUT or 120)
				return base
			end)
		end)

		if ok then
			if lockedByOther then
				Persistence.stats.lockBlocked = (Persistence.stats.lockBlocked or 0) + 1
				return nil, "SessionLocked"
			end

			local data = migrate(result)
			-- 只有租约字段的记录 = 这个账号还没有真存档
			if type(data) == "table" and data.__leaseOnly then data = nil end

			Persistence.stats.loads += 1
			Persistence.sessions[userId] = {
				loaded = true,
				dirty = false,
				lastSaveAt = os.clock(),
				saving = false,
				failures = 0,
				loadedAt = os.clock(),
				-- #2：与刚写进 DataStore 的租约一致；全新随机 ID，绝不继承存档里的 sessionId
				sessionId = leaseId,
			}
			if data == nil then
				print(string.format("BidBlox: [%s] no save found - new profile", player.Name))
			else
				print(string.format("BidBlox: [%s] profile loaded", player.Name))
			end
			return data, nil
		end

		warn(string.format("BidBlox: Load attempt %d/%d failed for [%s] - %s",
			attempt, attempts, player.Name, tostring(result)))
		if attempt < attempts then
			task.wait(delay)
			delay *= 1.5
		end
	end

	Persistence.stats.failures += 1
	if Config.Persistence.ALLOW_OFFLINE_FALLBACK then
		warn(string.format("BidBlox: [%s] load failed - continuing with a fresh profile (WILL NOT SAVE correctly)", player.Name))
		-- A1：登记一个"从没读到过真档"的会话。save 入口会一律拒绝写盘，
		-- 避免用空档覆盖真实存档；上层行为不变（仍返回 nil, "Offline"）。
		Persistence.sessions[userId] = {
			loaded = false,
			neverLoaded = true,
			dirty = false,
			lastSaveAt = 0,
			saving = false,
			failures = 0,
			loadedAt = os.clock(),
			sessionId = newSessionId(),
		}
		return nil, "Offline"
	end
	return nil, "LoadFailed"
end

-- ===== 写入 =====

--[[
	保存单个玩家。
	payload: PlayerData:toSaveData() 的结果
	force: true 时忽略最小写盘间隔
	返回: ok(boolean), err(string?)
]]
function Persistence.save(player, payload, force)
	-- A1 网关：离线兜底建立的会话从来没读到过真档，任何写盘都可能用空档覆盖真档，
	-- 一律拒绝（上层把它当"静默失败"，数据保持 dirty，离开时由 closeSession 丢弃）。
	local entry = Persistence.sessions[player.UserId]
	if entry and entry.neverLoaded then
		Persistence.stats.skipped += 1
		return false, "NeverLoaded"
	end

	if not Persistence.available then
		-- 未发布的地点 / 未开启 Studio API 访问时必然走到这里。
		-- 只提醒一次，不刷屏：这是环境问题，不是代码问题。
		if not Persistence.warnedUnavailable then
			Persistence.warnedUnavailable = true
			warn("BidBlox: Persistence unavailable - progress will NOT be saved. "
				.. "Publish the place and/or enable Studio Access to API Services "
				.. "(Game Settings > Security) to test saving locally.")
		end
		return false, "Unavailable"
	end
	if type(payload) ~= "table" then
		return false, "InvalidPayload"
	end

	local userId = player.UserId
	local session = Persistence.sessions[userId]

	-- 节流：除非强制，否则 5 秒内不重复写
	if session and not force then
		if os.clock() - (session.lastSaveAt or 0) < Persistence.MIN_SAVE_INTERVAL then
			Persistence.stats.skipped += 1
			return false, "Throttled"
		end
	end
	if session and session.saving then
		return false, "AlreadySaving"
	end

	if session then
		session.saving = true
	end

	local record = Util.deepCopy(payload)
	record.schemaVersion = Config.SAVE_SCHEMA_VERSION
	record.savedAt = os.time()
	record.userId = userId
	record.name = player.Name

	local attempts = Config.Persistence.SAVE_RETRY_COUNT
	local delay = Config.Persistence.SAVE_RETRY_DELAY
	local lastError = nil

	for attempt = 1, attempts do
		local ok, err = pcall(function()
			-- 用 UpdateAsync 保证读-改-写原子性，便于后续加"交易记录"之类的合并逻辑
			return Persistence.store:UpdateAsync(sessionKey(userId), function(old)
				local existing = migrate(old)
				if existing ~= nil then
					-- 会话锁：别的服务器正在活跃写这个档，拒绝覆盖
					local lockUntil = tonumber(existing.sessionLockUntil) or 0
					local lockId = tostring(existing.sessionId or "")
					local myId = session and session.sessionId or ""
					if lockUntil > os.time() and lockId ~= "" and lockId ~= myId then
						error(string.format("session locked by another server until %d", lockUntil))
					end
				end
				-- 锁只由"活着的会话"维护：没有会话的写盘不能凭空造锁。
				-- （否则一条无 sessionId 的写会把账号锁 SESSION_LOCK_TIMEOUT 秒，
				--   下一次 load 直接 SessionLocked → 玩家被踢，明明没人占着。）
				if session and session.sessionId then
					record.sessionId = session.sessionId
					record.sessionLockUntil = os.time() + (Config.Persistence.SESSION_LOCK_TIMEOUT or 120)
				else
					record.sessionId = nil
					record.sessionLockUntil = 0
				end
				return record
			end)
		end)

		if ok then
			Persistence.stats.saves += 1
			if session then
				session.lastSaveAt = os.clock()
				session.dirty = false
				session.failures = 0
				session.saving = false
			end
			return true, nil
		end

		lastError = err
		warn(string.format("BidBlox: Save attempt %d/%d failed for [%s] - %s",
			attempt, attempts, player.Name, tostring(err)))
		if attempt < attempts then
			task.wait(delay)
			delay *= 2
		end
	end

	Persistence.stats.failures += 1
	if session then
		session.saving = false
		session.failures = (session.failures or 0) + 1
		-- 保存失败保持 dirty，等下一次 autosave 再试
		session.dirty = true
	end
	return false, tostring(lastError)
end

-- ===== 脏标记与自动保存 =====

function Persistence.markDirty(player)
	local session = Persistence.sessions[player.UserId]
	if session then
		session.dirty = true
	end
end

function Persistence.isDirty(player)
	local session = Persistence.sessions[player.UserId]
	return session ~= nil and session.dirty == true
end

function Persistence.hasSession(player)
	return Persistence.sessions[player.UserId] ~= nil
end

--[[
	自动保存循环。
	由 GameManager 提供 getSavePayload(player) 回调，避免循环 require。
]]
function Persistence.startAutosave(getSavePayload, isDirtyCheck)
	assert(type(getSavePayload) == "function", "Persistence.startAutosave requires a payload provider")

	task.spawn(function()
		while true do
			local interval = Config.Persistence.AUTOSAVE_INTERVAL
			local jitter = math.random(0, Config.Persistence.AUTOSAVE_JITTER or 0)
			task.wait(interval + jitter)

			local saved, attempted = 0, 0
			for _, player in ipairs(Players:GetPlayers()) do
				local session = Persistence.sessions[player.UserId]
				-- A1：离线兜底会话永远写不进去，别每轮都白试一次（也不会刷 "0/1" 的日志）
				if session ~= nil and not session.neverLoaded then
					-- 只写"有改动"的玩家：没变过就不用浪费一次写盘
					local dirty = isDirtyCheck and isDirtyCheck(player) or Persistence.isDirty(player)
					if dirty then
						attempted += 1
						local payload = getSavePayload(player)
						if payload then
							local ok = Persistence.save(player, payload, true)
							if ok then saved += 1 end
						end
					end
				end
			end

			if attempted > 0 then
				print(string.format("BidBlox: Autosave - %d/%d dirty profiles written (total saves=%d, failures=%d)",
					saved, attempted, Persistence.stats.saves, Persistence.stats.failures))
			end
		end
	end)

	print("BidBlox: Autosave loop started")
end

-- ===== 会话锁（A2）=====

--[[
	心跳：每 LOCK_HEARTBEAT 秒把 sessionLockUntil 推到 os.time() + SESSION_LOCK_TIMEOUT。
	- 只写锁字段，不碰任何业务字段（业务字段由 save 的 record 覆盖写）
	- 与 dirty 无关地跑：只要会话活着就得续锁，否则 TTL 一到别人就能接管
	- 玩家离开 / 会话被替换时由 stopLockHeartbeat 或循环里的身份比对停掉
]]
function Persistence.startLockHeartbeat(player, session)
	session = session or Persistence.sessions[player.UserId]
	if session == nil or session.neverLoaded or session.heartbeatRunning then
		return false
	end

	local userId = player.UserId
	local sessionId = session.sessionId
	session.heartbeatRunning = true
	-- token 让旧循环在下一次醒来时自己退出（会话被重建时不会出现两个心跳）
	session.heartbeatToken = (session.heartbeatToken or 0) + 1
	local token = session.heartbeatToken

	task.spawn(function()
		local warned = false
		while true do
			task.wait(Config.Persistence.LOCK_HEARTBEAT or 60)

			local current = Persistence.sessions[userId]
			if current == nil or current ~= session or current.heartbeatToken ~= token then
				break
			end
			if not Persistence.available or Persistence.store == nil then
				break
			end

			local ok, err = pcall(function()
				return Persistence.store:UpdateAsync(sessionKey(userId), function(old)
					local existing = migrate(old)
					-- 还没有首次存档：不凭空建档，等 save 自己写
					if existing == nil then
						return nil
					end
					-- 锁真的被别人拿走了（理论上不会发生）：停手，别覆盖别人的档
					local lockUntil = tonumber(existing.sessionLockUntil) or 0
					local lockId = tostring(existing.sessionId or "")
					if lockUntil > os.time() and lockId ~= "" and lockId ~= sessionId then
						error(string.format("session lock taken by another server until %d", lockUntil))
					end
					existing.sessionId = sessionId
					existing.sessionLockUntil = os.time() + (Config.Persistence.SESSION_LOCK_TIMEOUT or 120)
					return existing
				end)
			end)

			if ok then
				warned = false
			elseif not warned then
				-- 只 warn 一次，下一轮继续重试（网络抖动不该刷屏）
				warned = true
				warn(string.format("BidBlox: session lock heartbeat failed for [%s] - %s (keeps retrying)",
					tostring(player.Name), tostring(err)))
			end
		end

		if session.heartbeatToken == token then
			session.heartbeatRunning = false
		end
	end)

	return true
end

--[[ 停掉某个玩家的心跳（玩家离开 / 会话结束）]]
function Persistence.stopLockHeartbeat(userId)
	local session = Persistence.sessions[userId]
	if session then
		session.heartbeatToken = (session.heartbeatToken or 0) + 1
		session.heartbeatRunning = false
	end
end

--[[
	释放锁：把 sessionLockUntil 归零，让别人能立刻接管。
	失败只 warn 一次 —— TTL（SESSION_LOCK_TIMEOUT）到点会自动过期，不会永久锁死。
	只放"自己的"锁：若存档里的 sessionId 已经不是我（别的服务器接管了），绝不替别人解锁。
]]
function Persistence.releaseLock(player)
	if not Persistence.available or Persistence.store == nil then
		return false, "Unavailable"
	end

	local owner = Persistence.sessions[player.UserId]
	local myId = owner and owner.sessionId or nil

	local ok, err = pcall(function()
		return Persistence.store:UpdateAsync(sessionKey(player.UserId), function(old)
			local existing = migrate(old)
			if existing == nil then
				return nil   -- 没有档可放锁
			end
			local lockId = tostring(existing.sessionId or "")
			if myId ~= nil and lockId ~= "" and lockId ~= myId then
				return nil   -- 锁已经属于别的会话，不许我们改
			end
			existing.sessionLockUntil = 0
			return existing
		end)
	end)

	if not ok then
		warn(string.format("BidBlox: release session lock failed for [%s] - %s (TTL will expire it)",
			tostring(player.Name), tostring(err)))
		return false, tostring(err)
	end
	return true, nil
end

--[[ 玩家离开时的收尾保存 + 会话清理 ]]
function Persistence.closeSession(player, payload)
	local userId = player.UserId
	local session = Persistence.sessions[userId]

	-- 会话结束先停心跳，锁交给 releaseLock（成功存盘后）或 TTL 兜底
	Persistence.stopLockHeartbeat(userId)

	-- A1：离线兜底会话从来没有真档可写 —— 丢弃，不算错误
	if session and session.neverLoaded then
		print("BidBlox: offline session discarded (neverLoaded)")
		Persistence.sessions[userId] = nil
		return false, "NeverLoaded"
	end

	local ok, err = false, nil

	if Persistence.available and payload ~= nil then
		ok, err = Persistence.save(player, payload, true)

		-- A3：上一次写盘还没结束 —— 最多等 3 秒（每 0.1s 查一次），然后强制补存一次
		if not ok and err == "AlreadySaving" then
			local deadline = os.clock() + 3
			while session and session.saving and os.clock() < deadline do
				task.wait(0.1)
			end
			ok, err = Persistence.save(player, payload, true)
		end

		if ok then
			-- 最终存盘成功之后才放锁
			Persistence.releaseLock(player)
		elseif err ~= "Unavailable" and err ~= "Throttled" and err ~= "NoSession" then
			warn(string.format("BidBlox: Final save failed for [%s] - %s", player.Name, tostring(err)))
		end
	elseif Persistence.available and session and session.loaded then
		-- 异常路径：没有 payload 可写。至少把锁放掉，别让玩家重进时被锁 120 秒。
		Persistence.releaseLock(player)
	end

	Persistence.sessions[userId] = nil
	return ok, err
end

function Persistence.getStatus(player)
	local session = Persistence.sessions[player.UserId]
	return {
		available = Persistence.available,
		loaded = session ~= nil and session.loaded == true,
		dirty = session ~= nil and session.dirty == true,
		failures = session and session.failures or 0,
		lastSaveAt = session and session.lastSaveAt or 0,
		stats = Persistence.stats,
	}
end

return Persistence
