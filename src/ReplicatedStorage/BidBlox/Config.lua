--[[
	Config
	《Bid Blox》全局配置表（仅静态配置，绝不放服务端权威逻辑）

	V2（0.0.1 Beta）新增：7 级品质、Garage Tier 房间与时间限制、玩家等级与幸运值、
	物品容量与完整度、商城升级曲线、音效与设置项。

	数值调整集中在这一处：做经济平衡时只改本文件。
]]

local Config = {}

-- ===== 版本 =====
Config.VERSION = "0.0.1 Beta"
Config.VERSION_STAGE = "Beta"
Config.GAME_NAME = "BID BLOX"
Config.SAVE_SCHEMA_VERSION = 4   -- V2 存档结构（新增 level/xp/settings/slots）

-- ===== 品质（Quality）=====
-- 由低到高。颜色为提示词指定值，UI 与物品边框统一取这里。
Config.Quality = {
	-- B3：Mythic 退出可 roll 序列（COLORS / WEIGHT / DROP_TABLE 里的条目保留，不要删）
	ORDER = { "Waste", "Common", "Uncommon", "Rare", "Epic", "Legendary" },
	COLORS = {
		Waste     = Color3.fromRGB(0x48, 0x32, 0x15),  -- #483215 棕
		Common    = Color3.fromRGB(0xFF, 0xFF, 0xFF),  -- #FFFFFF 白
		Uncommon  = Color3.fromRGB(0x2E, 0xCC, 0x40),  -- #2ECC40 绿
		Rare      = Color3.fromRGB(0x00, 0x74, 0xD9),  -- #0074D9 蓝
		Epic      = Color3.fromRGB(0xB1, 0x0D, 0xC9),  -- #B10DC9 紫
		Legendary = Color3.fromRGB(0xFF, 0xE7, 0x0E),  -- #FFE70E 金
		Mythic    = Color3.fromRGB(0xFF, 0x00, 0x00),  -- #FF0000 红
	},
	-- 品质权重（用于经验/容量等派生数值，数值越高越稀有）
	WEIGHT = {
		Waste = 1, Common = 2, Uncommon = 4, Rare = 8, Epic = 16, Legendary = 32, Mythic = 64,
	},
}

-- ===== 各档房间的品质掉率（百分比，和 = 100）=====
-- 提示词给定分布；Mythic 预留给更高档房间，当前 Tier1~3 均为 0。
-- B3 调整：
--   Tier1  Waste 40% → 25%，多出的 15% 均分给 Common / Uncommon（总和仍 100）
--   Tier3  Epic 3% / Legendary 0.5%，其余权重按原比例缩放（总和仍 100）
Config.Quality.DROP_TABLE = {
	[1] = { Waste = 25, Common = 42.5, Uncommon = 27.5, Rare = 5,  Epic = 0, Legendary = 0.00, Mythic = 0 },
	[2] = { Waste = 25, Common = 30,   Uncommon = 30,   Rare = 15, Epic = 0, Legendary = 0.00, Mythic = 0 },
	[3] = { Waste = 14.62, Common = 33.14, Uncommon = 24.37, Rare = 24.37, Epic = 3, Legendary = 0.5, Mythic = 0 },
}

-- ===== 物品完整度 =====
-- 最终价格 = 基础价格 * (完整度 / 100)
Config.Integrity = {
	MIN = 1,          -- 最低 1%
	MAX = 100,        -- 最高 100%
	DEFAULT = 75,     -- 基础默认值
	-- 幸运值把随机结果往高处推的强度（每 1% 幸运提升多少上限权重）
	LUCK_INFLUENCE = 1.0,
}

