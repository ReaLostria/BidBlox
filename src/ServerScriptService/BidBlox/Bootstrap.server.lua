--[[
	Bootstrap
	服务端唯一入口（Script，V2）。

	启动顺序：
	  1. Remote 结构自检
	  2. 依赖注入
	  3. 持久化 + 自动保存
	  4. 玩家模型（Bacon Hair + 锁定移动）
	  5. 排行榜（Leaderstats）
	  6. 玩家生命周期（读档 → 可操作）
	  7. Remote 绑定（全部先过 SecurityManager）
	  8. 定时任务

	安全铁律：客户端发来的任何东西都只是"请求"，必须过校验才能影响权威状态。
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))

local Security = script.Parent:WaitForChild("Security")
local Core = script.Parent:WaitForChild("Core")

local RateLimiter = require(Security:WaitForChild("RateLimiter"))
local AntiCheatLogger = require(Security:WaitForChild("AntiCheatLogger"))
local InputValidator = require(Security:WaitForChild("InputValidator"))
local SecurityManager = require(Security:WaitForChild("SecurityManager"))

local Persistence = require(Core:WaitForChild("Persistence"))
local GameManager = require(Core:WaitForChild("GameManager"))
local RoomManager = require(Core:WaitForChild("RoomManager"))
local InventoryService = require(Core:WaitForChild("InventoryService"))
local TradeService = require(Core:WaitForChild("TradeService"))
local LeaderboardManager = require(Core:WaitForChild("LeaderboardManager"))
local PlayerModelManager = require(Core:WaitForChild("PlayerModelManager"))

-- ===== 1. 自检 =====
print("======================================================")
print(string.format("BidBlox: Framework v%s booting", Config.VERSION))
print("======================================================")

--[[
	批 3：LockItem / SetSortMode 只在磁盘镜像里登记过。
	Rojo 只同步脚本，不会在 ReplicatedStorage 下创建实例，
	所以这里按 Net.REMOTE_NAMES 的规格兜底补建 —— 必须在自检之前，
	否则自检会报 missing remote，实际却能用。
]]
for _, remoteName in ipairs({ "LockItem", "SetSortMode" }) do
	Net.ensureRemote(remoteName)
end

local remotesOk, remotesMessage = Net.validateRemotes()
if not remotesOk then
	warn(string.format("BidBlox: Remote structure check FAILED - %s", tostring(remotesMessage)))
else
	print("BidBlox: Remote structure OK")
end

-- ===== 2. 依赖注入 =====
SecurityManager.inject({
	getPlayerData = function(player) return GameManager.getPlayerData(player) end,
	getPlayerRoom = function(player) return RoomManager.getPlayerRoom(player) end,
	getRoomIds = function() return RoomManager.roomOrder end,
})

RoomManager.inject({
	getPlayerData = function(player) return GameManager.getPlayerData(player) end,
	pushPlayerData = function(player) GameManager.pushPlayerData(player) end,
	pushInventory = function(player) GameManager.pushInventory(player) end,
	saveProfile = function(player, reason) GameManager.saveProfile(player, reason) end,
	onRoomExpired = function(room)
		-- 房间超时销毁后，按 3~10 秒随机防抖重建
		local delay = RoomManager.scheduleRespawn()
		print(string.format("BidBlox: Room [%s] removed, respawn scheduled in %.1fs", room.id, delay))
	end,
})

InventoryService.inject({
	getPlayerData = function(player) return GameManager.getPlayerData(player) end,
	pushPlayerData = function(player) GameManager.pushPlayerData(player) end,
	markDirty = function(player) GameManager.markDirty(player) end,
	saveNow = function(player, reason) GameManager.saveProfile(player, reason) end,
	scheduleSave = function(player, reason) GameManager.scheduleSave(player, reason) end,
})

print("BidBlox: Dependencies injected")

-- ===== 3. 持久化 =====
Persistence.init()
Persistence.startAutosave(
	function(player) return GameManager.getSavePayload(player) end,
	function(player) return GameManager.isProfileDirty(player) end
)

-- ===== 4. 玩家模型（Bacon Hair + 锁定移动）=====
PlayerModelManager.init()

-- ===== 5. 排行榜 =====
LeaderboardManager.init(function(player)
	return GameManager.getPlayerData(player)
end)

-- ===== 6. 房间初始化 =====
RoomManager.init()

