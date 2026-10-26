-- ResultPage：结算（整仓语义）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Net = require(BidBlox:WaitForChild("Util"):WaitForChild("Net"))
local Loc = require(BidBlox:WaitForChild("Util"):WaitForChild("Loc"))
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))
local Config = require(BidBlox:WaitForChild("Config"))
local Quality = require(BidBlox:WaitForChild("Modules"):WaitForChild("Quality"))
local PlayerState = require(BidBlox:WaitForChild("Modules"):WaitForChild("PlayerState"))
local ConfigAssets = require(BidBlox:WaitForChild("ConfigAssets"))
local CharacterViewport = require(BidBlox:WaitForChild("UI"):WaitForChild("CharacterViewport"))

local ResultPage = {}
local connections = {}

local function setValue(label, amount)
	if amount > 0 then
		label.Text = Loc.get("RESULT_PROFIT", { Util.commaFormat(amount) })
		label.TextColor3 = Config.UI.COLORS.Positive
	elseif amount < 0 then
		label.Text = Loc.get("RESULT_LOSS", { Util.commaFormat(math.abs(amount)) })
		label.TextColor3 = Config.UI.COLORS.Negative
	else
		label.Text = Loc.get("RESULT_BREAKEVEN")
		label.TextColor3 = Config.UI.COLORS.TextMuted
	end
end

local charViewport = nil

local function charActionFor(result)
	if result == nil then
		return "idle"
	end
	if result.isLocalWinner == true then
		return "win"
	end
	if result.didBid == true then
		return "lose"
	end
	return "idle"
end

local function mountCharacter(result, elements)
	if elements == nil or elements.charViewport == nil then
		return
	end
	local profile = PlayerState.localPlayer
	local characterId = (profile and profile.characterId) or Config.Characters.DEFAULT_ID
	local entry = nil
	for _, item in ipairs(Config.Characters.LIST) do
		if item.id == characterId then
			entry = item
			break
		end
	end
	local action = charActionFor(result)
	if charViewport == nil then
		charViewport = CharacterViewport.mount(elements.charViewport, {
			frame = elements.charViewport,
			model = (entry and entry.model) or Config.Characters.MODEL_NAME,
			action = action,
			rotate = false,
			characterId = characterId,
			proceduralAuction = entry ~= nil and entry.auctionProcedural == true,
		})
		if elements.charCaption then
			elements.charCaption.Text = entry and Loc.get(entry.nameKey) or ""
		end
	else
		charViewport.setAction(action, 0.2)
	end
end

local function render(result, elements)
	elements = elements or ResultPage.elements
	if result == nil or elements == nil then return end

	local won = result.isLocalWinner == true
	local charged = tonumber(result.localCharged) or 0

	if won then
		elements.outcomeLabel.Text = Loc.get("RESULT_WON")
		elements.outcomeLabel.TextColor3 = Config.UI.COLORS.Positive
	elseif result.winnerKind == "NPC" then
		if result.didBid then
			elements.outcomeLabel.Text = Loc.get("RESULT_LOST")
			elements.outcomeLabel.TextColor3 = Config.UI.COLORS.Negative
		else
			elements.outcomeLabel.Text = Loc.get("RESULT_LOT_LOST")
			elements.outcomeLabel.TextColor3 = Config.UI.COLORS.TextMuted
		end
	else
		elements.outcomeLabel.Text = Loc.get("RESULT_PASSED")
		elements.outcomeLabel.TextColor3 = Config.UI.COLORS.TextMuted
	end

	-- 整仓结算：没有单件品质，用仓库/奖杯图作为主体
	local tileColor = won and Config.UI.COLORS.Positive or Config.UI.COLORS.SurfaceAlt
	elements.qualityTile.BackgroundColor3 = tileColor
	local outcomeImage = won and ConfigAssets.UI.Trophy or ConfigAssets.UI.Crate
	if elements.outcomeIcon and outcomeImage then
		elements.outcomeIcon.Image = outcomeImage
		elements.outcomeIcon.Visible = true
		elements.initialLabel.Visible = false
	else
		elements.outcomeIcon.Visible = false
		elements.initialLabel.Text = "W"
		elements.initialLabel.Visible = true
	end
	elements.qualityText.Text = Loc.get("WAREHOUSE_TITLE")
	elements.qualityText.TextColor3 = won and Config.UI.COLORS.Positive or Config.UI.COLORS.TextMuted
	elements.itemName.Text = Loc.get("WAREHOUSE_ITEMS", { tostring(result.itemCount or 0) })

	if won then
		elements.detailLabel.Text = string.format("%s   |   %s",
			Loc.get("HAUL_DONE", { tostring(result.keptCount or 0), tostring(result.discardedCount or 0) }),
			Loc.get("HAUL_VALUE", { Util.commaFormat(result.keptValue or 0) }))
		elements.finalPriceLabel.Text = Loc.get("RESULT_PAID", { Util.commaFormat(charged) })
		elements.profitPill.Visible = true
		setValue(elements.profitText, (result.keptValue or 0) - charged)
		elements.chargeLabel.Text = Loc.get("RESULT_ADDED")
		elements.chargeLabel.TextColor3 = Config.UI.COLORS.Positive
	else
		elements.detailLabel.Text = string.format("%s   |   %s",
			Loc.get("WAREHOUSE_ITEMS", { tostring(result.itemCount or 0) }),
			Loc.get("HAUL_VALUE", { Util.commaFormat(result.totalValue or 0) }))
		elements.finalPriceLabel.Text = Loc.get("RESULT_FINAL", { Util.commaFormat(result.highestBid or 0) })
		elements.profitPill.Visible = false
		elements.chargeLabel.Text = Loc.get("RESULT_NO_CHARGE")
		elements.chargeLabel.TextColor3 = Config.UI.COLORS.TextMuted
	end

	if (result.xpGained or 0) > 0 then
		if result.leveledUp then
			elements.xpLabel.Text = string.format("%s   |   %s",
				Loc.get("RESULT_XP", { tostring(result.xpGained) }),
				Loc.get("RESULT_LEVELUP", { tostring(result.newLevel or 0) }))
			elements.xpLabel.TextColor3 = Config.UI.COLORS.Accent
		else
			elements.xpLabel.Text = Loc.get("RESULT_XP", { tostring(result.xpGained) })
			elements.xpLabel.TextColor3 = Config.UI.COLORS.AccentAlt
		end
	else
		elements.xpLabel.Text = ""
	end

	mountCharacter(result, elements)
end

function ResultPage.onRegistered(frame, elements)
	ResultPage.frame = frame
	ResultPage.elements = elements

	elements.backRoomButton.MouseButton1Click:Connect(function()
		local room = PlayerState.room
		if room and PlayerState.localPlayer.roomId then
			PlayerState.requestView("RoomWaiting")
		else
			PlayerState.requestView("Rooms")
		end
	end)
	elements.backMenuButton.MouseButton1Click:Connect(function()
		local roomId = PlayerState.localPlayer.roomId
		if roomId and PlayerState.room then
			Net.fireServer("LeaveRoom", { roomId = roomId })
		else
			PlayerState.requestView("Lobby")
		end
	end)

	table.insert(connections, PlayerState.subscribe("result", function(result)
		render(result, elements)
	end))
end

function ResultPage.onShow(frame, elements)
	ResultPage.elements = elements
	if PlayerState.result then render(PlayerState.result, elements) end
end
function ResultPage.onHide()
	if charViewport then
		charViewport.destroy()
		charViewport = nil
	end
end

return ResultPage