-- ===== 经济 =====
Config.Economy = {
	STARTING_COINS = 5000,
	MAX_COINS = 1000000000,
	MIN_BID_AMOUNT = 1,
	MAX_BID_AMOUNT = 1000000000,
	BID_INCREMENT = 10,
	NPC_RAISE_RATIO = 0.05,
	NPC_RAISE_MIN = 10,
	NPC_RAISE_MAX = 500,
	SELL_REFUND_RATIO = 0.85,
	SELL_BATCH_MAX = 50,   -- 卖给系统返还市场价值的比例
	-- B2：败局补偿（房间结算失败时给败方）
	LOSS_XP = 5,                 -- 输掉一轮也保底给的经验
	LOSS_FEE_REFUND_RATIO = 0.4, -- 退还房费的比例（结算时向下取整）
	-- 中标预留（单点校验）：中标后把 pendingPayment 从"可花费余额"里圈走，
	-- 清点窗口内任何 spendCoins 都碰不到这笔钱（不再需要逐 Remote 白名单）。
	-- false = 一键回退旧语义（不预留、不释放，只保留 resolveBid 的余额校验）。
	RESERVE_COINS_ENABLED = true,
	-- 批 7：NPC 拟人化出价（所有数值集中在这里，逻辑里不硬编码）
	NPC_THINK_MIN = 1.2,          -- 每次决策的思考时间下限（秒）
	NPC_THINK_MAX = 3.5,          -- 每次决策的思考时间上限（秒）
	NPC_RAISE_PCT_MIN = 0.04,     -- 加价 = 当前最高价 * 4% ~ 9%
	NPC_RAISE_PCT_MAX = 0.09,
	NPC_HESITATE_CHANCE = 0.15,   -- 犹豫概率：这一轮不出价，延迟一轮
	NPC_VARIANCE_MIN = 0.9,       -- 每个 NPC 的个体差异系数下限
	NPC_VARIANCE_MAX = 1.1,       -- 每个 NPC 的个体差异系数上限
	-- 三种性格：ceilingFactor 是上限系数（0.98~1.15，最终仍被 MAX_PRICE_RATIO_MAX=1.15 硬顶截断）
	NPC_PROFILES = {
		aggressive = { label = "Aggressive", ceilingFactor = 1.15, raiseBias = 1.30, thinkBias = 0.80, hesitateScale = 0.50, bidChanceScale = 1.20 },
		patient    = { label = "Patient",    ceilingFactor = 0.98, raiseBias = 0.70, thinkBias = 1.30, hesitateScale = 1.60, bidChanceScale = 0.80 },
		greedy     = { label = "Greedy",     ceilingFactor = 1.08, raiseBias = 1.10, thinkBias = 1.00, hesitateScale = 1.00, bidChanceScale = 1.00 },
	},
}

-- ===== 房间：10 间 Garage =====
Config.Rooms = {
	ROOM_COUNT = 10,            -- 同时存在的房间上限
	MAX_PLAYERS_PER_ROOM = 1,   -- 当前为单机模式：一间房只放一名玩家
	MIN_PLAYERS_TO_START = 1,
	REOPEN_DELAY = 6,
	-- 房间超时后的重建防抖（秒）
	RESPAWN_DELAY_MIN = 3,
	RESPAWN_DELAY_MAX = 10,
}

--[[
	房间档位定义。
	  timeLimit   房间存活时间（秒）：即使没人加入也会倒计时，到点房间消失
	  entryFee    入场费（0 = 免费）
	  npcMin/Max  房内 NPC 竞拍者数量范围（每次建房随机）
	  lotCapacity 本档房间一次刷新的拍品数量上限
	  tierLabel   显示用档位名
]]
Config.Rooms.TIERS = {
	{
		tier = 1,
		name = "Garage Tier 1",
		tierLabel = "Tier 1",
		theme = "bronze",
		timeLimit = 180,        -- 3 分钟
		entryFee = 0,           -- 免费
		npcMin = 1, npcMax = 3,
		-- 仓库网格：8 × 3 = 24 格（物品按 capacity 严格矩形占格）
		gridW = 8, gridH = 3,
		lotCapacity = 24,
	},
	{
		tier = 2,
		name = "Garage Tier 2",
		tierLabel = "Tier 2",
		theme = "silver",
		timeLimit = 300,        -- 5 分钟
		entryFee = 250,         -- 中等档门票，约等于 Tier2 常见拍品成交区间
		npcMin = 2, npcMax = 4,
		-- 仓库网格：9 × 4 = 36 格（物品按 capacity 严格矩形占格）
		gridW = 9, gridH = 4,
		lotCapacity = 36,
	},
	{
		tier = 3,
		name = "Garage Tier 3",
		tierLabel = "Tier 3",
		theme = "gold",
		timeLimit = 420,        -- 7 分钟
		entryFee = 800,         -- 高档门票，对应更高的 Rare/Epic 概率
		npcMin = 3, npcMax = 5,
		-- 仓库网格：12 × 5 = 60 格（物品按 capacity 严格矩形占格）
		gridW = 12, gridH = 5,
		lotCapacity = 60,
	},
}