-- #25：限流拒绝不再静默。复用已有的 GameEvent/Toast（不新增 Remote），
-- 同一玩家 2 秒内只提示一次，避免连点刷屏。
local RATE_LIMIT_NOTICE_COOLDOWN = 2
local lastRateLimitNotice = {}

local function notifyRateLimited(player)
	if player == nil or player.Parent == nil then return end
	local userId = player.UserId
	local now = os.clock()
	local last = lastRateLimitNotice[userId]
	if last ~= nil and (now - last) < RATE_LIMIT_NOTICE_COOLDOWN then return end
	lastRateLimitNotice[userId] = now

	local text = "Too fast - slow down."
	local okText, locText = pcall(function()
		return Loc.get("TOAST_TOO_FAST")
	end)
	if okText and type(locText) == "string" and locText ~= "" then
		text = locText
	end

	pcall(function()
		Net.fireClient(player, "GameEvent", "Toast", { text = text })
	end)
end

--[[ 拍卖/清点进行中禁止商店与背包操作的统一文案（Loc 键缺失时用英文兜底） ]]
local function auctionBlockedText()
	local text = "Finish the auction first."
	local okText, locText = pcall(function()
		return Loc.get("SHOP_ACTION_BLOCKED")
	end)
	if okText and type(locText) == "string" and locText ~= "" then
		text = locText
	end
	return text
end

-- ===== 7. 玩家生命周期 =====

--[[ 数据就绪后的收尾：Kick 到主菜单 + 推房间列表 + 建排行榜 ]]
local function onPlayerReady(player)
	local data = GameManager.getPlayerData(player)
	if data == nil then return end

	data:setState("Lobby")
	data:setView("Lobby")
	RoomManager.playerRoom[player.UserId] = nil

	LeaderboardManager.create(player)
	LeaderboardManager.update(player, data)

	GameManager.pushPlayerData(player)
	RoomManager.pushRoomList(player)

	Net.fireClient(player, "GameEvent", "Ready", {
		version = Config.VERSION,
		isNewProfile = data.isNewProfile,
		coins = data.coins,
		items = data.inventory:getCount(),
		level = data.level,
	})
end

--[[
	A2：该账号在别的服务器还有活跃会话 —— 本服不接管，发一条提示后踢人。
	Loc 键由文案线统一添加，这里 pcall 包住：键还没加时用英文兜底，绝不因为缺键把人卡在加载界面。
]]
local function kickForSessionLock(player)
	local okText, text = pcall(function()
		return Loc.get("KICK_SESSION_LOCKED")
	end)
	if not okText or type(text) ~= "string" or text == "" then
		text = "This account is already playing on another server. Please rejoin in a moment."
	end

	pcall(function()
		Net.fireClient(player, "GameEvent", "Toast", { text = text })
	end)
	-- 给客户端 1 帧时间把提示画出来再踢
	task.wait(1)
	pcall(function()
		player:Kick(text)
	end)
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(function()
		local data = GameManager.loadProfile(player)
		if data == nil then
			-- A2：加载被拒（会话锁）—— 提示 + 踢人，不推任何游戏数据
			print(string.format("BidBlox: [%s] join refused (session locked elsewhere)", player.Name))
			kickForSessionLock(player)
			return
		end
		onPlayerReady(player)
		print(string.format("BidBlox: [%s] ready - coins=%d items=%d level=%d slots=%d/%d",
			player.Name, data.coins, data.inventory:getCount(), data.level,
			data.inventory:getUsedSlots(), data.inventory.maxSlots))
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	lastRateLimitNotice[player.UserId] = nil
	RoomManager.onPlayerRemoving(player)
	LeaderboardManager.remove(player)
	GameManager.onPlayerRemoving(player)   -- 内部做最终存档
	SecurityManager.onPlayerRemoving(player)
end)

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(function()
		if GameManager.getPlayerData(player) == nil then
			local data = GameManager.loadProfile(player)
			if data == nil then
				kickForSessionLock(player)
				return
			end
			onPlayerReady(player)
		end
	end)
end

-- ===== 8. 请求校验辅助 =====

local function requireProfile(player)
	if GameManager.isLoading(player) then
		Net.fireClient(player, "GameEvent", "ProfilePending", {})
		return false
	end
	if GameManager.getPlayerData(player) == nil then
		Net.fireClient(player, "GameEvent", "RoomActionFailed", {
			action = "Generic", reason = "NoProfile", text = Loc.get("TOAST_PROFILE_PENDING"),
		})
		return false
	end
	return true
