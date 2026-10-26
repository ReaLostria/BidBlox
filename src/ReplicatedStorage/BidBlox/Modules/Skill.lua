--[[
	Skill
	技能抽象基类：构造函数、生命周期钩子、冷却管理、校验接口。
	V1 不实现具体技能。
	扩展：新建 ModuleScript 继承 Skill.Class，覆写 canActivate / onActivate。
	服务端是唯一允许调用 onActivate 的地方。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Util = require(BidBlox:WaitForChild("Util"):WaitForChild("Util"))

local Skill = {}
local SkillClass = {}
SkillClass.__index = SkillClass
Skill.Class = SkillClass

Skill.Triggers = {
	OnAuctionStart = "OnAuctionStart",
	OnBeforeBid = "OnBeforeBid",
	OnAfterBid = "OnAfterBid",
	OnAuctionEnd = "OnAuctionEnd",
	Manual = "Manual",
}

function Skill.new(definition, owner)
	local self = setmetatable({}, SkillClass)
	local def = type(definition) == "table" and definition or {}

	self.id = def.id or "unknown_skill"
	self.name = def.name or "Unknown Skill"
	self.description = def.description or ""
	self.cooldown = Util.isFiniteNumber(def.cooldown) and math.max(0, def.cooldown) or 0
	self.duration = Util.isFiniteNumber(def.duration) and math.max(0, def.duration) or 0
	self.trigger = Skill.Triggers[def.trigger or "Manual"] and (def.trigger or "Manual") or "Manual"
	self.icon = def.icon or ""

	self.owner = owner
	self.isActive = false
	self.activatedAt = 0
	self.cooldownUntil = 0

	return self
end

function SkillClass:isReady(now)
	return (now or os.clock()) >= self.cooldownUntil
end

function SkillClass:canActivate(context)
	print(string.format("BidBlox: Skill [%s] canActivate placeholder", self.id))
	return false
end

function SkillClass:onActivate(context)
	warn(string.format("BidBlox: TODO - Implement onActivate for skill [%s]", self.id))
	return false
end

function SkillClass:tryActivate(context)
	local now = os.clock()
	if not self:isReady(now) then return false, "OnCooldown" end
	if not self:canActivate(context) then return false, "CannotActivate" end
	local ok = self:onActivate(context)
	if ok then
		self.isActive = true
		self.activatedAt = now
		self.cooldownUntil = now + self.cooldown
	end
	return ok, ok and "Activated" or "Rejected"
end

function SkillClass:deactivate()
	self.isActive = false
	print(string.format("BidBlox: Skill [%s] deactivated", self.id))
end

function SkillClass:onAuctionStart() end
function SkillClass:onBeforeBid() end
function SkillClass:onAfterBid() end
function SkillClass:onAuctionEnd() end

function SkillClass:toClientSnapshot()
	return {
		id = self.id, name = self.name, description = self.description,
		cooldown = self.cooldown, trigger = self.trigger, icon = self.icon,
		isActive = self.isActive, readyAt = self.cooldownUntil,
	}
end

Skill.Catalog = {
	{ id = "quick_snatch", name = "Quick Snatch", description = "Placeholder skill.", cooldown = 15, trigger = "Manual" },
	{ id = "deep_pockets", name = "Deep Pockets", description = "Placeholder skill.", cooldown = 30, trigger = "OnAuctionStart" },
}

function Skill.isValidSkillId(skillId)
	for _, def in ipairs(Skill.Catalog) do
		if def.id == skillId then return true end
	end
	return false
end

return Skill