-- ===== 仓库网格 =====
Config.Warehouse = {
	-- 填充比例：按「占格数」算，而不是按件数
	FILL_MIN = 0.45,
	FILL_MAX = 0.95,
	-- 网格格子之间的间隙（0 = 紧贴，视觉上靠边框区分）
	CELL_GAP = 0,
	-- 格子边框圆角
	CELL_RADIUS = 6,
}

-- ===== 竞拍流程 =====
Config.Auction = {
	-- 单个拍品的竞价时长（秒）：玩家选中一个拍品后开始计时
	BIDDING_DURATION = 25,
	RESULT_DURATION = 10,
	TICK = 0.5,
	EXTEND_ON_LATE_BID = 5,
	EXTEND_BY = 5,
	MAX_EXTENSIONS = 2,
	-- 一次房间刷新里，最多允许多少个拍品同时被竞拍（其余保持待选）
	MAX_CONCURRENT_LOTS = 1,
	-- 拍成后进入"清点阶段"的时长：玩家选择保留/抛弃仓库内物品
	HAUL_DURATION = 45,
}

-- ===== 拍品数量刷新 =====
Config.LotSpawn = {
	MIN_RATIO = 0.35,   -- 最少刷新到容量的 35%
	MAX_RATIO = 1.00,   -- 最多可刷满
	SORT_BY_QUALITY = true, -- true：高品质排在前面
}

-- ===== NPC 竞拍行为 =====
Config.Npc = {
	-- 出价防抖：NPC 两次出价之间的最小间隔（避免"抢着出价"影响体验）
	MIN_BID_INTERVAL = 1.2,
	MAX_BID_INTERVAL = 4.5,
	URGENCY_WINDOW = 6,
	URGENCY_MULTIPLIER = 0.55,
	-- 出价概率：每次决策只有该概率真的出价，给玩家留出机会
	BID_CHANCE = 0.55,
	GIVE_UP_CHANCE = 0.15,
	-- 最高出价上限：不超过物品【基础价格】的 105% ~ 115%
	MAX_PRICE_RATIO_MIN = 1.05,
	MAX_PRICE_RATIO_MAX = 1.15,
	-- 绝对硬上限：无论性格 / 幸运值 / 以后怎么调 MAX_PRICE_RATIO_MAX，NPC 出价都不得超过这个系数
	HARD_PRICE_RATIO_MAX = 1.15,
}

-- ===== 玩家等级与幸运值 =====
Config.Levels = {
	MAX_DISPLAY_LEVEL = 999,
	-- 升级所需 XP：floor(100 * 1.5^(level-1))
	XP_BASE = 100,
	XP_GROWTH = 1.5,
	-- 每级提供的幸运值百分比
	LUCK_PER_LEVEL = 2,
	MAX_LUCK = 50,          -- 幸运值上限（%），避免高等级碾压概率表
	-- 成功拍出拍品获得的 XP（按房间档位）
	-- B3：整体 +50%（向上取整）—— 10/20/35 → 15/30/53
	XP_REWARD = { [1] = 15, [2] = 30, [3] = 53 },
}