end

local function failRoomAction(player, action, reason, text)
	Net.fireClient(player, "GameEvent", "RoomActionFailed", {
		action = action, reason = tostring(reason), text = text or Loc.get("TOAST_WRONG_STATE"),
	})
end

-- ===== 9. Remote：房间 =====

Net.onServerEvent("JoinRoom", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "JoinRoom", payload) then
		notifyRateLimited(player)
		return
	end

	local roomId = payload and payload.roomId
	local ok, roomOrReason = SecurityManager.validateRoomAction(player, roomId, true)
	if not ok then
		failRoomAction(player, "JoinRoom", roomOrReason, Loc.get("TOAST_ROOM_FULL"))
		RoomManager.pushRoomList(player)
		return
	end

	local joined, result = RoomManager.joinRoom(player, roomOrReason)
	if not joined then
		local text = Loc.get("TOAST_ROOM_FULL")
		if result == "AlreadyInRoom" then
			text = Loc.get("TOAST_ALREADY_IN")
		elseif result == "NotEnoughCoins" then
			text = Loc.get("TOAST_NO_COINS_FEE")
		elseif result == "RoomExpired" then
			text = Loc.get("TOAST_ROOM_EXPIRED")
		elseif result == "RoomSold" then
			text = Loc.get("TOAST_ROOM_SOLD")
		end
		failRoomAction(player, "JoinRoom", result, text)
		RoomManager.pushRoomList(player)
		return
	end

	-- 入场费提示
	local room = RoomManager.getRoom(roomOrReason)
	if room and room.entryFee > 0 then
		Net.fireClient(player, "GameEvent", "Toast", {
			text = Loc.get("TOAST_ENTRY_FEE", { Util.commaFormat(room.entryFee) }),
		})
	end
	LeaderboardManager.update(player, GameManager.getPlayerData(player))
end)

Net.onServerEvent("LeaveRoom", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "LeaveRoom", payload) then
		notifyRateLimited(player)
		return
	end

	local left, reason = RoomManager.leaveRoom(player, false)
	if not left then
		failRoomAction(player, "LeaveRoom", reason)
	end
end)

--[[ 开始对整仓竞价（V3：房间即仓库）]]
local function handleOpenBid(player, payload, bucket)
	if not requireProfile(player) then return end
	-- 批 3 修复：RequestStartAuction 不再和 SelectLot 共用一个限流桶
	local bucketName = bucket or "SelectLot"
	if not SecurityManager.screenRequest(player, bucketName, payload) then
		notifyRateLimited(player)
		return
	end

	local ok, result = RoomManager.openBid(player)
	if not ok then
		local routine = {
			BiddingInProgress = true, HaulInProgress = true, NotInRoom = true,
			RoomExpired = true, WarehouseEmpty = true,
			RoomSold = true, ReopenCooldown = true,
		}
		if routine[result] then
			AntiCheatLogger.logRoutine(player, result, { action = bucketName })
		else
			AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.RoomStateConflict, {
				action = bucketName, reason = tostring(result),
			})
		end
		failRoomAction(player, bucketName, result)
	end
end

Net.onServerEvent("SelectLot", handleOpenBid)

-- 兼容旧客户端/旧调用：RequestStartAuction 也接到选择拍品（独立限流桶）
Net.onServerEvent("RequestStartAuction", function(player, payload)
	handleOpenBid(player, payload, "RequestStartAuction")
end)

-- ===== 10. Remote：出价 =====

