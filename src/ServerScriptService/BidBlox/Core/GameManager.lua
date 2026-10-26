--[[
	GameManager
	玩家数据归属中心（服务端权威）。

	存档流程：
	  PlayerAdded → loadProfile（DataStore 读取 + 重试）→ 应用到 PlayerData → 同步客户端
	  数据变脏 → Persistence.markDirty
	  Autosave 循环 → 只写脏档
	  竞拍结算 / 卖物品 / 玩家离开 → 立即写（force）

	没有"全局阶段"：每个玩家的界面由他自己的 view 决定。
	玩家不主动进房，就永远停在大厅，永远不会参与结算。
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local PlayerData = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerData"))
local PlayerCharacter = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerCharacter"))
local Skill = require(BidBlox:WaitForChild("Modules"):WaitForChild("Skill"))
local Persistence = require(script.Parent:WaitForChild("Persistence"))
-- 测试账号这类不想被客户端看到的配置放在 ServerStorage（客户端无副本）
local ServerConfig = require(game:GetService("ServerStorage"):WaitForChild("BidBlox"):WaitForChild("ServerConfig"))

local GameManager = {}

GameManager.players = {}
GameManager.loading = {}    -- userId -> true 表示档案还在读

-- ===== 档案加载 =====

--[[
	为玩家建立档案：先读存档，再决定是新档还是老档。
	加载期间該玩家处于"不可操作"状态，避免读到空数据就开始出价。
]]
function GameManager.loadProfile(player)
	if GameManager.players[player.UserId] then
		return GameManager.players[player.UserId]
	end
	GameManager.loading[player.UserId] = true

	local data = PlayerData.new(player, player.UserId)
	data:attachCharacter(PlayerCharacter.fromCatalog("default", data))
	if Skill.Catalog[1] then
		data:attachSkill(Skill.new(Skill.Catalog[1], data))
	end

	-- 读取存档（Persistence 内部已带重试与离线兜底）
	local saved, loadError = Persistence.load(player)

	-- A2：该账号在别的服务器还有活跃会话（锁未过期）—— 本服不接管，交回上层踢人
	if loadError == "SessionLocked" then
		GameManager.loading[player.UserId] = nil
		print(string.format("BidBlox: [%s] session locked by another server - refusing to load", player.Name))
		return nil
	end

	if saved ~= nil then
		data:loadSaveData(saved)
		print(string.format("BidBlox: [%s] profile applied - coins=%d items=%d wins=%d losses=%d",
			player.Name, data.coins, data.inventory:getCount(), data.wins, data.losses))
	else
		data.isNewProfile = true
		if ServerConfig.isTestAccount(player.UserId) then
			data.coins = ServerConfig.Testing.GRANT_COINS
		end
		data:markDirty()   -- 新档要尽快落库一次
		print(string.format("BidBlox: [%s] fresh profile - coins=%d (load=%s)",
			player.Name, data.coins, tostring(loadError)))
	end

	-- 测试账号：每次加载都把金币重置为配置值（重开服务器即回到满额）
	if ServerConfig.isTestAccount(player.UserId) then
		if data.coins ~= ServerConfig.Testing.GRANT_COINS then
			data.coins = ServerConfig.Testing.GRANT_COINS
			print(string.format("BidBlox: [%s] test account coins reset to %d", player.Name, data.coins))
		end
		data:markDirty()
	end

	-- A2：会话锁心跳。与 dirty 无关地跑，保证"人还在这台服务器"这件事一直写在锁字段里。
	-- 离线兜底会话（neverLoaded）不会起心跳，由 startLockHeartbeat 自己跳过。
	Persistence.startLockHeartbeat(player)

	data:setState(PlayerData.States.Lobby)
	data:setView(PlayerData.Views.Lobby)
	data.roomId = nil

	GameManager.players[player.UserId] = data
	GameManager.loading[player.UserId] = nil

	GameManager.pushPlayerData(player)
	Net.fireClient(player, "GameEvent", "ProfileLoaded", {
		version = Config.VERSION,
		isNew = data.isNewProfile,
	})
	return data
end

function GameManager.isLoading(player)
	return GameManager.loading[player.UserId] == true
end

--[[ 兼容旧调用名：PlayerAdded 时建立档案 ]]
function GameManager.onPlayerAdded(player)
	if GameManager.players[player.UserId] then
		return GameManager.players[player.UserId]
	end

	local data = GameManager.loadProfile(player)
	if data == nil then
		-- 会话锁冲突：档案没建立起来，什么也别推给客户端
		return nil
	end

	print(string.format("BidBlox: Player joined [%s] coins=%d items=%d (room=none)",
		player.Name, data.coins, data.inventory:getCount()))

	Net.fireClient(player, "GameEvent", "Welcome", { serverVersion = Config.VERSION })
	Net.fireClient(player, "GameEvent", "Toast", { text = Loc.get("TOAST_WELCOME") })
	return data
end

-- ===== 存档 =====

--[[
	立即保存某个玩家。
	reason 只用于日志，便于排查"哪一步之后数据丢了"。
]]
function GameManager.saveProfile(player, reason)
	local data = GameManager.getPlayerData(player)
	if data == nil then
		return false, "NoPlayerData"
	end
	if not Persistence.hasSession(player) and Persistence.available then
		return false, "NoSession"
	end

	-- #1：记下「这次 payload 对应的代次」，写盘期间若又有改动，代次会前进
	local savedRevision = data.revision or 0
	local payload = data:toSaveData()
	local ok, err = Persistence.save(player, payload, true)
	if ok then
		if (data.revision or 0) == savedRevision then
			data:markClean()
		else
			-- 落盘的是旧 payload：保持 dirty 并立刻排一次补写，不能 markClean
			data.dirty = true
			if GameManager.scheduleSave then GameManager.scheduleSave(player, (reason or "Save") .. "-Stale") end
			print(string.format("BidBlox: [%s] stale payload (%s) - requeued", player.Name, tostring(reason or "manual")))
		end
		print(string.format("BidBlox: [%s] profile saved (%s) coins=%d items=%d",
			player.Name, tostring(reason or "manual"), data.coins, data.inventory:getCount()))
	elseif err == "Throttled" or err == "Unavailable" or err == "AlreadySaving" or err == "NeverLoaded" then
		-- 节流 / 未启用持久化 / 上一次写还没结束 / 离线会话（从没读到真档）：都不是错误，静默跳过
		-- （Persistence 自己会在首次不可用时提醒一次；NeverLoaded 的日志在 closeSession 里出行）
		-- 注意：这些分支一律保持 dirty，绝不 markClean —— 没真的写进 DataStore 就不算保存过
		if err == "Unavailable" then
			-- 不放弃重试：数据继续脏着，交给 dirty 轮询 / 下一次 scheduleSave 再试（持久化恢复后即会写成功）
			-- 只 warn 一次，避免每次自动存档都刷屏
			if not GameManager.warnedUnavailableSave then
				GameManager.warnedUnavailableSave = true
				warn(string.format("BidBlox: DataStore unavailable - profile stays DIRTY and keeps retrying (%s / %s)",
					player.Name, tostring(reason or "manual")))
			end
		end
	else
		warn(string.format("BidBlox: [%s] profile save failed (%s) - %s",
			player.Name, tostring(reason or "manual"), tostring(err)))
		-- 提前告知：别等到离场才发现存档失败（离场 Toast 是 best-effort，多半收不到）
		GameManager.notifySaveFailure(player, ok, err)
	end
	return ok, err
end

function GameManager.markDirty(player)
	local data = GameManager.getPlayerData(player)
	if data then
		data:markDirty()
	end
	Persistence.markDirty(player)
	return true
end

-- ===== 存档调度（写合并 + 单协程串行队列）=====
--[[
	设计：以服务器内存为权威，只在必要节点落盘。
	scheduleSave 把短时间内的多次改动合并成一次写盘（窗口 = Config.Persistence.SAVE_COALESCE 秒），
	每个玩家同一时刻最多只有一个写盘协程在跑，避免 Persistence 返回 AlreadySaving 导致丢写。
]]
local SAVE_QUEUE = {}   -- userId -> { dirty, running, at, reason, count }

local function ensureSaveWorker(player, st)
	st.running = true
	task.spawn(function()
		local attempts = 0
		while st.dirty do
			local waitFor = (st.at or 0) - os.clock()
			if waitFor > 0 then task.wait(waitFor) end
			if not st.dirty then break end
			st.dirty = false
			local reason = st.reason or "Scheduled"
			st.reason = nil
			local ok, err = GameManager.saveProfile(player, reason)
			if not ok then
				-- 没有可写的真档（离线会话 / 会话已清）：重试毫无意义，静默退出，数据保持 dirty
				if err == "NeverLoaded" or err == "NoSession" then
					break
				end
				-- 保存失败：重新标脏并退避重试，最多 (Config.Persistence.SAVE_RETRY_COUNT or 6) 次，避免静默丢档
				attempts = attempts + 1
				if attempts >= (Config.Persistence.SAVE_RETRY_COUNT or 6) then
					warn(string.format("BidBlox: save gave up for %s after %d attempts (%s) - profile stays DIRTY, autosave keeps retrying",
						player.Name, attempts, tostring(reason)))
					-- 不丢档：保持 dirty，交给 180s 的 autosave 循环继续尝试；同时让玩家知道
					GameManager.markDirty(player)
					GameManager.notifySaveFailure(player, false, "RetryExhausted")
					break
				end
				st.dirty = true
				st.reason = reason
				st.at = os.clock() + math.min(30, 2 ^ attempts) * (Config.Persistence.SAVE_COALESCE or 2)
			else
				attempts = 0
				-- 写盘期间又被标脏：再等一个合并窗口后补写
				if st.dirty then st.at = os.clock() + (Config.Persistence.SAVE_COALESCE or 2) end
			end
		end
		st.running = false
		if SAVE_QUEUE[player.UserId] == st then
			SAVE_QUEUE[player.UserId] = nil
		end
	end)
end

--[[ 请求稍后保存：短时间内的多次调用会合并成一次写盘 ]]
function GameManager.scheduleSave(player, reason)
	if player == nil or player.Parent == nil then return false end
	if GameManager.getPlayerData(player) == nil then return false end
	local userId = player.UserId
	local st = SAVE_QUEUE[userId]
	if st == nil then
		st = { dirty = false, running = false, at = 0, reason = nil, count = 0 }
		SAVE_QUEUE[userId] = st
	end
	st.dirty = true
	st.count = (st.count or 0) + 1
	st.reason = reason or st.reason
	st.at = os.clock() + (Config.Persistence.SAVE_COALESCE or 2)
	if not st.running then ensureSaveWorker(player, st) end
	return true
end

--[[ 立即保存：跳过合并窗口（玩家离开 / 关闭服务器等边界）]]
function GameManager.flushSave(player, reason)
	if player == nil then return false end
	local st = SAVE_QUEUE[player.UserId]
	local ok, err = GameManager.saveProfile(player, reason or "Flush")
	if ok then
		if st then
			st.dirty = false
			st.reason = nil
		end
		return true
	end
	-- 没有可写的真档（离线会话 / 会话已清）：不排队重试（玩家数据本身仍是 dirty，不 makeClean）
	if err == "NeverLoaded" or err == "NoSession" then
		if st then
			st.dirty = false
			st.reason = nil
		end
		return false, err
	end
	-- 保存失败（多为 AlreadySaving / Throttled）：保留 dirty，交给合并队列稍后重试
	if st then
		st.dirty = true
		st.reason = reason or "Flush"
		st.at = os.clock() + (Config.Persistence.SAVE_COALESCE or 2)
		if not st.running then
			ensureSaveWorker(player, st)
		end
	end
	return false, err
end

--[[ 全部立即保存（BindToClose 用），返回 成功数, 失败数 ]]
function GameManager.flushAll(reason)
	local saved, failed = 0, 0
	for _, plr in ipairs(Players:GetPlayers()) do
		if GameManager.getPlayerData(plr) then
			local ok, err = GameManager.saveProfile(plr, reason or "FlushAll")
			if not ok and (err == "NeverLoaded" or err == "NoSession") then
				-- 离线会话 / 会话已清：没有真档可写，不算失败（也别浪费重试预算）
				ok = nil
			elseif not ok then
				-- 遇到 AlreadySaving / Throttled 时退让一次再试
				task.wait(0.25)
				ok, err = GameManager.saveProfile(plr, (reason or "FlushAll") .. "Retry")
				if not ok and (err == "NeverLoaded" or err == "NoSession") then
					ok = nil
				elseif not ok then
					warn(string.format("BidBlox: flushAll could not save %s (%s)", plr.Name, tostring(reason)))
				end
			end
			if ok == true then
				saved += 1
			elseif ok == false then
				failed += 1
			end
		end
	end
	return saved, failed
end

--[[ 供 Persistence 的 autosave 循环回调：返回该玩家的存档载荷 ]]
function GameManager.getSavePayload(player)
	local data = GameManager.getPlayerData(player)
	if data == nil then return nil end
	return data:toSaveData()
end

--[[ 供 autosave 判断是否需要写盘 ]]
function GameManager.isProfileDirty(player)
	local data = GameManager.getPlayerData(player)
	if data == nil then return false end
	return data:isDirty() or Persistence.isDirty(player)
end

--[[
	#26：最终存档失败得让玩家知道。
	复用已有的 GameEvent/Toast，不新增 Remote；Loc 键走 pcall + 英文兜底。
]]
local SAVE_FAILURE_SILENT = {
	NeverLoaded = true,   -- 离线兜底会话：本来就没有真档可写
	NoSession   = true,   -- 会话已关闭，生命周期正常结束
	Unavailable = true,   -- DataStore 不可用：saveProfile 里已经 warn 过一次，不再打扰玩家
	Throttled   = true,   -- 节流：会自己重试，不是最终失败
}

local SAVE_NOTICE_COOLDOWN = 30
local lastSaveNotice = {}

function GameManager.notifySaveFailure(player, ok, err)
	if ok or err == nil then return end
	if SAVE_FAILURE_SILENT[tostring(err)] then return end
	if player == nil or player.Parent == nil then return end   -- 玩家已离场就别再推了

	-- 30 秒节流：自动存档可能连续失败，不能每轮都弹
	local now = os.clock()
	if now - (lastSaveNotice[player.UserId] or -math.huge) < SAVE_NOTICE_COOLDOWN then return end
	lastSaveNotice[player.UserId] = now

	local text = "Could not save progress - please rejoin."
	local okText, locText = pcall(function()
		return Loc.get("TOAST_SAVE_FAILED")
	end)
	if okText and type(locText) == "string" and locText ~= "" then
		text = locText
	end

	pcall(function()
		Net.fireClient(player, "GameEvent", "Toast", { text = text })
	end)
end

function GameManager.onPlayerRemoving(player)
	local data = GameManager.players[player.UserId]
	if data then
		-- 离开必存：这是最后一道保险
		if Config.Persistence.SAVE_ON_LEAVE then
			local leavingData = GameManager.getPlayerData(player)
			local leavingPayload = leavingData and leavingData:toSaveData() or nil
			local flushed, flushErr = GameManager.flushSave(player, "PlayerLeaving")
			-- A1：离线兜底会话（neverLoaded）没有真档可写：不写盘、不重试、不算错误，
			-- 只让 closeSession 打一行 "offline session discarded (neverLoaded)" 并清掉会话条目
			if flushErr == "NeverLoaded" then
				Persistence.closeSession(player, nil)
			else
				-- 把载荷交给 closeSession：flushSave 若因 AlreadySaving 失败，这里还会再补写一次
				local closed, closeErr = Persistence.closeSession(player, leavingPayload)
				GameManager.notifySaveFailure(player, closed, closeErr)
			end
		end
		GameManager.players[player.UserId] = nil
		print(string.format("BidBlox: Player left [%s]", player.Name))
	end
end

-- ===== 查询与推送 =====

function GameManager.getPlayerData(player)
	if player == nil then return nil end
	return GameManager.players[player.UserId]
end

function GameManager.getPlayerDataByUserId(userId)
	return GameManager.players[userId]
end

function GameManager.getPlayerCount()
	local count = 0
	for _ in pairs(GameManager.players) do count += 1 end
	return count
end

function GameManager.pushPlayerData(player)
	local data = GameManager.getPlayerData(player)
	if data == nil then return end
	Net.fireClient(player, "SyncPlayerData", data:toClientSnapshot())
end

function GameManager.pushInventory(player)
	-- 物品栏包含在玩家快照里，这里只是让调用方语义更清晰
	GameManager.pushPlayerData(player)
end

function GameManager.pushAllPlayerData()
	for _, player in ipairs(Players:GetPlayers()) do
		GameManager.pushPlayerData(player)
	end
end

function GameManager.pushGameEvent(player, eventName, payload)
	Net.fireClient(player, "GameEvent", eventName, payload)
end

return GameManager
