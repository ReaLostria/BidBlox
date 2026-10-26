-- AuctionPage：整仓竞价
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local UIBuilder = require(BidBlox:WaitForChild("UI"):WaitForChild("UIBuilder"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local SoundManager = require(BidBlox:WaitForChild("Util"):WaitForChild("SoundManager"))
local CharacterViewport = require(BidBlox:WaitForChild("UI"):WaitForChild("CharacterViewport"))

local AuctionPage = {}
local connections = {}
local lastBidAt = 0
local lastTickSecond = -1
local wasLocalHighest = false
local viewport = nil
local lastAction = "idle"
local feedVisible = false   -- #32：只有页面可见时才跑淡出计时

-- #33：出价金额的唯一真源。
-- 原来 CTA 文案算 highest + step，点击却提交输入框原文（可能为空 / 旧值），
-- MIN 档更提交 base + BID_INCREMENT（=10），必然低于服务端要求的 max(10, ceil(highest*0.02))。
-- 现在「显示什么 = 提交什么」：pendingAmount 是下一次 submit 的唯一入参。
local pendingAmount = 0     -- 下一次会提交的金额
local inputDirty = false    -- 用户手动输入过（覆盖 pendingAmount）

-- #23：服务端给的是英文 archetypeLabel（NpcBidder:257），客户端按 id 映射 Loc 键
local ARCHETYPE_KEYS = {
	aggressive = "NPC_ARCHETYPE_AGGRESSIVE",
	patient = "NPC_ARCHETYPE_PATIENT",
	greedy = "NPC_ARCHETYPE_GREEDY",
}

local function archetypeText(npc)
	local id = npc.personality or npc.archetype
	local key = id and ARCHETYPE_KEYS[id]
	if key ~= nil then
		return Loc.get(key)
	end
	return ""
end

--[[ 口径必须和服务端 AuctionRoom:placePlayerBid 完全一致：
	highest <= 0 → 起步价；否则 highest + max(BID_INCREMENT, ceil(highest * 0.02)) ]]
local function getNextValidBid(room)
	local highest = tonumber(room and room.highestBid) or 0
	if highest <= 0 then
		return math.max(1, math.floor(tonumber(room and room.startingPrice) or 0))
	end
	local step = math.max(Config.Economy.BID_INCREMENT or 1, math.ceil(highest * 0.02))
	return math.floor(highest + step)
end

--[[ 切动作：同一个动作不重复播放 ]]
local function playAction(name, force)
	if viewport == nil then
		return
	end
	if lastAction == name and not force then
		return
	end
	lastAction = name
	-- auction 是程序化动作（内部会先 snapToBase 再播），force 时重放一次即可
	viewport.setAction(name)
end

-- NPC 头像视口：按槽位懒挂载，出价时切一次 auction
local npcViewports = {}
local npcHadBid = {}
-- 一次拍卖里每个 NPC 只举一次手（hasBid 会随最高价易主反复翻转）
local npcAuctionPlayed = {}

local function clearNpcViewports()
	for index, handle in pairs(npcViewports) do
		if type(handle) == "table" and handle.destroy then
			handle.destroy()
		end
		npcViewports[index] = nil
	end
	for index in pairs(npcHadBid) do
		npcHadBid[index] = nil
	end
	for id in pairs(npcAuctionPlayed) do
		npcAuctionPlayed[id] = nil
	end
end

local function mountNpcViewport(elements, index, npc)
	if npcViewports[index] ~= nil or npc == nil or npc.npcId == nil then
		return
	end
	local frame = elements.npcViewports and elements.npcViewports[index]
	if frame == nil then
		return
	end
	local characters = game:GetService("ReplicatedStorage"):FindFirstChild("BidBlox")
	characters = characters and characters:FindFirstChild("Characters")
	if characters == nil or characters:FindFirstChild(npc.npcId) == nil then
		return
	end
	npcViewports[index] = CharacterViewport.mount(frame, {
		frame = frame,
		model = npc.npcId,
		action = "idle",
		rotate = false,
		characterId = npc.npcId,
		zoom = 2.35,
	})
end

--[[ 按配置里的模型名挂载角色视口 ]]
local function mountViewport(elements)
	if viewport ~= nil or elements.charViewport == nil then
		return
	end
	local player = PlayerState.localPlayer
	local characterId = (player and player.characterId) or Config.Characters.DEFAULT_ID
	local entry = nil
	for _, item in ipairs(Config.Characters.LIST) do
		if item.id == characterId then
			entry = item
			break
		end
	end
	entry = entry or Config.Characters.LIST[1]
	local model = game:GetService("ReplicatedStorage"):FindFirstChild("BidBlox")
	model = model and model:FindFirstChild("Characters")
	model = model and model:FindFirstChild(entry.model)
	if model == nil then
		return
	end
	viewport = CharacterViewport.mount(elements.charViewport, {
		frame = elements.charViewport,
		model = entry.model,
		action = "idle",
		rotate = false,
		characterId = entry.id,
		proceduralAuction = entry.auctionProcedural == true,
		zoom = 2.6,
	})
	lastAction = "idle"
end

-- #32 / Q11：3 行 FIFO 出价流水；4 秒淡出；自己出价不进 feed（服务端只推 NPC 出价）
local function renderFeed(elements)
	elements = elements or AuctionPage.elements
	local rows = elements and elements.feedRows
	if rows == nil or #rows == 0 then return end
	local lifetime = Config.UI.BID_FEED_LIFETIME or 4
	local now = os.clock()
	local alive = {}
	for _, entry in ipairs(PlayerState.feed or {}) do
		local at = entry.receivedAt
		if at == nil or (now - at) <= lifetime then
			table.insert(alive, entry)
		end
	end
	-- 窗口大小按「可见行数」算：compact 下只剩第 1 行可见，
	-- 若仍按 #rows(=3) 开窗，可见的那行拿到的是最旧一条，最新一条被写进隐藏行。
	local visibleRows = 0
	for _, row in ipairs(rows) do
		if row.Visible then
			visibleRows = visibleRows + 1
		end
	end
	if visibleRows == 0 then visibleRows = #rows end
	local first = math.max(1, #alive - visibleRows + 1)
	for index, row in ipairs(rows) do
		local entry = alive[first + index - 1]
		if entry == nil then
			row.Text = ""
			row.TextTransparency = 0
		else
			row.Text = Loc.get("FEED_RAISED", {
				tostring(entry.npcName or entry.name or "?"),
				Util.commaFormat(entry.amount or 0),
			})
			row.TextColor3 = Config.UI.COLORS.Npc
			-- 剩余寿命不足 1 秒时线性淡出
			local at = entry.receivedAt
			local remaining = (at == nil) and lifetime or (lifetime - (now - at))
			row.TextTransparency = math.clamp(1 - math.max(0, remaining), 0, 1)
		end
	end
end

--[[ 出价区文案：CTA / 下一手标签 / 快捷档位都从 pendingAmount 与 getNextValidBid 推导 ]]
local function renderBidCta(elements)
	elements = elements or AuctionPage.elements
	if elements == nil then return end
	local room = PlayerState.room
	local nextBid = getNextValidBid(room)
	local highest = math.max(0, math.floor(tonumber(room and room.highestBid) or 0))

	if elements.nextBidLabel then
		elements.nextBidLabel.Text = Loc.get("AUCTION_NEXT_BID", { Util.commaFormat(pendingAmount) })
		elements.nextBidLabel.TextColor3 = (highest <= 0)
			and Config.UI.COLORS.TextDim or Config.UI.COLORS.TextMuted
	end
	if elements.bidButton then
		elements.bidButton.Text = Loc.get("AUCTION_BID_PLACE_AMOUNT", { Util.commaFormat(pendingAmount) })
	end

	-- 快捷档位：低于最小加价时，按钮上显示"真实加价"（例如 +100 → +162），
	-- 否则玩家会以为点 +100 就只加 100，实际被服务端抬到 162。
	for _, quick in ipairs(elements.quickButtons or {}) do
		if quick.delta == 0 then
			quick.button.Text = Loc.get("AUCTION_QUICK_MIN")
		else
			local want = highest + quick.delta
			local actual = math.max(nextBid, want)
			quick.button.Text = Loc.get("AUCTION_QUICK_ADD", { Util.commaFormat(actual - highest) })
		end
	end
end

local function render(elements)
	elements = elements or AuctionPage.elements
	if elements == nil then return end
	local room = PlayerState.room
	if room == nil then return end

	elements.summaryTitle.Text = Loc.get("WAREHOUSE_TITLE")
	elements.summaryDetail.Text = string.format("%s   |   %s",
		Loc.get("WAREHOUSE_ITEMS", { tostring(room.itemCount or 0) }),
		Loc.get("WAREHOUSE_START") .. " " .. Util.commaFormat(room.startingPrice or 0))

	UIBuilder.rollNumber(elements.currentBid, room.highestBid or 0, { duration = 0.4 })

	if (room.bidCount or 0) == 0 then
		elements.highestLabel.Text = Loc.get("AUCTION_NO_BIDS")
		elements.highestLabel.TextColor3 = Config.UI.COLORS.TextMuted
	elseif room.isLocalPlayerHighest then
		elements.highestLabel.Text = Loc.get("AUCTION_YOU_LEAD")
		elements.highestLabel.TextColor3 = Config.UI.COLORS.Positive
	else
		elements.highestLabel.Text = Loc.get("AUCTION_HIGHEST", { tostring(room.highestBidderName or "-") })
		elements.highestLabel.TextColor3 = Config.UI.COLORS.Negative
	end

	local duration = math.max(1, room.bidDuration or 30)
	local ratio = math.clamp((room.bidTimeLeft or 0) / duration, 0, 1)
	-- 用 ceil：还剩 0.4 秒时 floor 会显示 0，但环还亮着一段
	local secondsLeft = math.ceil(room.bidTimeLeft or 0)
	if elements.ring then
		if secondsLeft <= 0 then
			-- 时长走完：环刷成 0 段，别留最后几格亮着
			elements.ring.setFraction(0)
			elements.ring.setText("0", Config.UI.COLORS.Negative)
		else
			elements.ring.setFraction(ratio)
			elements.ring.setText(tostring(secondsLeft),
				(secondsLeft <= 5) and Config.UI.COLORS.Negative or Config.UI.COLORS.AccentAlt)
		end
	end

	-- #33：金额真源。没手动输入过就跟着房间走；手输过但已低于当前最小值 → 就地作废
	local nextBid = getNextValidBid(room)
	if not inputDirty or pendingAmount < nextBid then
		inputDirty = false
		pendingAmount = nextBid
	end
	renderBidCta(elements)

	for index, label in ipairs(elements.npcLabels) do
		local npc = room.npcs and room.npcs[index]
		local slot = elements.npcSlots and elements.npcSlots[index]
		if slot ~= nil then
			slot.Visible = npc ~= nil
		end
		if npc then
			label.Visible = true
			if npc.gaveUp then
				label.Text = string.format("%s\n%s", npc.name or "?", Loc.get("AUCTION_OUT"))
				label.TextColor3 = Config.UI.COLORS.TextDim
			else
				local tag = archetypeText(npc)
				local text = npc.name or "?"
				if tag ~= "" then
					text = string.format("%s\n%s", text, tag)
				end
				label.Text = text
				label.TextColor3 = Config.UI.COLORS.Npc
			end
			mountNpcViewport(elements, index, npc)
			local npcKey = npc.npcId or ("slot_" .. tostring(index))
	if npc.hasBid and not npcAuctionPlayed[npcKey] then
		npcAuctionPlayed[npcKey] = true
				local handle = npcViewports[index]
				if handle ~= nil then
					handle.setAction("auction")
				end
			end
			npcHadBid[index] = npc.hasBid == true
		else
			label.Visible = false
		end
	end

	elements.bidCountLabel.Text = Loc.get("AUCTION_BIDS_COUNT", { tostring(room.bidCount or 0) })
	-- 倒计时提示音：最后 10 秒每秒一声，最后 3 秒换成更急促的
	local secs = math.floor(room.bidTimeLeft or 0)
	if secs ~= lastTickSecond and secs > 0 and secs <= 10 then
		lastTickSecond = secs
		if secs <= 3 then
			SoundManager.play("CountdownUrgent", 0.9)
		else
			SoundManager.play("CountdownTick", 0.7)
		end
	end

	-- 被超越：上一次自己领先、这一次不是了
	if wasLocalHighest and not room.isLocalPlayerHighest and (room.bidCount or 0) > 0 then
		SoundManager.play("BidOutbid", 0.85)
		playAction("surprised")
	end
	if room.phase == "HaulSelection" then
		playAction("win")
	end
	wasLocalHighest = room.isLocalPlayerHighest == true
	renderFeed(elements)
end

local function submit(amount, elements)
	local now = os.clock()
	if now - lastBidAt < (Config.Security.BID_MIN_INTERVAL or 1.0) then
		elements.statusLabel.Text = Loc.get("AUCTION_TOO_FAST")
		return
	end
	amount = math.floor(tonumber(amount) or 0)
	-- 客户端保险：别人刚出价、房间数据还没推过来时（竞态），就地抬到当前最小有效价，
	-- 免得服务端直接回 IncrementTooLow
	local nextBid = getNextValidBid(PlayerState.room)
	if amount < nextBid then
		amount = nextBid
		pendingAmount = nextBid
		inputDirty = false
		renderBidCta(elements)
	end
	if amount <= 0 then
		elements.statusLabel.Text = Loc.get("TOAST_INVALID")
		return
	end
	lastBidAt = now
	pendingAmount = amount
	elements.statusLabel.Text = ""
	playAction("auction", true)
	Net.fireServer("SubmitBid", { amount = amount })
end

function AuctionPage.onRegistered(frame, elements)
	AuctionPage.frame = frame
	AuctionPage.elements = elements

	-- 提交一律走 pendingAmount（= 屏幕上显示的那个数），永远不再读输入框原文
	elements.bidButton.MouseButton1Click:Connect(function()
		submit(pendingAmount, elements)
	end)
	elements.bidInput.FocusLost:Connect(function(enterPressed)
		if enterPressed then submit(pendingAmount, elements) end
	end)

	-- 输入框降级成「可选覆盖」：只接受纯数字、最长 12 位；有效才接管 pendingAmount
	elements.bidInput:GetPropertyChangedSignal("Text"):Connect(function()
		local digits = string.gsub(elements.bidInput.Text, "%D", "")
		if #digits > 12 then
			digits = string.sub(digits, 1, 12)
		end
		-- 只在确实需要清洗时回写；第二次进来 digits == Text，所以不会无限递归
		if digits ~= elements.bidInput.Text then
			elements.bidInput.Text = digits
		end
		local nextBid = getNextValidBid(PlayerState.room)
		local value = tonumber(digits)
		if value ~= nil and value >= nextBid then
			inputDirty = true
			pendingAmount = math.floor(value)
		else
			-- 清空 / 不够最小加价 / 非数字 → 放弃覆盖，回到房间给的最小有效价
			inputDirty = false
			pendingAmount = nextBid
		end
		renderBidCta(elements)
	end)

	for _, quick in ipairs(elements.quickButtons) do
		quick.button.MouseButton1Click:Connect(function()
			local room = PlayerState.room
			if room == nil then return end
			local nextBid = getNextValidBid(room)
			local base = math.max(0, math.floor(tonumber(room.highestBid) or 0))
			if quick.delta == 0 then
				-- MIN 档 = 当前最小有效价（原来是 base + BID_INCREMENT，必然被拒）
				pendingAmount = nextBid
			else
				pendingAmount = math.max(nextBid, base + quick.delta)
			end
			inputDirty = false
			renderBidCta(elements)
			submit(pendingAmount, elements)
		end)
	end
	elements.leaveButton.MouseButton1Click:Connect(function()
		local roomId = PlayerState.localPlayer.roomId
		if roomId then Net.fireServer("LeaveRoom", { roomId = roomId }) end
	end)

	table.insert(connections, PlayerState.subscribe("room", function()
		render(elements)
	end))
	table.insert(connections, PlayerState.subscribe("feed", function()
		renderFeed(elements)
	end))
	-- #32 / Q11：4 秒淡出必须有人定时重绘 —— 房间静默时没有 room 事件，
	-- 最后一行会一直挂在面板上（渲染本身只改 3 个 label 的 Text/Transparency）
	table.insert(connections, RunService.Heartbeat:Connect(function()
		if not feedVisible then return end
		local feed = PlayerState.feed
		if feed == nil or #feed == 0 then return end
		renderFeed(elements)
	end))
end

function AuctionPage.onShow(frame, elements)
	AuctionPage.elements = elements
	feedVisible = true
	lastBidAt = 0
	lastTickSecond = -1
	wasLocalHighest = false
	-- 重新进房时动作状态必须归零，否则 win / surprised 这类一次性动作不会再播
	lastAction = "idle"
	elements.statusLabel.Text = ""
	-- 重新进房：输入覆盖状态与金额真源一起归零，交给 render 重新推导
	inputDirty = false
	pendingAmount = 0
	elements.bidInput.Text = ""
	clearNpcViewports()
	mountViewport(elements)
	render(elements)
end

function AuctionPage.onHide()
	feedVisible = false
	inputDirty = false
	clearNpcViewports()
	if viewport ~= nil then
		viewport.destroy()
		viewport = nil
	end
	lastAction = "idle"
end

return AuctionPage