Net.onServerEvent("SubmitBid", function(player, payload)
	if not requireProfile(player) then return end

	local normalized = (type(payload) == "table") and payload or { amount = payload }
	local rateOk, rateReason = SecurityManager.screenRequest(player, "SubmitBid", normalized)
	if not rateOk then
		Net.fireClient(player, "GameEvent", "BidRejected", {
			reason = tostring(rateReason),
			text = Loc.get("TOAST_BID_TOO_FAST"),
		})
		return
	end

	if normalized.userId ~= nil then
		if not SecurityManager.verifyOwnership(player, normalized.userId) then return end
	end

	local ok, result = SecurityManager.executeBid(player, normalized.amount)
	if not ok then
		local text = Loc.get("TOAST_BID_REJECTED", { tostring(result) })
		if result == "NotEnoughCoins" then
			text = Loc.get("TOAST_NOT_ENOUGH")
		elseif result == "AboveMaximum" or result == "NotPositive" or result == "NotFinite"
			or result == "NotInteger" or result == "InvalidType" then
			text = Loc.get("TOAST_INVALID")
		elseif result == "InvalidGameState" or result == "NotInRoom" then
			text = Loc.get("TOAST_WRONG_STATE")
		end

		Net.fireClient(player, "GameEvent", "BidRejected", { reason = tostring(result), text = text })
		GameManager.pushPlayerData(player)
		local room = RoomManager.getPlayerRoom(player)
		if room then
			Net.fireClient(player, "UpdateRoomState", room:getSnapshotFor(player))
		end
		return
	end

	local room = result.room
	local placed, bidResult = room:placePlayerBid(player, result.amount)
	if placed then
		Net.fireClient(player, "GameEvent", "BidAccepted", {
			amount = result.amount,
			text = Loc.get("TOAST_BID_ACCEPTED", { Util.commaFormat(result.amount) }),
		})
	else
		warn(string.format("BidBlox: placePlayerBid failed for [%s] - %s", player.Name, tostring(bidResult)))
		GameManager.pushPlayerData(player)
		-- 按 reason 给具体文案，别让玩家看到 "IncrementTooLow" 这种内部字符串
		local rejectText
		if bidResult == "IncrementTooLow" then
			rejectText = Loc.get("TOAST_BID_INCREMENT_LOW")
		elseif bidResult == "NotEnoughCoins" then
			rejectText = Loc.get("TOAST_BID_NO_COINS")
		else
			rejectText = Loc.get("TOAST_BID_REJECTED", { tostring(bidResult) })
		end
		Net.fireClient(player, "GameEvent", "BidRejected", {
			reason = tostring(bidResult),
			text = rejectText,
		})
	end
end)

-- ===== 10b. Remote：清点仓库（玩家选择保留哪些物品）=====

Net.onServerEvent("CommitHaul", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "CommitHaul", payload) then
		notifyRateLimited(player)
		return
	end

	-- 载荷必须形如 { uids = { "uid1", "uid2" } }；元素类型/去重/上限在这里先挡一遍
	local okUids, uidsOrReason = InputValidator.validateUidList(
		type(payload) == "table" and payload.uids or nil, player, 200, "CommitHaul")
	if not okUids then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			reason = tostring(uidsOrReason),
			text = Loc.get("TOAST_HAUL_FAILED"),
		})
		return
	end
	local uids = uidsOrReason

	local ok, result = RoomManager.commitHaul(player, uids)
	if not ok then
		local routine = { NotInHaulPhase = true, AlreadyCommitted = true, NotWinner = true }
		if routine[result] then
			AntiCheatLogger.logRoutine(player, result, { action = "CommitHaul" })
		else
			AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.RoomStateConflict, {
				action = "CommitHaul", reason = tostring(result),
			})
		end
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "CommitHaul", reason = tostring(result), text = Loc.get("TOAST_HAUL_FAILED"),
		})
		-- 把最新仓库状态推回去，让界面纠正
		local room = RoomManager.getPlayerRoom(player)
		if room then
			Net.fireClient(player, "UpdateRoomState", room:getSnapshotFor(player))
		end
	end
end)



Net.onServerEvent("SellItem", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "SellItem", payload) then
		notifyRateLimited(player)
		return
	end

	-- 拍卖/清点进行中不许卖东西：否则会出现"边拍边卖"的错乱状态
	local sellRoom = RoomManager.getPlayerRoom(player)
	local sellData = GameManager.getPlayerData(player)
	local sellView = sellData and sellData.view
	if (sellRoom and (sellRoom.phase == "Bidding" or sellRoom.phase == "HaulSelection"))
		or sellView == "Auction" or sellView == "HaulSelection" then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "SellItem", reason = "AuctionInProgress", text = auctionBlockedText(),
		})
		return
	end

	local uid = type(payload) == "table" and payload.uid or nil
	if uid ~= nil and type(uid) ~= "string" then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.MalformedPayload, {
			action = "SellItem", uidType = typeof(uid),
		})
		return
	end

	local ok, result = InventoryService.sellItem(player, uid)
	if not ok then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "SellItem", reason = tostring(result), text = Loc.get("TOAST_SELL_FAILED"),
		})
		return
	end

	Net.fireClient(player, "GameEvent", "ItemSold", {
		coins = result.coins, name = result.name,
		text = Loc.get("TOAST_ITEM_SOLD", { result.name, Util.commaFormat(result.coins) }),
	})
	LeaderboardManager.update(player, GameManager.getPlayerData(player))