-- ===== 物品栏与商城升级 =====
Config.Inventory = {
	BASE_SLOTS = 20,        -- 新玩家初始格子数
	UPGRADE_SLOTS = 5,
	UPGRADE_BULK_MAX = 5,
	SELL_BATCH_MAX = 50,      -- 每次升级增加的格子数
	-- 升级价格：base * multiplier^level（指数递增）
	UPGRADE_BASE_COST = 10000,
	-- #5：1.6^n 在第 25 级 = 1.27e9 > MAX_COINS，且累计花费在 140 格就超过 1e9，
	-- 玩家会遇到"永远买不起的下一级"。倍率降到 1.45，并用 MAX_UPGRADE_LEVEL 显式封顶。
	UPGRADE_COST_MULTIPLIER = 1.45,
	MAX_UPGRADE_LEVEL = 20,   -- 20 级 * 5 格 + 基础 20 = 120 格上限（UI 显示 MAX）
	MAX_SLOTS = 100000,       -- 存档读档的绝对硬顶，实际由 MAX_UPGRADE_LEVEL 约束
	SELL_REFUND_RATIO = 0.85,
}

-- ===== 商城 =====
Config.Shop = {
	-- 各子模块状态：open=已实现 / soon=即将推出
	MODULES = {
		-- 左侧标签页；upgrade 为目前唯一可购买项
		{ id = "inventory",   nameKey = "SHOP_TAB_INVENTORY",   descKey = "SHOP_TAB_INVENTORY_DESC",   status = "open" },
		{ id = "gamepasses",  nameKey = "SHOP_TAB_GAMEPASSES",  descKey = "SHOP_TAB_GAMEPASSES_DESC",  status = "soon" },
		{ id = "coins",       nameKey = "SHOP_TAB_COINS",       descKey = "SHOP_TAB_COINS_DESC",       status = "soon" },
		{ id = "titles",      nameKey = "SHOP_TAB_TITLES",      descKey = "SHOP_TAB_TITLES_DESC",      status = "soon" },
		{ id = "characters",  nameKey = "SHOP_TAB_CHARACTERS",  descKey = "SHOP_TAB_CHARACTERS_DESC",  status = "soon" },
	},
}

-- ===== 角色 =====
Config.Characters = {
	-- Bacon Hair 为默认角色模型；所有玩家共用一个实例
	DEFAULT_ID = "bacon_hair",
	MODEL_NAME = "BaconHair",
	RENDER_DISTANCE = 12,
	ROTATE_SPEED = 0.32,
		FRONT_HOLD = 1.0,
	-- 可选角色：locked 的角色点击只弹预览，不可装备（Noob 后续用金币购买）
	LIST = {
		{ id = "bacon_hair", model = "BaconHair", nameKey = "CHARACTER_BACON_NAME", descKey = "CHARACTER_BACON_DESC", locked = false },
		{ id = "noob", model = "Noob", nameKey = "CHARACTER_NOOB_NAME", descKey = "CHARACTER_NOOB_DESC", locked = true, auctionProcedural = true },
		{ id = "doge", model = "Doge", nameKey = "CHARACTER_DOGE_NAME", descKey = "CHARACTER_DOGE_DESC", locked = true, auctionProcedural = true },
		{ id = "guest", model = "Guest", nameKey = "CHARACTER_GUEST_NAME", descKey = "CHARACTER_GUEST_DESC", locked = true, auctionProcedural = true },
		{ id = "builder", model = "Builder", nameKey = "CHARACTER_BUILDER_NAME", descKey = "CHARACTER_BUILDER_DESC", locked = true, auctionProcedural = true }
	},
	-- 官方 R6 动画资产（AssetTypeId=24，已逐个验证存在）
	ACTIONS = {
		idle = { assetId = "rbxassetid://180435571", looped = true },
		wave = { assetId = "rbxassetid://128777973", looped = false },
		auction = { assetId = "rbxassetid://128853357", looped = false },
		win = { assetId = "rbxassetid://182435998", looped = true },
		lose = { assetId = "rbxassetid://129423131", looped = true },
		surprised = { assetId = "rbxassetid://125750702", looped = false },
	},
}

-- ===== 交易服务器 =====
Config.TradeServer = {
	-- 后期改为 TeleportService 传送；先预留目标 placeId
	TARGET_PLACE_ID = 0,
	STATUS = "soon",
}

