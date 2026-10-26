--[[
	Loc
	本地化文本表（V2，单一定义、无重复键）。

	规则：UI 代码绝不硬编码可见文本，一律走 Loc.get(key, args)。
	新增语言：Loc.registerLocale("zh", {...})，不需要改任何 UI 逻辑。
]]

local Config = require(script.Parent.Parent:WaitForChild("Config"))

local Loc = {}
Loc.language = Config.Localization.DEFAULT_LANGUAGE

Loc.Locales = {
	en = {
		-- ===== 开场加载 =====
		LOADING_TITLE      = "BID BLOX",
		LOADING_SUBTITLE   = "Opening the auction house...",
		LOADING_PREPARING  = "Preparing garages",
		LOADING_ASSETS     = "Loading assets",
		LOADING_READY      = "Ready",
		LOADING_TIMEOUT    = "Still loading, entering anyway...",
		LOADING_SKIP       = "Tap to skip",
		LOADING_DATA       = "Loading your profile...",
		LOADING_DATA_WAIT  = "Waiting for server data",

		-- ===== 通用 =====
		BTN_BACK           = "BACK",
		BTN_CLOSE          = "CLOSE",
		HUD_VERSION        = "v{1}",
		HUD_LEVEL          = "Lv{1}",
		HUD_LUCK           = "Luck {1}%",
		HUD_SLOTS          = "{1}/{2}",
		HUD_INVENTORY      = "{1}/{2} space",

		-- ===== 主菜单枢纽 =====
		MENU_TITLE         = "BID BLOX",
		MENU_SUBTITLE      = "Pick a garage, bid on junk, find treasure",
		MENU_PLAY          = "START BIDDING",
		MENU_PLAY_DESC     = "{1} garages open",
		MENU_INVENTORY     = "COLLECTION",
		MENU_SHOP          = "SHOP",
		MENU_CHARACTER     = "CHARACTER",
		MENU_SETTINGS      = "SETTINGS",
		MENU_TRADE         = "TRADE SERVER",
		MENU_REDEEM        = "REDEEM CODE",
		MENU_PLAY_HINT     = "Pick a garage, study the warehouse, then bid",
		MENU_LEADERBOARD   = "TOP COLLECTORS",
		LEADERBOARD_EMPTY  = "No players ranked yet",
		MENU_SOON          = "COMING SOON",
		MENU_LOTS_LEFT     = "{1} lots left",

		-- ===== 房间列表 =====
		ROOMS_TITLE        = "AVAILABLE GARAGES",
		ROOMS_SUBTITLE     = "Each garage closes on its own timer",
		ROOMS_START        = "From {1}",
		AUCTION_IN_PROGRESS = "BIDDING...",
		AUCTION_TOO_FAST   = "Too fast - wait a moment",

		ROOMS_FREE         = "FREE ENTRY",
		ROOMS_FEE          = "ENTRY {1}",
		ROOMS_LOTS         = "{1} lots",
		ROOMS_CLOSES_IN    = "Closes in {1}",
		ROOMS_FULL         = "OCCUPIED",
		ROOMS_ENTER        = "ENTER",
		ROOMS_NPCS         = "{1} bidders",
		ROOMS_ENTRY_LOCK   = "NEED {1}",

		-- ===== 房内 =====
		ROOM_LOTS_TITLE    = "LOTS IN THIS GARAGE",
		ROOM_LOTS_HINT     = "Quality is visible. Value is not.",
		ROOM_SELECT        = "BID",
		ROOM_LOT_SOLD      = "SOLD",
		ROOM_LOT_PASSED    = "PASSED",
		ROOM_LOT_ACTIVE    = "LIVE",
		ROOM_CAPACITY      = "Space x{1}",
		ROOM_UNKNOWN_ITEM  = "Unknown Lot",
		ROOM_ROOM_CLOSES   = "Garage closes in {1}",
		ROOM_LEAVE_GARAGE  = "LEAVE GARAGE",
		ROOM_WAITING_OTHER = "Waiting...",
		ROOM_BIDDERS       = "BIDDERS",
		ROOM_TIER          = "Tier {1}",
		ROOM_TIER_BADGE    = "TIER {1}",
		ROOM_WAITING_NOTE  = "Pick a lot below to start bidding.",
		ROOM_PLAYERS_LABEL = "PLAYERS",
		ROOM_NEXT_ITEM     = "Next lot: {1}",
		ROOM_LAST_PRICE    = "Last: {1}",
		ROOM_STATUS_WAITING = "Waiting",
		ROOM_STATUS_BIDDING = "Bidding",
		ROOM_STATUS_RESULT  = "Closing",

		-- ===== 竞价 =====
		AUCTION_TITLE      = "LIVE AUCTION",
		AUCTION_LOT        = "LOT #{1}",
		AUCTION_QUALITY    = "QUALITY",
		AUCTION_CAPACITY   = "SPACE",
		AUCTION_CAPACITY_V = "{1} space",
		AUCTION_CURRENT    = "Current bid",
		AUCTION_HIGHEST    = "Highest: {1}",
		AUCTION_NO_BIDS    = "No bids yet",
		AUCTION_TIME_LEFT  = "Time left: {1}s",
		AUCTION_YOU_LEAD   = "YOU ARE LEADING",
		AUCTION_BID_PLACE  = "PLACE BID",
		AUCTION_BID_PLACE_AMOUNT = "PLACE BID  {1}",
		AUCTION_BID_HINT   = "Amount",
		AUCTION_LEAVE      = "LEAVE",
		AUCTION_COOLDOWN   = "Wait a moment before bidding again",
		AUCTION_BIDS_COUNT = "{1} bids",
		AUCTION_LEADING    = "LEADING",
		AUCTION_OUT        = "OUT",
		AUCTION_WAITING    = "-",
		AUCTION_HIDDEN     = "Hidden",
		AUCTION_START_PRICE = "Starts at {1}",
		AUCTION_HISTORY    = "BID HISTORY",
		AUCTION_VS_MARKET  = "{1} of base",
		AUCTION_DEAL       = "BARGAIN",
		AUCTION_FAIR       = "FAIR",
		AUCTION_STEEP      = "OVERPAID",
		AUCTION_VALUE_HIDDEN = "Value revealed after the auction",

		-- ===== 结算 =====
		RESULT_TITLE       = "AUCTION CLOSED",
		RESULT_WON         = "LOT WON",
		RESULT_LOST        = "OUTBID",
		RESULT_PASSED      = "PASSED IN",
		RESULT_ITEM        = "Lot: {1}",
		RESULT_FINAL       = "Final price: {1}",
		RESULT_QUALITY     = "Quality: {1}",
		RESULT_INTEGRITY   = "Integrity: {1}%",
		RESULT_VALUE       = "Value: {1}",
		RESULT_PAID        = "You paid: {1}",
		RESULT_PROFIT      = "Profit {1}",
		RESULT_LOSS        = "Loss {1}",
		RESULT_BREAKEVEN   = "Break even",
		RESULT_ADDED       = "Added to collection",
		RESULT_FULL        = "Collection full - coins refunded",
		RESULT_NO_CHARGE   = "No coins spent",
		RESULT_XP          = "+{1} XP",
		RESULT_LEVELUP     = "LEVEL UP! Lv{1}",
		RESULT_BACK_ROOM   = "BACK TO GARAGE",
		RESULT_BACK_LOBBY  = "MAIN MENU",
		RESULT_WINNER      = "Winner: {1}",
		RESULT_NO_WINNER   = "No winner - the lot was passed",
		RESULT_OUTBID_BY   = "Outbid by {1}",
		RESULT_LOT_LOST    = "LOT LOST",

		-- ===== 物品栏 =====
		INV_TITLE          = "MY COLLECTION",
		INV_EMPTY          = "Nothing here yet. Win a lot to start collecting.",
		INV_SLOTS          = "Space {1}/{2}",
		INV_MARKET_VALUE   = "Collection value: {1}",
		INV_TOTAL_PROFIT   = "Unrealized P/L: {1}",
		INV_PAID           = "Paid {1}",
		INV_WORTH          = "Value {1}",
		INV_INTEGRITY      = "Integrity {1}%",
		INV_SELL           = "SELL",
		INV_SELL_FOR       = "SELL {1}",
		INV_LISTED         = "LISTED",
		INV_LOCKED         = "LOCKED",
		INV_QUALITY_HEADER = "QUALITY",
		INV_SELECT_ALL     = "SELECT ALL",
		INV_CLEAR          = "CLEAR",
		INV_SELL_SELECTED  = "SELL SELECTED ({1})",
		INV_SELECTED_INFO  = "{1} selected  -  {2} coins",
		INV_NONE_SELECTED  = "Tap a card to select it",
		INV_CONFIRM_TITLE  = "SELL {1} ITEM(S)?",
		INV_CONFIRM_BODY   = "You will receive {1} coins. This cannot be undone.",
		INV_CONFIRM_YES    = "SELL",
		INV_CONFIRM_NO     = "CANCEL",
		INV_TAP_FOR_DETAILS = "Tap an item to see details",
		INV_BULK_SELL       = "BULK SELL",
		INV_BULK_TITLE      = "BULK SELL",
		INV_BULK_EMPTY      = "Nothing to sell right now.",
		INV_BULK_SUMMARY    = "{1} selected  -  {2} coins",
		INV_POPUP_SELL      = "SELL FOR {1}",
		INV_POPUP_NOSELL    = "CANNOT BE SOLD",
		-- 批 3：格子视图 / 排序 / 锁定
		INV_SORT            = "SORT",
		INV_SORT_TITLE      = "SORT BY",
		INV_SORT_QUALITY    = "QUALITY",
		INV_SORT_VALUE      = "VALUE",
		INV_SORT_INTEGRITY  = "INTEGRITY",
		INV_SORT_SLOTS      = "SPACE",
		INV_SORT_ASC        = "LOW > HIGH",
		INV_SORT_DESC       = "HIGH > LOW",
		INV_SORT_HINT       = "Tap a column, then pick a direction",
		INV_LOCK            = "LOCK",
		INV_UNLOCK          = "UNLOCK",
		INV_LOCK_BADGE      = "LOCK",
	INV_OVERFLOW_TITLE = "Extra items (no free slot):",
		INV_LOCK_HINT       = "Locked items are kept out of bulk sell",
		INV_LOCKED_COUNT    = "Locked: {1}",
		INV_LOCKED_ACTION   = "LOCKED",
		TOAST_ITEM_LOCKED   = "Item locked",
		TOAST_ITEM_UNLOCKED = "Item unlocked",
		TOAST_LOCK_FAILED   = "Cannot change that item",

		-- ===== 商城 =====
		SHOP_TITLE         = "SHOP",
		SHOP_SUBTITLE      = "Spend coins on permanent upgrades",
		SHOP_UPGRADE_TITLE = "INVENTORY UPGRADE",
		SHOP_UPGRADE_DESC  = "Adds {1} more collection space",
		SHOP_UPGRADE_BUY   = "UPGRADE  {1}",
		SHOP_UPGRADE_LEVEL = "Level {1}  -  {2} space",
		SHOP_UPGRADE_MAX   = "MAX LEVEL",
		SHOP_SOON_TITLE    = "COMING SOON",
		SHOP_NEED_COINS    = "Not enough coins",
		SHOP_COINS_RESERVED = "Funds reserved for your winning bid",
		SHOP_BOUGHT        = "Upgraded! +{1} space",
		SHOP_COMING_SOON           = "Character purchases are coming soon",
		SHOP_CHARACTERS_OWNED      = "OWNED",
		SHOP_CHARACTERS_OWNED_NOTE = "Already owned on the Character page",
		SHOP_CHARACTERS_SOON       = "COMING SOON",
		SHOP_CHARACTERS_SOON_NOTE  = "Unlocks without auto-equipping",
		SHOP_CHARACTERS_STATS_NOTE = "Your current stats - character perks coming soon.",
		-- 商店标签页（左侧标签 + 右侧内容）
		SHOP_TAB_INVENTORY        = "INVENTORY",
		SHOP_TAB_GAMEPASSES       = "GAMEPASSES",
		SHOP_TAB_COINS            = "BUY COINS",
		SHOP_TAB_TITLES           = "TITLES",
		SHOP_TAB_CHARACTERS       = "CHARACTERS",
		SHOP_TAB_INVENTORY_DESC   = "Permanent upgrades that stay with your account.",
		SHOP_TAB_GAMEPASSES_DESC  = "One-time purchases that unlock extra features.",
		SHOP_TAB_COINS_DESC       = "Top up coins instantly.",
		SHOP_TAB_TITLES_DESC      = "Show off a badge next to your name.",
		SHOP_TAB_CHARACTERS_DESC  = "Unlock with coins - coming soon.",

		-- ===== 设置 =====
		SETTINGS_TITLE     = "SETTINGS",
		SETTINGS_SFX       = "SOUND EFFECTS",
		SETTINGS_MUSIC     = "MUSIC",
		SETTINGS_MUTE      = "MUTE ALL",
		SETTINGS_CHANGELOG = "CHANGELOG",
		SETTINGS_APPLY     = "APPLY",
		SETTINGS_SAVED     = "Settings saved",

		-- ===== 角色 =====
		CHAR_TITLE         = "CHARACTER",
		CHAR_DEFAULT_DESC  = "The iconic starter look. Maximum compatibility on every device.",
		CHAR_SKILL         = "Skill: None",
		CHAR_EQUIPPED            = "EQUIPPED",
		CHARACTER_BACON_NAME     = "Bacon Hair",
		CHARACTER_BACON_DESC     = "Old money, new money, junk money - Bacon Hair has counted all three. Cool head, quick hand, no regrets.",
		CHARACTER_NOOB_NAME      = "Noob",
		CHARACTER_NOOB_DESC      = "The original. Yellow skin, blue shirt, zero experience - walks into auctions nobody expects him to win.",
		CHAR_LOCKED              = "LOCKED",
		CHARACTER_DOGE_NAME      = "Doge",
		CHARACTER_DOGE_DESC      = "Much wow, very bargain. A shiba with a nose for junk and a flair for dramatic bids.",
		CHARACTER_GUEST_NAME     = "Guest",
		CHARACTER_GUEST_DESC     = "The default grey newcomer: polite, stiff, and quietly terrified of overbidding.",
		CHARACTER_BUILDER_NAME   = "Builder",
		CHARACTER_BUILDER_DESC   = "Hard hat, tool belt, and an eye for solid timber. Knows exactly what the lot is worth - down to the last nail.",
		CHAR_PREVIEW_ONLY        = "Locked - preview only",
		CHAR_OWNED_NOT_EQUIPPED  = "OWNED - NOT EQUIPPED",
		CHAR_EQUIP               = "EQUIP",
		CHAR_EQUIP_SOON          = "Equipping is coming soon.",
		CHAR_BUY_SOON            = "COMING SOON",
		CHAR_SOON                = "More characters coming soon",
		-- 属性瓦片说明（#34）：瓦片填的是玩家加成而不是角色加成，需要说清楚
		CHAR_STATS_CAPTION       = "YOUR STATS",

		-- ===== 兑换 =====
		REDEEM_TITLE       = "REDEEM CODE",
		REDEEM_HINT        = "Enter a code",
		REDEEM_BTN         = "REDEEM",
		REDEEM_INVALID     = "Invalid code",
		REDEEM_SUCCESS     = "Code redeemed!",
		REDEEM_EMPTY       = "No codes available yet",
		REDEEM_USED        = "Code already redeemed",

		-- ===== 提示条 =====
		TOAST_WELCOME      = "Welcome to Bid Blox",
		TOAST_BID_ACCEPTED = "Bid accepted: {1}",
		TOAST_BID_REJECTED = "Bid rejected: {1}",
		TOAST_BID_TOO_FAST = "Too fast - wait a moment",
	TOAST_BID_INCREMENT_LOW = "Bid too low - raise by at least 2%",
	TOAST_BID_NO_COINS = "Not enough coins for that bid",
	KICK_SESSION_LOCKED = "This account is already playing on another server. Please rejoin in a moment.",
		TOAST_NOT_ENOUGH   = "Not enough coins",
		TOAST_INVALID      = "Invalid amount",
		TOAST_WRONG_STATE  = "You cannot do that right now",
		TOAST_ROOM_JOINED  = "Joined {1}",
		TOAST_ROOM_LEFT    = "You left the garage",
		TOAST_ROOM_FULL    = "That garage is occupied",
		TOAST_ALREADY_IN   = "You are already in a garage",
		TOAST_STARTED      = "Auction started",
		TOAST_OUTBID       = "{1} outbid you",
		TOAST_NPC_DROPPED  = "{1} dropped out",
		TOAST_YOU_LEAD     = "You are leading",
		TOAST_ITEM_SOLD    = "Sold {1} for {2}",
		TOAST_ITEMS_SOLD   = "Sold {1} items for {2}",
		TOAST_SELL_FAILED  = "Cannot sell that item",
		TOAST_PROFILE_LOAD = "Loading your profile...",
		TOAST_PROFILE_READY = "Profile loaded",
		TOAST_PROFILE_NEW  = "Welcome! New profile created",
		TOAST_SAVED        = "Progress saved",
		TOAST_COLLECTION_FULL = "Collection is full",
		TOAST_PROFILE_PENDING = "Your profile is still loading",
		TOAST_ROOM_EXPIRED = "This garage has closed",
		TOAST_ROOM_SOLD    = "This garage has already been sold",
		TOAST_ENTRY_FEE    = "Entry fee: {1}",
		TOAST_NO_COINS_FEE = "You cannot afford this garage",
		TOAST_LOT_OPENED   = "Lot opened for bidding",
		TOAST_REWARD       = "+{1} coins",
		TOAST_LUCK         = "Luck: {1}%",


		-- ===== 仓库（整仓竞拍）=====
		WAREHOUSE_TITLE     = "WAREHOUSE",
		WAREHOUSE_ITEMS     = "{1} items",
		WAREHOUSE_SPACE     = "{1} total space",
		WAREHOUSE_START     = "Starting price",
		WAREHOUSE_CONTENTS  = "WHAT'S INSIDE",
		WAREHOUSE_OPEN_BID  = "START BIDDING",
		WAREHOUSE_HINT      = "You are bidding on the whole warehouse. Quality is visible, value is not.",
		WAREHOUSE_HIDDEN    = "Contents revealed only if you win",
		WAREHOUSE_EMPTY     = "Empty",
		WAREHOUSE_BID_CTRL  = "BID ON WAREHOUSE",

		-- ===== 清点（拍成后自选保留）=====
		HAUL_TITLE          = "YOU WON THE WAREHOUSE",
		HAUL_SUBTITLE       = "Pick what to keep. Anything left behind is discarded.",
		HAUL_TIME           = "Auto-pick in {1}s",
		HAUL_SPACE          = "Space: {1}/{2}",
		HAUL_KEEP           = "KEEP",
		HAUL_KEEPING        = "KEPT",
		HAUL_DISCARD        = "DISCARD",
		HAUL_COMMIT         = "CONFIRM ({1} items)",
		HAUL_COMMIT_ONE     = "CONFIRM (1 item)",
		HAUL_SELECTED       = "{1} selected  -  {2} value",
		HAUL_NOSPACE        = "Not enough space",
		HAUL_SELECT_ONE     = "Select at least one item",
		HAUL_TAKE_ALL       = "TAKE ALL",
		HAUL_TAKE           = "TAKE",
		HAUL_UNTAKE         = "REMOVE",
		HAUL_CLICK_HINT     = "Tap a crate to inspect it",
		HAUL_DETAIL_HINT    = "Contents revealed. Pick what to keep.",
		HAUL_REVEAL_ALL     = "REVEAL ALL",
		HAUL_HIDDEN         = "???",
		HAUL_BLIND_HINT     = "Tap a crate to reveal it. Pick what to keep.",
		HAUL_DONE           = "Kept {1}, discarded {2}",
		HAUL_VALUE          = "Haul value: {1}",
		HAUL_PAID           = "Paid: {1}",

		-- ===== 补充提示 =====
		TOAST_HAUL_FAILED   = "Could not store that selection",
	TOAST_TOO_FAST = "Too fast - slow down.",
	TOAST_WALLET_FULL = "Wallet is full - cannot take more coins",
	TOAST_SAVE_FAILED = "Could not save progress - please rejoin.",
	SHOP_ACTION_BLOCKED = "Finish the auction first.",
		TOAST_HAUL_KEPT     = "Picked up {1} items",
		TOAST_WAREHOUSE_WON = "Warehouse won! Pick your items",

		-- ===== 批 3：硬编码文案归位（UI/Pages + UIBuilder）=====
		VALUE_PERCENT       = "{1}%",
		TOGGLE_ON           = "ON",
		TOGGLE_OFF          = "OFF",
		SETTINGS_TOGGLE     = "{1}: {2}",
		LEADERBOARD_ROW      = "#{1}  {2}  -  {3}",
		AUCTION_TIME_VALUE  = "{1}s",
	AUCTION_NEXT_BID = "Next valid bid: {1}",
		TEXT_UNKNOWN        = "???",
		STAT_LEVEL          = "LEVEL",
		STAT_LUCK           = "LUCK",
		STAT_SLOTS          = "SPACE",
		HUD_PLAYER          = "Player",
		ROOM_GRID_DIMS      = "{1} x {2}",
		QUALITY_LEGEND      = "{1} x{2}",
		TEXT_SEP_DASH       = "{1}  -  {2}",

		ERROR_UNKNOWN      = "Unknown error",

		-- ===== 商店角色卡片 / 详情弹窗 =====
		SHOP_CHARACTERS_HINT  = "Tap a character to see full details",
		SHOP_CHARACTERS_SKILL = "SKILL",
		SHOP_CHARACTERS_CLOSE = "X",

		-- ===== 出价快捷档位（#31）=====
		AUCTION_QUICK_MIN  = "MIN",
		AUCTION_QUICK_ADD  = "+{1}",

		-- ===== 出价流水（#32 / Q11）=====
		FEED_RAISED        = "{1} raised to {2}",

		-- ===== NPC 性格（#23：服务端发 id，客户端本地化）=====
		NPC_ARCHETYPE_AGGRESSIVE = "Aggressive",
		NPC_ARCHETYPE_PATIENT    = "Patient",
		NPC_ARCHETYPE_GREEDY     = "Greedy",
	},
}

--[[ 取本地化文本；args 替换 {1} {2} 占位符 ]]
function Loc.get(key, args)
	local locale = Loc.Locales[Loc.language] or Loc.Locales[Config.Localization.DEFAULT_LANGUAGE] or {}
	local text = locale[key]
	if text == nil then
		warn(string.format("BidBlox: Missing localization key [%s]", tostring(key)))
		return tostring(key)
	end
	if args then
		for index, value in ipairs(args) do
			-- 先转义替换值里的 % ，否则 "86%" 会让 gsub 抛 invalid use of '%'
			local safe = string.gsub(tostring(value), "%%", "%%%%")
			text = string.gsub(text, "{" .. index .. "}", safe)
		end
	end
	-- 用括号收口，只返回字符串（gsub 会多返回替换次数）
	return (text)
end

function Loc.setLanguage(code)
	if Loc.Locales[code] == nil then
		warn(string.format("BidBlox: Unsupported language [%s]", tostring(code)))
		return false
	end
	Loc.language = code
	return true
end

function Loc.registerLocale(code, textTable)
	assert(type(code) == "string" and type(textTable) == "table", "invalid locale registration")
	Loc.Locales[code] = textTable
	return true
end

return Loc