end)

--[[ 一键售卖：批量卖掉多个物品，整批只写一次库 ]]
Net.onServerEvent("SellItems", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "SellItems", payload) then
		notifyRateLimited(player)
		return
	end

	-- 拍卖/清点进行中不许卖东西：否则会出现"边拍边卖"的错乱状态
	local sellRoom = RoomManager.getPlayerRoom(player)
	local sellData = GameManager.getPlayerData(player)
	local sellView = sellData and sellData.view
	if (sellRoom and (sellRoom.phase == "Bidding" or sellRoom.phase == "HaulSelection"))
		or sellView == "Auction" or sellView == "HaulSelection" then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "SellItems", reason = "AuctionInProgress", text = auctionBlockedText(),
		})
		return
	end

	local okUids, uidsOrReason = InputValidator.validateUidList(
		type(payload) == "table" and payload.uids or nil, player,
		Config.Inventory.SELL_BATCH_MAX or 50, "SellItems")
	if not okUids then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			reason = tostring(uidsOrReason),
			text = Loc.get("TOAST_SELL_FAILED"),
		})
		return
	end
	local uids = uidsOrReason

	local ok, result = InventoryService.sellItems(player, uids)
	if not ok then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "SellItems", reason = tostring(result), text = Loc.get("TOAST_SELL_FAILED"),
		})
		return
	end

	Net.fireClient(player, "GameEvent", "ItemsSold", {
		count = result.count,
		coins = result.coins,
		text = Loc.get("TOAST_ITEMS_SOLD", { tostring(result.count), Util.commaFormat(result.coins) }),
	})
	LeaderboardManager.update(player, GameManager.getPlayerData(player))
end)

--[[ 批 3：锁定 / 解锁单件物品。锁定不设上限，锁定后不能卖也不能交易 ]]
Net.onServerEvent("LockItem", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "LockItem", payload) then
		notifyRateLimited(player)
		return
	end

	local uid = type(payload) == "table" and payload.uid or nil
	-- 注意：不能写 `payload.locked or nil` —— false 会被 and/or 链吞成 nil，
	-- 那样"解锁"请求永远被判 MalformedPayload，物品一直锁着、卖不掉。
	local locked = nil
	if type(payload) == "table" then locked = payload.locked end
	if type(uid) ~= "string" or #uid == 0 or #uid > 64 or type(locked) ~= "boolean" then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.MalformedPayload, {
			action = "LockItem", uidType = typeof(uid), lockedType = typeof(locked),
		})
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "LockItem", reason = "MalformedPayload", text = Loc.get("TOAST_LOCK_FAILED"),
		})
		return
	end

	local data = GameManager.getPlayerData(player)
	if data == nil then return end

	-- 校验归属：uid 必须是本人物品（setLocked 内部只查自己的索引，这里再显式判一次）
	local stack = data.inventory:getByUid(uid)
	if stack == nil then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.UndefinedAction, {
			action = "LockItem", reason = "UnknownUid",
		})
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "LockItem", reason = "UnknownUid", text = Loc.get("TOAST_LOCK_FAILED"),
		})
		return
	end

	local ok, result = data.inventory:setLocked(uid, locked)
	if not ok then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "LockItem", reason = tostring(result), text = Loc.get("TOAST_LOCK_FAILED"),
		})
		return
	end

	GameManager.pushPlayerData(player)
	data:markDirty()
	GameManager.markDirty(player)
	-- 不立刻写库：交给合并调度（和售卖/升级同一条路径）
	if GameManager.scheduleSave then
		GameManager.scheduleSave(player, "ItemLock")
	else
		GameManager.saveProfile(player, "ItemLock")
	end

	Net.fireClient(player, "GameEvent", "ItemLockChanged", {
		uid = uid,
		locked = locked,
		text = Loc.get(locked and "TOAST_ITEM_LOCKED" or "TOAST_ITEM_UNLOCKED"),
	})
end)

--[[ 批 3：物品栏排序偏好。只落盘 UI 偏好，不碰任何物价/数量 ]]
local SORT_KEYS = { quality = true, value = true, integrity = true, slots = true }