-- ===== 兑换码 =====
Config.Redeem = {
	-- 预留兑换码表；当前为空（功能已实现，暂无可用码）
	CODES = {},
}

-- ===== 音效 =====
Config.Audio = {
	SFX_VOLUME = 0.7,
	MUSIC_VOLUME = 0.5,
	FADE_TIME = 0.4,
	-- 占位音效清单：SoundId 留空 = "暂无素材"。
	-- 空字符串不会触发资源加载，因此不会在 Output 里刷 "asset not found"。
	-- 后期拿到真实音频，把这里换成 "rbxassetid://<id>" 即可，代码无需改动。
	SFX = {
		ButtonClick     = "rbxassetid://15675059323",
		UIHover         = "rbxassetid://139719503904449",
		PanelOpen       = "rbxassetid://15675012262",
		PanelClose      = "rbxassetid://15675028888",
		RoomJoin        = "rbxassetid://15674975792",
		RoomLeave       = "rbxassetid://15675028888",
		AuctionStart    = "rbxassetid://15674975792",
		BidPlaced       = "rbxassetid://15675059323",
		BidOutbid       = "rbxassetid://87437544236708",
		BidRejected     = "rbxasset://sounds/switch.wav",
		CountdownTick   = "rbxassetid://15675059323",
		CountdownUrgent = "rbxassetid://15675059323",
		AuctionWin      = "rbxassetid://112485797063762",
		AuctionLose     = "rbxassetid://15675012262",
		CoinEarn        = "rbxassetid://113730061669739",
		LevelUp         = "rbxassetid://112485797063762",
		UIError         = "rbxasset://sounds/switch.wav",
		Error           = "rbxasset://sounds/switch.wav",
		UIToggle        = "rbxassetid://87437544236708",
		SlotReveal      = "rbxassetid://15675012262",
		ItemCollect     = "rbxassetid://113730061669739",
		HaulConfirm     = "rbxassetid://15675059323",
		RareReveal      = "rbxassetid://112485797063762",
	},
}

-- ===== 安全 =====
Config.Security = {
	BID_COOLDOWN = 0.3,
	-- 玩家出价的最小间隔：服务端强制 1 秒（提示词 3g）
	BID_MIN_INTERVAL = 1.0,
	BID_BURST_LIMIT = 4,
	BID_BURST_WINDOW = 3.0,
	ROOM_ACTION_INTERVAL = 0.4,
	INVENTORY_ACTION_INTERVAL = 0.5,
	UI_ACTION_INTERVAL = 0.1,
	MAX_TRUST_SCORE = 100,
	MIN_TRUST_SCORE = 0,
	TRUST_PENALTY = 5,
	SUSPICIOUS_LOG_LIMIT = 50,
	STRICT_MODE = false,
}

-- ===== 加载动画 =====
Config.Loading = {
	MIN_DISPLAY_TIME = 2.4,
	MAX_DISPLAY_TIME = 16,
	FADE_TIME = 0.45,
	TITLE_IN_TIME = 0.9,
	BAR_TWEEN_TIME = 0.3,
	SKIP_AFTER = 1.2,
	-- 加载屏结束后等待玩家数据就绪的最长时间（超时后也进入，但会提示）
	DATA_WAIT_TIMEOUT = 20,
}

