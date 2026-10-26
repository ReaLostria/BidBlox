-- CharacterPage：角色列表 + 预览
-- 角色拥有制（批 5）：chip 条只显示 ownedCharacters 里的角色，未拥有角色不出现；
-- 购买入口在商店的 Characters 标签页（本轮仅前端占位，购买后只解锁、不自动装备）。
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Config = require(BidBlox:WaitForChild("Config"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local CharacterViewport = require(BidBlox:WaitForChild("UI"):WaitForChild("CharacterViewport"))
local UIManager = require(BidBlox:WaitForChild("UI"):WaitForChild("UIManager"))

local CharacterPage = {}
local viewport = nil
local selectedId = nil

local function entryFor(id)
	for _, entry in ipairs(Config.Characters.LIST) do
		if entry.id == id then
			return entry
		end
	end
	return Config.Characters.LIST[1]
end

local function equippedId()
	local player = PlayerState.localPlayer
	return (player and player.characterId) or Config.Characters.DEFAULT_ID
end

--[[ 快照还没到（player.ownedCharacters == nil）时按默认角色渲染，避免 chip 条整条消失 ]]
local function ownedMap()
	local player = PlayerState.localPlayer
	local owned = player and player.ownedCharacters
	if type(owned) ~= "table" then
		return { [Config.Characters.DEFAULT_ID] = true }
	end
	return owned
end

local function isOwned(id)
	return ownedMap()[id] == true
end

--[[ 只排已拥有的 chip，并按可见数量重新居中（未拥有角色完全不出现）]]
local function paintChipLayout(elements)
	local owned = ownedMap()
	local visible = {}
	for _, entry in ipairs(Config.Characters.LIST) do
		local button = elements.charChips[entry.id]
		if button ~= nil then
			local isVisible = owned[entry.id] == true
			button.Visible = isVisible
			if isVisible then
				table.insert(visible, entry.id)
			end
		end
	end

	local chipW = elements.charChipWidth or 0.175
	local gap = elements.charChipGap or 0.012
	local top = elements.charChipTop or 0
	local total = #visible * chipW + math.max(0, #visible - 1) * gap
	for index, id in ipairs(visible) do
		local button = elements.charChips[id]
		if button ~= nil then
			button.Position = UDim2.new(0.5 - total / 2 + (index - 1) * (chipW + gap), 0, top, 0)
		end
	end
	return visible
end

local function paintChips(elements)
	local owned = ownedMap()
	paintChipLayout(elements)
	for id, button in pairs(elements.charChips) do
		local isSelected = id == selectedId
		local isEquipped = id == equippedId() and owned[id] == true
		button.BackgroundColor3 = isSelected and Config.UI.COLORS.SurfaceHi or Config.UI.COLORS.Surface
		if isEquipped then
			button.TextColor3 = Config.UI.COLORS.Positive
		elseif owned[id] ~= true then
			button.TextColor3 = Config.UI.COLORS.TextDim
		else
			button.TextColor3 = Config.UI.COLORS.Text
		end
	end
end

local function firstOwnedId()
	local owned = ownedMap()
	for _, entry in ipairs(Config.Characters.LIST) do
		if owned[entry.id] == true then
			return entry.id
		end
	end
	return Config.Characters.DEFAULT_ID
end

local function showEntry(elements, id)
	-- 已装备 / 选中的角色必须仍被拥有，否则回退到第一个已拥有角色
	if not isOwned(id) then
		id = firstOwnedId()
	end
	selectedId = id
	local entry = entryFor(id)
	local player = PlayerState.localPlayer
	local inv = player and player.inventory

	if viewport ~= nil then
		viewport.destroy()
		viewport = nil
	end
	viewport = CharacterViewport.mount(elements.characterViewport, {
		frame = elements.characterViewport,
		model = entry.model,
		action = "wave",
		rotate = false,
		characterId = entry.id,
		proceduralAuction = entry.auctionProcedural == true,
	})

	elements.charName.Text = Loc.get(entry.nameKey)
	elements.charDesc.Text = Loc.get(entry.descKey)
	elements.skillLabel.Text = Loc.get("CHAR_SKILL")
	elements.statLevel.Text = Loc.get("HUD_LEVEL", { tostring((player and player.level) or 1) })
	elements.statLuck.Text = Loc.get("VALUE_PERCENT", { tostring(math.floor((player and player.luck) or 0)) })
	elements.statSlots.Text = Loc.get("HUD_SLOTS", {
			tostring(inv and inv.usedSlots or 0),
			tostring(inv and inv.maxSlots or 0),
		})

	local isEquipped = id == equippedId()
	local button = elements.charActionButton
	if isEquipped then
		button.Text = Loc.get("CHAR_EQUIPPED")
		button.TextColor3 = Config.UI.COLORS.Positive
		button.Active = false
		button.AutoButtonColor = false
	elseif not isOwned(id) then
		-- 兜底：未拥有角色不会出现在 chip 条里
		button.Text = Loc.get("CHAR_LOCKED")
		button.TextColor3 = Config.UI.COLORS.TextDim
		button.Active = false
		button.AutoButtonColor = false
	else
		-- #34：已拥有但未装备 —— 原来只有一个死标签，没有任何入口。
		-- 现在给成可点的 EQUIP 按钮（点了提示"即将开放"），
		-- 等服务端装备协议落地后把点击改成 Net.fireServer 即可。
		button.Text = Loc.get("CHAR_EQUIP")
		button.TextColor3 = Config.UI.COLORS.Text
		button.Active = true
		button.AutoButtonColor = true
	end
	paintChips(elements)
end

function CharacterPage.onRegistered(frame, elements)
	CharacterPage.frame = frame
	CharacterPage.elements = elements

	for id, button in pairs(elements.charChips) do
		button.MouseButton1Click:Connect(function()
			if not isOwned(id) then return end
			showEntry(elements, id)
		end)
	end
	-- #34：EQUIP 入口回调（当前只提示，等服务端装备协议）
	elements.charActionButton.MouseButton1Click:Connect(function()
		local id = selectedId
		if id == nil or not isOwned(id) or id == equippedId() then
			return
		end
		UIManager.showHint(Loc.get("CHAR_EQUIP_SOON"))
	end)
	elements.backButton.MouseButton1Click:Connect(function()
		PlayerState.requestView("Lobby")
	end)
end

function CharacterPage.onShow(frame, elements)
	CharacterPage.elements = elements
	local id = equippedId()
	if not isOwned(id) then
		id = firstOwnedId()
	end
	showEntry(elements, id)
end

function CharacterPage.onHide()
	if viewport ~= nil then
		viewport.destroy()
		viewport = nil
	end
end

return CharacterPage
