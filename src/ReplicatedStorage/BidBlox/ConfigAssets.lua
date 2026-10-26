--[[
	ConfigAssets —— 图片资产 ID 总表
	所有图标由 Python/Pillow 生成 → 本地 HTTP 上传 → rbxassetid。
	源文件与 manifest 见 D:\AI\AIGen\BidBloxAssets
	改图标只需要改这里的 ID，不用碰 UI 代码。
]]

local ConfigAssets = {}

ConfigAssets.ITEMS = {
	ancient_map                = "rbxassetid://94355789488492",
	ancient_map__worn          = "rbxassetid://95804687322416",
	arcane_grimoire            = "rbxassetid://81535825803812",
	arcane_grimoire__worn      = "rbxassetid://135845646054675",
	broken_chair               = "rbxassetid://129662743278727",
	broken_chair__worn         = "rbxassetid://93784178916341",
	bronze_shield              = "rbxassetid://80002130817807",
	bronze_shield__worn        = "rbxassetid://93390678836241",
	copper_lamp                = "rbxassetid://134954258854819",
	copper_lamp__worn          = "rbxassetid://91212608572470",
	cotton_shirt               = "rbxassetid://129054728183630",
	cotton_shirt__worn         = "rbxassetid://70983679774701",
	cracked_mug                = "rbxassetid://91460375951987",
	cracked_mug__worn          = "rbxassetid://112982995378388",
	crown_of_kings             = "rbxassetid://122375553091300",
	crown_of_kings__worn       = "rbxassetid://100956411917677",
	crystal_orb                = "rbxassetid://112771388527283",
	crystal_orb__worn          = "rbxassetid://93138975514265",
	dented_can                 = "rbxassetid://71239706430530",
	dented_can__worn           = "rbxassetid://128753450044680",
	dragon_scale_armor         = "rbxassetid://103935702537074",
	dragon_scale_armor__worn   = "rbxassetid://79572861164406",
	enchanted_dagger           = "rbxassetid://97390180087654",
	enchanted_dagger__worn     = "rbxassetid://96260489504706",
	eternal_flame              = "rbxassetid://79568756718487",
	eternal_flame__worn        = "rbxassetid://75692262715191",
	excalibur                  = "rbxassetid://124664289175848",
	excalibur__worn            = "rbxassetid://139292267561337",
	glass_bottle               = "rbxassetid://136685044791072",
	glass_bottle__worn         = "rbxassetid://126271495079318",
	golden_compass             = "rbxassetid://116057229936581",
	golden_compass__worn       = "rbxassetid://117348547398657",
	herbal_potion              = "rbxassetid://92172303427214",
	herbal_potion__worn        = "rbxassetid://126792631727017",
	iron_nail_box              = "rbxassetid://84839288854229",
	iron_nail_box__worn        = "rbxassetid://74951903744549",
	leather_boots              = "rbxassetid://125429424737857",
	leather_boots__worn        = "rbxassetid://79960166339910",
	paper_scroll               = "rbxassetid://127791449651467",
	paper_scroll__worn         = "rbxassetid://88118458900166",
	phoenix_feather            = "rbxassetid://130978284324245",
	phoenix_feather__worn      = "rbxassetid://105035941969293",
	ruby_necklace              = "rbxassetid://121121230183737",
	ruby_necklace__worn        = "rbxassetid://83512214082402",
	rusted_spoon               = "rbxassetid://124734227461761",
	rusted_spoon__worn         = "rbxassetid://88523215075735",
	shadow_cloak               = "rbxassetid://102673426777484",
	shadow_cloak__worn         = "rbxassetid://131794057979611",
	silver_ring                = "rbxassetid://122324460874581",
	silver_ring__worn          = "rbxassetid://130866949399370",
	soulbound_amulet           = "rbxassetid://109139256827963",
	soulbound_amulet__worn     = "rbxassetid://99760579150706",
	thunder_hammer             = "rbxassetid://124267250335020",
	thunder_hammer__worn       = "rbxassetid://119233338137592",
	timekeepers_watch          = "rbxassetid://113686279802482",
	timekeepers_watch__worn    = "rbxassetid://99563769096488",
	torn_sock                  = "rbxassetid://138220538984359",
	torn_sock__worn            = "rbxassetid://82127625019325",
	wooden_crate               = "rbxassetid://72280294322139",
	wooden_crate__worn         = "rbxassetid://90829531896633",
}

ConfigAssets.MENU = {
	Play      = "rbxassetid://85837184385851",
	Inventory = "rbxassetid://77540880631585",
	Shop      = "rbxassetid://89291284075237",
	Character = "rbxassetid://91347476725611",
	Settings  = "rbxassetid://93975311563857",
	Trade     = "rbxassetid://138138331668744",
	Redeem    = "rbxassetid://125745141415433",
}

ConfigAssets.ITEMS_LEGACY = {
	broken_chair       = "rbxassetid://115708357276349",
	rusted_spoon       = "rbxassetid://104591928921706",
	cracked_mug        = "rbxassetid://129094933080773",
	dented_can         = "rbxassetid://136136259661427",
	iron_nail_box      = "rbxassetid://127688107879003",
	glass_bottle       = "rbxassetid://128142887406185",
	thunder_hammer     = "rbxassetid://134344976122703",
	crown_of_kings     = "rbxassetid://139448530485264",
}

ConfigAssets.UI = {
	Coin = "rbxassetid://77023662230534",
	Garage = "rbxassetid://95090663503518",
	Gavel = "rbxassetid://131836295005488",
	Crate = "rbxassetid://121467808489430",
	Trophy = "rbxassetid://139135625697289",
}

ConfigAssets.QUALITY = {
	Waste     = "rbxassetid://139144870943426",
	Common    = "rbxassetid://136638282753202",
	Uncommon  = "rbxassetid://101916094385948",
	Rare      = "rbxassetid://92212264297799",
	Epic      = "rbxassetid://108910815820187",
	Legendary = "rbxassetid://80630278743040",
	Mythic    = "rbxassetid://133917956440202",
}

-- 九宫格素材：ImageLabel.ScaleType = Slice，SliceCenter = Rect(30,30,size-30,size-30)
ConfigAssets.NINE_SLICE = {
	panel = "rbxassetid://80649650419692",
	panel_hi = "rbxassetid://102607532838375",
	card = "rbxassetid://130773965311205",
	slot_Waste     = "rbxassetid://140578445698019",
	slot_Common    = "rbxassetid://106109377012647",
	slot_Uncommon  = "rbxassetid://109417005021620",
	slot_Rare      = "rbxassetid://74643673088825",
	slot_Epic      = "rbxassetid://127697242905556",
	slot_Legendary = "rbxassetid://115770225610661",
	slot_Mythic    = "rbxassetid://100304692973497",
}

function ConfigAssets.itemImage(itemId)
	return ConfigAssets.ITEMS[itemId]
end

function ConfigAssets.legacyItemImage(itemId)
	return ConfigAssets.ITEMS_LEGACY[itemId]
end

function ConfigAssets.qualityIcon(quality)
	return ConfigAssets.QUALITY[quality]
end

function ConfigAssets.uiIcon(name)
	return ConfigAssets.UI[name]
end

function ConfigAssets.slotImage(quality)
	return ConfigAssets.NINE_SLICE["slot_" .. tostring(quality)]
end

return ConfigAssets