-- ===== UI =====
Config.UI = {
	CORNER_RADIUS = UDim.new(0, 12),
	CORNER_RADIUS_SMALL = UDim.new(0, 8),
	STROKE_THICKNESS = 2,
	TWEEN_TIME = 0.25,
	-- 移动端适配
	MIN_TOUCH_SIZE = 44,          -- 最小触摸目标（像素）
	SAFE_MARGIN = 0.02,           -- 屏幕边缘安全边距（Scale）
	MOBILE_ASPECT_THRESHOLD = 1.0,-- 宽高比低于此值视为竖屏手机，切紧凑布局
	-- 出价快捷档位（#31）：MIN = 当前最低加价，其余为固定增量
	-- 注：数值属于经济参数，暂时寄放在 UI 段（Economy 段由另一条线维护）
	BID_INCREMENTS = { 100, 500, 2000 },
	-- 出价流水（#32 / Q11）：3 行、60px 区域、4 秒淡出
	BID_FEED_ROWS = 3,
	BID_FEED_LIFETIME = 4,
	BID_FEED_HEIGHT = 0.071,
	COLORS = {
		Background   = Color3.fromRGB(9, 11, 18),
		BackgroundUp = Color3.fromRGB(16, 20, 32),
		Surface      = Color3.fromRGB(20, 24, 36),
		SurfaceAlt   = Color3.fromRGB(28, 33, 48),
		SurfaceHi    = Color3.fromRGB(38, 45, 64),
		Outline      = Color3.fromRGB(48, 56, 78),
		Accent       = Color3.fromRGB(255, 190, 60),
		AccentAlt    = Color3.fromRGB(88, 168, 255),
		Positive     = Color3.fromRGB(72, 214, 138),
		Negative     = Color3.fromRGB(244, 96, 96),
		Warning      = Color3.fromRGB(255, 150, 70),
		Npc          = Color3.fromRGB(186, 140, 255),
		Text         = Color3.fromRGB(240, 244, 252),
		TextMuted    = Color3.fromRGB(146, 158, 182),
		TextDim      = Color3.fromRGB(104, 116, 140),
		Bronze       = Color3.fromRGB(205, 127, 50),
		Silver       = Color3.fromRGB(192, 200, 215),
		Gold         = Color3.fromRGB(255, 200, 70),
	},
}

-- ===== 持久化 =====
Config.Persistence = {
	ENABLED = true,
	DATASTORE_NAME = "BidBlox_PlayerData_v1",
	AUTOSAVE_INTERVAL = 180,
	AUTOSAVE_JITTER = 20,
	SAVE_COALESCE = 2,
	SAVE_ON_AUCTION_END = true,
	SAVE_ON_LEAVE = true,
	SAVE_RETRY_COUNT = 3,
	SAVE_RETRY_DELAY = 2,
	LOAD_RETRY_COUNT = 3,
	LOAD_RETRY_DELAY = 1.5,
	SESSION_LOCK_TIMEOUT = 120,   -- 会话锁 TTL（秒）；离线后最多 120s 别人才能接管
	LOCK_HEARTBEAT = 60,          -- 心跳间隔（秒）：每玩家一个循环续 sessionLockUntil
	ALLOW_OFFLINE_FALLBACK = true,
}

-- ===== 市场与玩家交易（预留）=====
Config.Marketplace = {
	ENABLED = false,
	LISTING_DURATION = 86400,
	MAX_ACTIVE_LISTINGS = 10,
	FEE_RATIO = 0.05,
	MIN_PRICE = 1,
	MAX_PRICE = 100000000,
}

Config.Trading = {
	ENABLED = false,
	MAX_ITEMS_PER_TRADE = 6,
	REQUIRE_CONFIRM_BOTH = true,
	EXPIRY = 60,
	MAX_COINS_PER_TRADE = 10000000,
	MIN_ACCOUNT_AGE = 0,
}

-- ===== 玩家模型 =====
Config.Character = {
	-- 方案 B：锁定模型位置并禁用移动控件（不删除模型，保留 CharacterAdded 链路）
	FREEZE_MODEL = true,
	PLATFORM_STAND = true,
	TRANSPARENCY = 0.35,      -- 模型半透明，弱化存在感又不完全消失
}

-- 测试账号配置已移至 ServerStorage.BidBlox.ServerConfig（客户端不可见）

Config.Localization = {
	DEFAULT_LANGUAGE = "en",
	SUPPORTED_LANGUAGES = { "en" },
}

-- 3D 物品模型（FBX 导入到 ItemModels 文件夹，破损版命名为 <id>__worn）
Config.Items = {
	MODELS_FOLDER = "ItemModels",
	BROKEN_THRESHOLD = 30,
	PLACEHOLDER_MODEL = "placeholder",
}

return Config


