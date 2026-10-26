--[[
	TestData
	测试数据配置表（提示词"测试数据"要求）。

	目的：在 Studio 里调试时无需手工造数据即可验证各系统。
	包含：示例 NPC 名称、示例物品（各品质/价格/完整度）、示例房间配置。

	注意：本模块只提供"数据"，不参与任何权威逻辑。
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local BidBlox = ReplicatedStorage:WaitForChild("BidBlox")
local Config = require(BidBlox:WaitForChild("Config"))

local TestData = {}

--[[ 示例 NPC 名字池（NpcBidder 也使用同一份风格）]]
TestData.NPC_NAMES = {
	"Marco", "Vera", "Dmitri", "Lucia", "Kenji", "Adele",
	"Rufus", "Nadia", "Otto", "Priya", "Salvo", "Ingrid",
	"Tobias", "Camille", "Hassan", "Bianca", "Yuri", "Maren",
}

--[[
	示例物品：每档品质各一件，覆盖"低完整度 / 默认完整度 / 高完整度"三种情况。
	用于物品栏 UI、结算页、容量计算的快速验证。
]]
TestData.SAMPLE_ITEMS = {
	{ itemId = "rusted_spoon",       quality = "Waste",     basePrice = 30,    integrity = 22,  capacity = 1 },
	{ itemId = "wooden_crate",       quality = "Common",    basePrice = 200,   integrity = 75,  capacity = 5 },
	{ itemId = "silver_ring",        quality = "Uncommon",  basePrice = 800,   integrity = 91,  capacity = 1 },
	{ itemId = "crystal_orb",        quality = "Rare",      basePrice = 5000,  integrity = 14,  capacity = 3 },
	{ itemId = "thunder_hammer",     quality = "Epic",      basePrice = 15200, integrity = 88,  capacity = 6 },
	{ itemId = "timekeepers_watch",  quality = "Legendary", basePrice = 68400, integrity = 100, capacity = 1 },
}

--[[ 示例房间：直接取 Config 定义，便于测试时断言 ]]
function TestData.getSampleRooms()
	return Config.Rooms.TIERS
end

--[[ 生成一条示例物品栏 payload（用于本地调试入栏）]]
function TestData.makeSampleStack(index)
	local sample = TestData.SAMPLE_ITEMS[index]
	if sample == nil then
		return nil
	end
	return {
		itemId = sample.itemId,
		name = sample.itemId,
		quality = sample.quality,
		basePrice = sample.basePrice,
		finalPrice = math.floor(sample.basePrice * (sample.integrity / 100)),
		integrity = sample.integrity,
		capacity = sample.capacity,
		paidPrice = math.floor(sample.basePrice * 0.8),
		source = "TestData",
	}
end

--[[ 自检：确保测试数据与配置一致（不抛错，只返回问题列表）]]
function TestData.validate()
	local problems = {}
	if #TestData.SAMPLE_ITEMS == 0 then
		table.insert(problems, "SAMPLE_ITEMS is empty")
	end
	if #Config.Rooms.TIERS ~= 3 then
		table.insert(problems, "expected 3 room tiers")
	end
	if Config.Rooms.ROOM_COUNT < #Config.Rooms.TIERS then
		table.insert(problems, "ROOM_COUNT smaller than tier count")
	end
	if Config.Inventory.BASE_SLOTS < 10 then
		table.insert(problems, "BASE_SLOTS too small for tier-1 lots")
	end
	return problems
end

return TestData