Net.onServerEvent("SetSortMode", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "SetSortMode", payload) then
		notifyRateLimited(player)
		return
	end

	local key = type(payload) == "table" and payload.key or nil
	-- 同上：desc=false（升序）不能被 and/or 链吞成 nil
	local desc = nil
	if type(payload) == "table" then desc = payload.desc end
	if type(key) ~= "string" or not SORT_KEYS[key] or type(desc) ~= "boolean" then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.MalformedPayload, {
			action = "SetSortMode", key = tostring(key), descType = typeof(desc),
		})
		return
	end

	local data = GameManager.getPlayerData(player)
	if data == nil then return end

	local changed = data:updateSortMode({ key = key, desc = desc })
	if not changed then return end

	GameManager.pushPlayerData(player)
	GameManager.markDirty(player)
	if GameManager.scheduleSave then
		GameManager.scheduleSave(player, "SortMode")
	else
		GameManager.saveProfile(player, "SortMode")
	end

	Net.fireClient(player, "GameEvent", "SortModeChanged", { key = key, desc = desc })
end)

--[[ 物品栏扩容（唯一已实现的商城模块）]]
Net.onServerEvent("BuyUpgrade", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "BuyUpgrade", payload) then
		notifyRateLimited(player)
		return
	end

	-- 竞价 / 清点窗口内都不许买升级：
	-- 1) Bidding 期间买会改容量，破坏"占格 vs 容量"的结算假设；
	-- 2) HaulSelection 期间买会把钱花掉，等 commitHaul 扣款时余额不足 → 赢了却拿不到货（escrow 洞）。
	local buyRoom = RoomManager.getPlayerRoom(player)
	if buyRoom and (buyRoom.phase == "Bidding" or buyRoom.phase == "HaulSelection") then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "BuyUpgrade", reason = "AuctionInProgress", text = auctionBlockedText(),
		})
		return
	end

	local upgradeId = type(payload) == "table" and payload.upgradeId or nil
	if upgradeId ~= "inventory" then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.UndefinedAction, {
			action = "BuyUpgrade", upgradeId = tostring(upgradeId),
		})
		return
	end

	local count = 1
	if type(payload) == "table" and payload.count ~= nil then
		local raw = tonumber(payload.count)
		if raw == nil or raw ~= raw then raw = 1 end
		count = math.clamp(math.floor(raw), 1, Config.Inventory.UPGRADE_BULK_MAX or 5)
	end

	local data = GameManager.getPlayerData(player)
	local bought = 0
	local spent = 0
	local newMax = data.inventory.maxSlots
	local lastReason = nil

	for _ = 1, count do
		local level = data.inventory.upgradeLevel or 0
		local cost = math.floor(
			Config.Inventory.UPGRADE_BASE_COST
			* (Config.Inventory.UPGRADE_COST_MULTIPLIER ^ level)
		)
		if data.coins < cost then lastReason = "NotEnoughCoins" break end
		local paid, payResult = data:spendCoins(cost, "InventoryUpgrade")
		if not paid then lastReason = tostring(payResult) break end
		local upgraded, result = data.inventory:upgradeSlots(Config.Inventory.UPGRADE_SLOTS)
		if not upgraded then
			data:addCoins(cost, "UpgradeRefund")
			lastReason = tostring(result)
			break
		end
		newMax = result
		spent = spent + cost
		bought = bought + 1
	end

	if bought == 0 then
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "BuyUpgrade",
			reason = tostring(lastReason),
			text = lastReason == "NotEnoughCoins" and Loc.get("SHOP_NEED_COINS") or Loc.get("SHOP_UPGRADE_MAX"),
		})
		return
	end

	print(string.format("BidBlox: [%s] inventory upgrade x%d -> %d slots (paid %d, level %d)",
		player.Name, bought, newMax, spent, data.inventory.upgradeLevel))

	GameManager.pushPlayerData(player)
	LeaderboardManager.update(player, data)
	if GameManager.scheduleSave then
		GameManager.scheduleSave(player, "Upgrade")
	else
		GameManager.saveProfile(player, "Upgrade")
	end

	Net.fireClient(player, "GameEvent", "UpgradeBought", {
		text = Loc.get("SHOP_BOUGHT", { tostring(Config.Inventory.UPGRADE_SLOTS * bought) }),
		newMax = newMax,
		count = bought,
		spent = spent,
	})
