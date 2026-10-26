-- ShopPage：商城（左侧标签 + 右侧内容）
-- Characters 标签页 = 卡片网格（正面立绘 / 名字 / 按钮）+ 点击卡片打开详情弹窗。
-- 视口预算（重点）：8 个 ViewportFrame 同时跑会掉帧，卡片视口只挂视野内的，
-- 切走 tab / 关闭页面 / 关闭弹窗时全部销毁（否则 RenderStepped 与动画轨道会一直跑）。
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local UITheme = require(BidBlox:WaitForChild("Util"):WaitForChild("UITheme"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local UIManager = require(BidBlox:WaitForChild("UI"):WaitForChild("UIManager"))
local CharacterViewport = require(BidBlox:WaitForChild("UI"):WaitForChild("CharacterViewport"))

local C = UITheme.Colors
local ShopPage = {}
local connections = {}
local buyCooldown = 0
local activeTab = "inventory"

-- 同时最多 6 个卡片视口（+1 个弹窗视口）：超出的卡片先只显示纯色块，
-- 滚动进视野再挂。预算按列表顺序分配，保证先出现的卡片优先。
local MAX_CARD_VIEWPORTS = 6
-- 卡片边缘进入视口前这么多像素就挂载，滚动时不会看到"突然出现"的空块
local VIEWPORT_MARGIN = 36
-- zoom 越大相机越远：默认 2.6 时角色约占框高 83%，2.45 更近、填得更满
local CARD_ZOOM = 2.45
local DETAIL_ZOOM = 2.45

-- id -> { object = CharacterViewport 句柄, host = 卡片里的 ViewportFrame }
local cardViewports = {}
-- 模型缺失只 warn 一次，避免每次滚动都刷 Output
local mountFailed = {}
-- 弹窗视口：同一角色重复点开不重复 mount
local detailState = { id = nil, viewport = nil, host = nil }
local syncQueued = false

local function upgradeCost(level)
	return math.floor(Config.Inventory.UPGRADE_BASE_COST * (Config.Inventory.UPGRADE_COST_MULTIPLIER ^ math.max(0, level)))
end

local function entryFor(id)
	for _, entry in ipairs(Config.Characters.LIST) do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

local function ownsCharacter(player, id)
	local owned = player and player.ownedCharacters
	return type(owned) == "table" and owned[id] == true
end

local function paintTabs(elements)
	for id, button in pairs(elements.tabButtons) do
		local isActive = id == activeTab
		button.BackgroundColor3 = isActive and C.SurfaceHi or C.Surface
		button.TextColor3 = isActive and C.Text or C.TextDim
	end
end

--[[ ViewportFrame 的 Camera 是 mount 挂上去的子实例，destroy 不会回收它；
	 手动清壳，避免同一张卡片反复挂载时越积越多 ]]
local function clearHost(host)
	if host == nil then return end
	for _, child in ipairs(host:GetChildren()) do
		child:Destroy()
	end
end

local function mountedCardIds()
	local ids = {}
	for id in pairs(cardViewports) do
		table.insert(ids, id)
	end
	return ids
end

local function destroyCardViewport(id)
	local state = cardViewports[id]
	if state == nil then return end
	cardViewports[id] = nil
	state.object.destroy()
	clearHost(state.host)
end

local function destroyAllCardViewports()
	for _, id in ipairs(mountedCardIds()) do
		destroyCardViewport(id)
	end
	cardViewports = {}
end

--[[ 关闭详情：必须 destroy()，否则 RenderStepped 会一直跑（rotate=true 时每帧都在转）]]
local function closeDetail(elements)
	elements = elements or ShopPage.elements
	if elements ~= nil and elements.characterDetail ~= nil then
		elements.characterDetail.overlay.Visible = false
	end
	local state = detailState
	detailState = { id = nil, viewport = nil, host = nil }
	if state.viewport ~= nil then
		state.viewport.destroy()
		clearHost(state.host)
	end
end

-- 从控件往上走到页面根，任一层 Visible=false 就算不可见（tab 切换靠的就是面板 Visible）
local function isShownIn(gui, root)
	local node = gui
	while node ~= nil do
		if node.Visible == false then return false end
		if node == root then return true end
		node = node.Parent
	end
	return false
end

local function cardInView(scroll, card)
	local cardPos = card.root.AbsolutePosition
	local cardSize = card.root.AbsoluteSize
	if cardSize.X <= 0 or cardSize.Y <= 0 then return false end
	local viewPos = scroll.AbsolutePosition
	local viewSize = scroll.AbsoluteSize
	local margin = VIEWPORT_MARGIN
	local overlapX = cardPos.X + cardSize.X >= viewPos.X - margin
		and cardPos.X <= viewPos.X + viewSize.X + margin
	local overlapY = cardPos.Y + cardSize.Y >= viewPos.Y - margin
		and cardPos.Y <= viewPos.Y + viewSize.Y + margin
	return overlapX and overlapY
end

local function syncCardViewports(elements)
	elements = elements or ShopPage.elements
	if elements == nil or elements.page == nil then return end
	local cards = elements.characterCards
	local panel = elements.tabPanels and elements.tabPanels.characters
	local scroll = elements.characterScroll
	if cards == nil or panel == nil or scroll == nil then return end

	if not isShownIn(panel, elements.page) then
		destroyAllCardViewports()
		return
	end

	-- 按列表顺序取前 MAX 个可见卡片；不在允许集合里的视口一律销毁
	local allowed = {}
	local budget = MAX_CARD_VIEWPORTS
	for _, entry in ipairs(Config.Characters.LIST) do
		local card = cards[entry.id]
		if card ~= nil and budget > 0 and cardInView(scroll, card) then
			allowed[entry.id] = true
			budget = budget - 1
		end
	end

	for _, id in ipairs(mountedCardIds()) do
		if allowed[id] ~= true then
			destroyCardViewport(id)
		end
	end

	for _, entry in ipairs(Config.Characters.LIST) do
		local card = cards[entry.id]
		local shouldMount = card ~= nil and allowed[entry.id] == true
		if shouldMount and cardViewports[entry.id] == nil and not mountFailed[entry.id] then
			local viewport = CharacterViewport.mount(card.viewport, {
				frame = card.viewport,
				model = entry.model,
				action = "idle",
				rotate = false, -- 卡片静态：正面，不跑 RenderStepped
				startAngle = 0, -- spin = 0 即正脸
				zoom = CARD_ZOOM,
				characterId = entry.id,
				proceduralAuction = entry.auctionProcedural == true,
			})
			if viewport ~= nil then
				cardViewports[entry.id] = { object = viewport, host = card.viewport }
			else
				mountFailed[entry.id] = true
			end
		end
	end
end

--[[ 合并同一帧内的多次请求（滚动 + 布局 + 数据刷新会一起触发）]]
local function requestSync(elements)
	if elements == nil then elements = ShopPage.elements end
	if elements == nil or syncQueued then return end
	syncQueued = true
	task.defer(function()
		syncQueued = false
		syncCardViewports(elements)
	end)
end

local function paintCard(elements, id)
	local cards = elements.characterCards
	local card = cards and cards[id]
	if card == nil then return end
	local owned = ownsCharacter(PlayerState.localPlayer, id)
	local button = card.button
	card.nameLabel.Text = Loc.get(card.entry.nameKey)
	button.AutoButtonColor = false
	if owned then
		button.Text = Loc.get("SHOP_CHARACTERS_OWNED")
		button.TextColor3 = C.Positive
		button.BackgroundColor3 = C.SurfaceHi
		button.Active = false -- 已拥有：按钮不可点（整卡仍可点开详情）
	else
		button.Text = Loc.get("SHOP_CHARACTERS_SOON")
		button.TextColor3 = C.TextDim
		button.BackgroundColor3 = C.Surface
		button.Active = true -- 视觉禁用，但点得到，只弹即将推出提示
	end
end

local function renderCharacters(elements)
	if elements.characterCards == nil then return end
	for _, entry in ipairs(Config.Characters.LIST) do
		paintCard(elements, entry.id)
	end
end

local function paintDetail(elements, entry)
	local detail = elements.characterDetail
	if detail == nil then return end
	local player = PlayerState.localPlayer
	local inv = player and player.inventory
	local owned = ownsCharacter(player, entry.id)
	local level = (player and player.level) or 1
	local luck = (player and player.luck) or 0
	local usedSlots = (inv and inv.usedSlots) or 0
	local maxSlots = (inv and inv.maxSlots) or 0

	detail.nameLabel.Text = Loc.get(entry.nameKey)
	detail.descLabel.Text = Loc.get(entry.descKey)
	detail.skillLabel.Text = Loc.get("SHOP_CHARACTERS_SKILL")
	detail.skillValue.Text = Loc.get("SHOP_CHARACTERS_SOON")
	detail.statLevel.Text = Loc.get("HUD_LEVEL", { tostring(level) })
	detail.statLuck.Text = Loc.get("VALUE_PERCENT", { tostring(math.floor(luck)) })
	detail.statSlots.Text = Loc.get("HUD_SLOTS", { tostring(usedSlots), tostring(maxSlots) })

	local button = detail.button
	button.AutoButtonColor = false
	button.BackgroundColor3 = C.SurfaceHi
	if owned then
		button.Text = Loc.get("SHOP_CHARACTERS_OWNED")
		button.TextColor3 = C.Positive
		button.Active = false
	else
		button.Text = Loc.get("SHOP_CHARACTERS_SOON")
		button.TextColor3 = C.TextDim
		button.Active = true
	end
end

local function openDetail(elements, id)
	local entry = entryFor(id)
	local detail = elements.characterDetail
	if entry == nil or detail == nil then return end

	-- 同一角色重复点开不重复 mount（WorldModel + 动画轨道都在视口里）
	if detailState.id ~= id or detailState.viewport == nil then
		closeDetail(elements)
		local viewport = CharacterViewport.mount(detail.viewport, {
			frame = detail.viewport,
			model = entry.model,
			action = "idle",
			rotate = true, -- 详情里缓慢自转（仅 1 个视口，可接受）
			zoom = DETAIL_ZOOM,
			characterId = entry.id,
			proceduralAuction = entry.auctionProcedural == true,
		})
		detailState = { id = id, viewport = viewport, host = detail.viewport }
	end

	paintDetail(elements, entry)
	detail.overlay.Visible = true
end

local function activateTab(elements, id)
	if elements.tabPanels[id] == nil then return end
	activeTab = id
	for panelId, panel in pairs(elements.tabPanels) do
		panel.Visible = panelId == id
	end
	paintTabs(elements)
	renderCharacters(elements)

	if id == "characters" then
		requestSync(elements)
	else
		-- 切走 Characters：卡片视口 + 详情视口全部销毁
		destroyAllCardViewports()
		closeDetail(elements)
	end
end

local function render(elements)
	elements = elements or ShopPage.elements
	if elements == nil then return end
	activateTab(elements, activeTab)

	-- 弹窗开着时数据变动（等级 / 槽位 / 拥有状态）也同步刷新
	if detailState.id ~= nil and elements.characterDetail ~= nil and elements.characterDetail.overlay.Visible then
		local detailEntry = entryFor(detailState.id)
		if detailEntry ~= nil then
			paintDetail(elements, detailEntry)
		end
	end

	local button = elements.upgradeButton
	if button == nil or not button:IsDescendantOf(game) then return end
	local player = PlayerState.localPlayer
	local inv = player and player.inventory
	if inv == nil then
		button.Active = false
		button.Text = Loc.get("SHOP_UPGRADE_MAX")
		return
	end

	local level = inv.upgradeLevel or 0
	-- #5：到顶显示 MAX 并置灰，不给"永远买不起但按钮还亮"的状态
	local maxLevel = Config.Inventory.MAX_UPGRADE_LEVEL or math.huge
	if level >= maxLevel then
		elements.upgradeLevel.Text = Loc.get("SHOP_UPGRADE_LEVEL", { tostring(level), tostring(inv.maxSlots or 0) })
		button.Text = Loc.get("SHOP_UPGRADE_MAX")
		button.Active = false
		button.AutoButtonColor = false
		button.BackgroundColor3 = C.SurfaceHi
		button.TextColor3 = C.TextDim
		return
	end

	local cost = upgradeCost(level)
	local coins = player.coins or 0
	local affordable = coins >= cost

	elements.upgradeLevel.Text = Loc.get("SHOP_UPGRADE_LEVEL", { tostring(level), tostring(inv.maxSlots or 0) })
	button.Text = Loc.get("SHOP_UPGRADE_BUY", { Util.commaFormat(cost) })
	button.Active = affordable
	button.AutoButtonColor = affordable
	button.BackgroundColor3 = affordable and C.Gold or C.SurfaceHi
	button.TextColor3 = affordable and C.Background or C.TextDim
end

function ShopPage.onRegistered(frame, elements)
	ShopPage.frame = frame
	ShopPage.elements = elements

	for id, button in pairs(elements.tabButtons) do
		button.MouseButton1Click:Connect(function()
			activateTab(elements, id)
		end)
	end

	-- 卡片：整卡热区打开详情；COMING SOON 按钮只弹提示，OWNED 按钮 Active=false 不可点。
	-- 后续接后端时遵守：购买成功只把 ownedCharacters 置 true，不自动写 characterId（只解锁、不自动装备）。
	if elements.characterCards then
		for id, card in pairs(elements.characterCards) do
			card.hit.MouseButton1Click:Connect(function()
				openDetail(elements, id)
			end)
			card.button.MouseButton1Click:Connect(function()
				if ownsCharacter(PlayerState.localPlayer, id) then return end
				UIManager.showHint(Loc.get("SHOP_COMING_SOON"))
			end)
		end
	end

	local detail = elements.characterDetail
	if detail ~= nil then
		detail.closeButton.MouseButton1Click:Connect(function()
			closeDetail(elements)
		end)
		-- 遮罩只拦输入、不响应关闭（防误触），只有右上角 X 能关
		detail.overlay.Active = true
		detail.button.MouseButton1Click:Connect(function()
			if ownsCharacter(PlayerState.localPlayer, detailState.id) then return end
			UIManager.showHint(Loc.get("SHOP_COMING_SOON"))
		end)
	end

	-- 滚动 / 重排 / 窗口缩放后重算可见卡片
	local scroll = elements.characterScroll
	if scroll ~= nil then
		table.insert(connections, scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			requestSync(elements)
		end))
		table.insert(connections, scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			requestSync(elements)
		end))
		local grid = scroll:FindFirstChildOfClass("UIGridLayout")
		if grid ~= nil then
			table.insert(connections, grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
				requestSync(elements)
			end))
		end
	end

	if elements.upgradeButton then
		elements.upgradeButton.MouseButton1Click:Connect(function()
			local now = os.clock()
			if now < buyCooldown then return end
			buyCooldown = now + 0.8
			Net.fireServer("BuyUpgrade", { upgradeId = "inventory" })
		end)
	end

	elements.backButton.MouseButton1Click:Connect(function()
		PlayerState.requestView("Lobby")
	end)
	table.insert(connections, PlayerState.subscribe("localPlayer", function()
		render(elements)
	end))
end

function ShopPage.onShow(frame, elements)
	ShopPage.elements = elements
	render(elements)
	if activeTab == "characters" then
		-- 页面刚显示时格子还没完成布局，AbsolutePosition 要等一帧才有值
		requestSync(elements)
		task.delay(0.12, function()
			if ShopPage.elements == elements and elements.page ~= nil and elements.page.Visible then
				requestSync(elements)
			end
		end)
	end
end

function ShopPage.onHide()
	destroyAllCardViewports()
	closeDetail()
end

return ShopPage
