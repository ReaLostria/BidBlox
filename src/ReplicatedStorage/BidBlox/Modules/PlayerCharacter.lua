--[[
	PlayerCharacter
	玩家角色身份类。V1 只有数据与接口：头像、称号、被动修正值。
	修正值只在服务端参与计算，客户端只用于展示。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local PlayerCharacter = {}
local PlayerCharacterClass = {}
PlayerCharacterClass.__index = PlayerCharacterClass
PlayerCharacter.Class = PlayerCharacterClass

function PlayerCharacter.new(playerData, definition)
	local self = setmetatable({}, PlayerCharacterClass)
	local def = type(definition) == "table" and definition or {}

	self.playerData = playerData
	self.id = def.id or "default"
	self.name = def.name or "Default Bidder"
	self.title = def.title or ""
	self.icon = def.icon or ""
	self.level = 1

	self.passive = {
		coinMultiplier = 1,
		bidDiscount = 0,
		extraBidTime = 0,
		estimateAccuracy = 0,  -- 影响客户端看到的估价精度（后续可做"鉴宝"玩法）
	}
	if type(def.passive) == "table" then
		for key, value in pairs(def.passive) do
			if Util.isFiniteNumber(value) then
				self.passive[key] = value
			end
		end
	end

	return self
end

--[[ 该角色的最终出价成本（服务端扣款必须走这里）]]
function PlayerCharacterClass:calculateBidCost(rawAmount)
	local amount = math.floor(tonumber(rawAmount) or 0)
	local discount = math.clamp(self.passive.bidDiscount or 0, 0, 0.9)
	return math.max(0, math.floor(amount * (1 - discount)))
end

function PlayerCharacterClass:onAuctionStart()
	print(string.format("BidBlox: Character [%s] onAuctionStart placeholder", self.id))
end

function PlayerCharacterClass:onAuctionEnd()
	print(string.format("BidBlox: Character [%s] onAuctionEnd placeholder", self.id))
end

function PlayerCharacterClass:toClientSnapshot()
	return {
		id = self.id,
		name = self.name,
		title = self.title,
		icon = self.icon,
		level = self.level,
		passive = Util.deepCopy(self.passive),
	}
end

PlayerCharacter.Catalog = {
	{ id = "default", name = "Default Bidder", title = "Newcomer", passive = { coinMultiplier = 1, bidDiscount = 0 } },
	{ id = "negotiator", name = "The Negotiator", title = "Smooth Talker", passive = { coinMultiplier = 1, bidDiscount = 0.05 } },
	{ id = "appraiser", name = "The Appraiser", title = "Sharp Eye", passive = { coinMultiplier = 1, estimateAccuracy = 0.25 } },
}

function PlayerCharacter.fromCatalog(characterId, playerData)
	for _, def in ipairs(PlayerCharacter.Catalog) do
		if def.id == characterId then
			return PlayerCharacter.new(playerData, def)
		end
	end
	return PlayerCharacter.new(playerData, PlayerCharacter.Catalog[1])
end

return PlayerCharacter