end)

-- ===== 12. Remote：设置 =====

Net.onServerEvent("UpdateSettings", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "UpdateSettings", payload) then
		notifyRateLimited(player)
		return
	end

	local data = GameManager.getPlayerData(player)
	local ok, result = data:updateSettings(payload)
	if not ok then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.MalformedPayload, {
			action = "UpdateSettings", reason = tostring(result),
		})
		return
	end

	GameManager.pushPlayerData(player)
	-- 设置变更立即存档（音量需要跨会话保持）
	GameManager.saveProfile(player, "Settings")
end)

-- ===== 13. Remote：兑换码 =====

Net.onServerEvent("RedeemCode", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "RedeemCode", payload) then
		notifyRateLimited(player)
		return
	end

	local code = type(payload) == "table" and payload.code or nil
	if type(code) ~= "string" then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.MalformedPayload, {
			action = "RedeemCode", codeType = typeof(code),
		})
		return
	end

	local normalized = string.upper(string.gsub(code, "%s", ""))
	local reward = Config.Redeem.CODES[normalized]

	-- 当前没有可用兑换码：明确告诉玩家，而不是假装成功
	if reward == nil then
		local text = (normalized == "") and Loc.get("REDEEM_EMPTY") or Loc.get("REDEEM_INVALID")
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "RedeemCode", reason = "InvalidCode", text = text,
		})
		return
	end

	local data = GameManager.getPlayerData(player)

	-- 一次性：同一账号同一个码只能领一次（否则可无限刷金币）
	if data:hasRedeemedCode(normalized) then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.ForgedReward, {
			action = "RedeemCode", code = normalized, note = "already redeemed",
		})
		Net.fireClient(player, "GameEvent", "InventoryActionFailed", {
			action = "RedeemCode", reason = "AlreadyRedeemed", text = Loc.get("REDEEM_USED"),
		})
		return
	end

	if reward.coins and reward.coins > 0 then
		data:addCoins(reward.coins, "RedeemCode")
	end
	data:markCodeRedeemed(normalized)
	GameManager.pushPlayerData(player)
	LeaderboardManager.update(player, data)
	GameManager.saveProfile(player, "RedeemCode")

	Net.fireClient(player, "GameEvent", "Toast", { text = Loc.get("REDEEM_SUCCESS") })
end)

-- ===== 14. Remote：视图切换（纯显示层）=====

local SELF_VIEWS = {
	Lobby = true, Rooms = true, Inventory = true, Shop = true,
	Settings = true, Character = true,
	-- RoomWaiting 只允许在当前房间处于 Waiting/Done 时返回；Auction/Result 由服务端权威设置
	RoomWaiting = true,
}

Net.onServerEvent("ViewSelf", function(player, payload)
	if not requireProfile(player) then return end
	if not SecurityManager.screenRequest(player, "ViewSelf", payload) then
		notifyRateLimited(player)
		return
	end

	local view = type(payload) == "table" and payload.view or nil
	if type(view) ~= "string" or SELF_VIEWS[view] ~= true then
		AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.UndefinedAction, {
			action = "ViewSelf", view = tostring(view),
		})
		GameManager.pushPlayerData(player)
		return
	end

	local data = GameManager.getPlayerData(player)
	if data == nil then return end

	-- 人在房间里时不允许自己跳回大厅展示，避免状态不一致
	if (view == "Lobby" or view == "Rooms") and data.roomId ~= nil then
		Net.fireClient(player, "GameEvent", "RoomActionFailed", {
			action = "ViewSelf", reason = "MustLeaveRoom", text = Loc.get("TOAST_WRONG_STATE"),
		})
		return
	end

	-- 返回车库只允许在等待/结算展示阶段，不能绕过竞价或清点
	if view == "RoomWaiting" then
		local room = RoomManager.getPlayerRoom(player)
		if data.roomId == nil or room == nil then
			Net.fireClient(player, "GameEvent", "RoomActionFailed", {
				action = "ViewSelf", reason = "MustBeInRoom", text = Loc.get("TOAST_WRONG_STATE"),
			})
			return
		end
		if room.phase == "Bidding" or room.phase == "HaulSelection" then
			Net.fireClient(player, "GameEvent", "RoomActionFailed", {
				action = "ViewSelf", reason = "WrongPhase", text = Loc.get("TOAST_WRONG_STATE"),
			})
			return
		end
	end

	data:setView(view)
	GameManager.pushPlayerData(player)
