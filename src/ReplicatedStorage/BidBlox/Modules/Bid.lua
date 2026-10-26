--[[
	Bid
	出价记录。每一条都是服务端接受出价后创建的不可变记录。
	用于：出价流水展示、结算判定、异常出价审计。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local Bid = {}
local BidClass = {}
BidClass.__index = BidClass
Bid.Class = BidClass

Bid.Sources = {
	Player = "Player",
	NPC = "NPC",
	System = "System",
}

--[[
	payload: { roundId, roomId, bidderUserId, bidderName, bidderKind, amount, itemId, source, metadata }
	amount 必须为有限正整数，否则返回 nil + 原因
]]
function Bid.new(payload)
	local data = type(payload) == "table" and payload or {}

	local amount = tonumber(data.amount)
	if not Util.isFiniteNumber(amount) or amount <= 0 then
		return nil, "InvalidAmount"
	end

	local self = setmetatable({}, BidClass)
	self.roundId = tonumber(data.roundId) or 0
	self.roomId = tostring(data.roomId or "")
	self.bidderUserId = tonumber(data.bidderUserId) or 0
	self.bidderName = tostring(data.bidderName or "Unknown")
	self.bidderKind = data.bidderKind or "Player"    -- Player / NPC
	self.amount = math.floor(amount)
	self.source = Bid.Sources[data.source or "Player"] and (data.source or "Player") or "Player"
	self.itemId = tostring(data.itemId or "")
	self.clock = os.clock()
	self.timestamp = os.time()
	self.metadata = Util.deepCopy(data.metadata) or {}

	return self
end

--[[ 下发客户端的出价流水条目 ]]
function BidClass:toClientSnapshot()
	return {
		roundId = self.roundId,
		bidderUserId = self.bidderUserId,
		bidderName = self.bidderName,
		bidderKind = self.bidderKind,
		amount = self.amount,
		itemId = self.itemId,
	}
end

--[[ 判断 self 是否高于 other（平局时先出价者保留领先）]]
function BidClass:isHigherThan(other)
	if type(other) ~= "table" or not Util.isFiniteNumber(other.amount) then
		return true
	end
	return self.amount > other.amount
end

return Bid