end)

-- ===== 15. 只读快照 =====

Net.onServerInvoke("RequestSnapshot", function(player, requestName)
	-- 只读接口也要限流，防止被用来高频拉全量数据。
	-- 这里只做静默丢弃、不记违规：客户端启动阶段本来就会连拉几次快照，
	-- 走 screenRequest 会把正常行为记成 Critical 并扣信任分。
	if not RateLimiter.check(player, "RequestSnapshot") then
		return nil
	end

	if requestName ~= nil and requestName ~= "current" then
		InputValidator.validateAction(requestName, { "current" }, player)
		return nil
	end

	local data = GameManager.getPlayerData(player)
	local room = RoomManager.getPlayerRoom(player)

	return {
		player = data and data:toClientSnapshot() or nil,
		room = room and room:getSnapshotFor(player) or nil,
		rooms = RoomManager.getRoomSummaries(),
		leaderboard = LeaderboardManager.getTop(5),
		inventory = data and data.inventory:toClientSnapshot() or nil,
		market = {
			enabled = InventoryService.isMarketEnabled(),
			listings = InventoryService.getMarketListings(),
		},
		trading = { enabled = InventoryService.isTradingEnabled() },
		persistence = data and {
			available = Persistence.available,
			loaded = Persistence.hasSession(player),
		} or nil,
		serverTime = os.time(),
		version = Config.VERSION,
	}
end)

print("BidBlox: Remotes bound")

--[[
	批 3 安全修复：ServerToClient 的 Remote 不应该收到任何客户端事件。
	客户端能对它们 FireServer 并伪造一次"服务端呼叫"，
	有些 UI 直接把 GameEvent / AuctionResult 当成权威消息处理，等于给外挂留了后门。
	这里统一绑一个空处理器：收到就记一条可疑日志，然后丢弃。
]]
local SERVER_TO_CLIENT_GUARD = {
	"UpdateRoomState", "SyncPlayerData", "AuctionResult", "BidFeed", "GameEvent",
}
for _, guardName in ipairs(SERVER_TO_CLIENT_GUARD) do
	local remote = Net.getRemote(guardName)
	if remote and remote:IsA("RemoteEvent") then
		remote.OnServerEvent:Connect(function(player)
			AntiCheatLogger.logSuspicious(player, AntiCheatLogger.Reasons.ForgedServerEvent, {
				remote = guardName,
			})
		end)
	end
end

-- ===== 16. 定时任务 =====

-- 房间列表广播
task.spawn(function()
	while true do
		task.wait(4)
		RoomManager.pushRoomListToAll()
	end
end)

-- 交易超时清理（交易启用后才有意义）
task.spawn(function()
	while true do
		task.wait(30)
		if InventoryService.isTradingEnabled() then
			TradeService.sweepExpired(function(userId)
				local p = Players:GetPlayerByUserId(userId)
				return p and GameManager.getPlayerData(p) or nil
			end)
		end
	end
end)

-- 排行榜定期兜底同步（防止某条路径漏更新）
task.spawn(function()
	while true do
		task.wait(30)
		for _, player in ipairs(Players:GetPlayers()) do
			local data = GameManager.getPlayerData(player)
			if data then
				LeaderboardManager.update(player, data)
			end
		end
	end
end)

--[[ 关闭服务器 / 最后一名玩家离开：把所有内存改动落盘 ]]
game:BindToClose(function()
	-- A3：Roblox 关服窗口是 30 秒。失败就重试，最多用掉 30 秒预算，别只等 2 秒就放弃。
	local deadline = os.clock() + 30
	local saved, failed = GameManager.flushAll("ServerClosing")
	while failed > 0 and os.clock() < deadline do
		task.wait(0.5)
		saved, failed = GameManager.flushAll("ServerClosingRetry")
	end
	print(string.format("BidBlox: BindToClose - flushed %d profile(s), %d failed (budget used %.1fs)",
		saved, failed, 30 - math.max(0, deadline - os.clock())))
end)

print(string.format("BidBlox: Ready - v%s | %d garages | persistence=%s (autosave %ds)",
	Config.VERSION, #RoomManager.roomOrder,
	Persistence.available and "ON" or "OFF (no DataStore access)",
	Config.Persistence.AUTOSAVE_INTERVAL))

-- probe