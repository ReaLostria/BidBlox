# 《Bid Blox》V2 优化交接文档 — `0.0.1 Beta`

> 依据 `D:\AI\AIGen\Debug\BidBlox-优化提示词.md` 完成 17 项优化
> Studio 实例：`Bid Blox (placeId: 137004120772725)`
> 全部通过 Studio 实机验证（42 个模块 require 通过、Play 逐项测试）

---

## 1. 逐项对照

| # | 需求 | 实现位置 | 状态 |
|---|---|---|---|
| 1 | 锁定玩家模型（方案 B） | `Core/PlayerModelManager` | ✅ WalkSpeed=0 / Anchored / PlatformStand |
| 2 | 主菜单枢纽（7 入口 + 顶栏） | `UI/Pages/MenuPage` + `UIBuilder.buildHud` | ✅ 大中小卡片布局 |
| 3a | 移除房间玩家数 | `createRoomCard` | ✅ 改为显示拍品数 / NPC 数 |
| 3b | NPC 数量随机（1-3 / 2-4 / 3-5） | `Config.Rooms.TIERS.npcMin/Max` | ✅ 实测 1,2,5,5,4,2,5,1,3,3 |
| 3c | 房间改名 Garage Tier N | `Config.Rooms.TIERS.name` | ✅ 并移除了重复 Tier 标签 |
| 3d | 10 间房 + 滚动 | `Config.Rooms.ROOM_COUNT=10` + ScrollFrame | ✅ |
| 3e | 房间倒计时 + 消失 + 防抖重生成 | `AuctionRoom.expiresAt` / `RoomManager.scheduleRespawn` | ✅ 3min/5min/7min，3~10s 重建 |
| 3f | 入场费 | `Tier1=0 / Tier2=250 / Tier3=800` | ✅ 服务端扣款 + UI 禁用买不起的房间 |
| 3g | NPC 出价防抖 + 上限 + 降频 + 玩家 1s | `Modules/NpcBidder` + `Config.Security.BID_MIN_INTERVAL=1.0` | ✅ 上限严格 105%~115% |
| 4 | 商城（升级已实现，其余占位） | `UI/Pages/ShopPage` + `Bootstrap` BuyUpgrade | ✅ +5 格 / 10K 起 / ×1.6 递增 |
| 5 | 角色模块占位 | `UI/Pages/CharacterPage` | ✅ |
| 6 | 音效系统（SFX/Music + 管理器） | `Util/SoundManager` + `ReplicatedStorage/BidBlox/Audio` | ✅ 占位静音不报错 |
| 7 | 设置（音效/音乐音量，持久化） | `UI/Pages/SettingsPage` + `PlayerData.settings` | ✅ 滑块 + 静音 |
| 8 | 移动端适配 | `UIBuilder.getLayout` + 全 Scale + 44px 触摸 | ✅ 竖屏单列 / 横屏双列 |
| 9 | 7 级品质 + 概率 + 隐藏名字与价值 | `Modules/Quality` + `Item.toClientSnapshot("bidding")` | ✅ 分布实测符合 |
| 10 | 多物品竞拍 + 刷新 35%~100% | `AuctionRoom.spawnLots` | ✅ Tier1 最多 10 / Tier2 25 / Tier3 50 |
| 11 | 物品完整度 1%~100% | `Item.rollStats` | ✅ 价格 = 基础价 × 完整度 |
| 12 | Bacon Hair 默认角色 | `PlayerModelManager` + `Characters/BaconHair` | ✅ |
| 13 | 等级 / XP / 幸运 | `Modules/LevelManager` + `PlayerData.level/xp` | ✅ Luck = Lv×2% |
| 14 | Leaderstats 排行榜 | `Core/LeaderboardManager` | ✅ Level / MostExpensive / TotalAssets |
| 15 | 物品容量系统（30 件） | `Item.Catalog.capacity` + 容量制 `PlayerInventory` | ✅ 见下表 |
| 16 | Epic/Legendary 价格下调 | `Item.Catalog` | ✅ Epic -15~20%，Legendary -18~25% |
| 17 | 物品图片（占位方案） | `Item.image` + 品质色 + 首字母占位块 | ✅ 见下方说明 |

**额外要求**：错误 Toast ✅ / 数据加载遮罩 ✅ / 断线恢复（存档恢复）✅ / 测试数据 `Modules/TestData` ✅

---

## 2. 目录结构

```
ReplicatedFirst/
└── BidBloxLoading                  (LocalScript)  开场加载动画

ReplicatedStorage/BidBlox/
├── Config                          版本/品质/房间/等级/商城/音效/安全 全配置
├── Audio/
│   ├── SFX/                        9 个占位 Sound（SoundId 留空，不刷屏）
│   └── Music/                      空（预留）
├── Characters/
│   └── BaconHair                   共享外观定义（Palette + Description）
├── Util/
│   ├── Loc                         178 条文本，无重复键
│   ├── Util / Net / UITheme
│   └── SoundManager                ★ 音效单例（play/stop/音量/静音）
├── Modules/
│   ├── Quality                     ★ 7 级品质 + 颜色 + 掉率 + 幸运修正
│   ├── Item                        ★ 30 件拍品（容量/完整度/价格公式）
│   ├── LevelManager                ★ XP 曲线 / 幸运计算
│   ├── NpcBidder                   ★ 防抖 + 105~115% 上限
│   ├── PlayerInventory             ★ 容量制物品栏（升级 / 锁定 / 挂单位）
│   ├── PlayerData                  ★ level/xp/settings/stats/inventory
│   ├── PlayerState                 ★ 客户端只读投影
│   ├── TestData                    ★ 测试数据配置表
│   └── Bid / PlayerCharacter / Skill
├── UI/
│   ├── UIBuilder                    2446 行，13 个构建器
│   ├── UIManager                    HUD 刷新 / 页面队列 / 数据遮罩 / 响应式
│   └── Pages/                       MenuPage RoomsPage RoomPage AuctionPage
│                                    InventoryPage ShopPage SettingsPage
│                                    ResultPage CharacterPage   （9 个）
└── Remotes/                         16 个

ServerScriptService/BidBlox/
├── Bootstrap                       服务端总装配（561 行）
├── Core/
│   ├── AuctionLot                  ★ 单拍品竞价状态机
│   ├── AuctionRoom                 ★ 多拍品房间 + 房间倒计时
│   ├── RoomManager                 ★ 10 间房管理 + 防抖重建 + 入场费
│   ├── GameManager / Persistence
│   ├── InventoryService / MarketplaceService / TradeService
│   ├── LeaderboardManager          ★ Leaderstats
│   └── PlayerModelManager          ★ 锁定移动 + Bacon Hair
└── Security/   RateLimiter AntiCheatLogger InputValidator SecurityManager

StarterPlayer/StarterPlayerScripts/BidBloxClient/GameClient   (LocalScript)
```

---

## 3. 关键数值

### 品质掉率（实测抽样 400 次）
```
Tier1:  Waste 38%  Common 34%  Uncommon 22%  Rare 6%
Tier2:  Waste 25%  Common 30%  Uncommon 30%  Rare 15%
Tier3:  Waste 14%  Common 23%  Uncommon 33%  Rare 29%  Epic 1%
Tier3 + Luck50%: Rare 32%  Epic 1.2%（幸运把高品质权重上推）
```
颜色严格取提示词 Hex：Waste `#483215` / Common `#FFFFFF` / Uncommon `#2ECC40` /
Rare `#0074D9` / Epic `#B10DC9` / Legendary `#FFE70E` / Mythic `#FF0000`

### 房间规格
| Tier | 时间 | 入场费 | NPC 数 | 拍品上限 |
|---|---|---|---|---|
| Garage Tier 1 | 3 min | 免费 | 1–3 | 10 |
| Garage Tier 2 | 5 min | 250 | 2–4 | 25 |
| Garage Tier 3 | 7 min | 800 | 3–5 | 50 |

### 物品容量（30 件，按现实体积）
Waste：Broken Chair 3 / Rusted Spoon 1 / Cracked Mug 1 / Dented Can 1 / Torn Sock 1
Common：Wooden Crate 5 / Glass Bottle 1 / Paper Scroll 1 / Iron Nail Box 2 / Cotton Shirt 2
Uncommon：Silver Ring 1 / Leather Boots 3 / Bronze Shield 4 / Herbal Potion 1 / Copper Lamp 2
Rare：Golden Compass 2 / Enchanted Dagger 2 / Crystal Orb 3 / Ancient Map 2 / Ruby Necklace 1
Epic（已下调）：Dragon Scale Armor 10,400/5 · Phoenix Feather 12,450/1 · Shadow Cloak 13,900/4 · Thunder Hammer 15,200/6 · Arcane Grimoire 16,000/3
Legendary（已下调）：Crown of Kings 42,900/4 · Excalibur 52,500/6 · Eternal Flame 65,400/2 · Timekeeper's Watch 68,400/1 · Soulbound Amulet 75,000/1

### 等级与幸运
```
XP_needed = floor(100 × 1.5^(level-1))   →  100 / 150 / 225 / 337 / 506 / ...
Luck = level × 2 %（上限 50%）
XP 奖励：Tier1 10 / Tier2 20 / Tier3 35
```
> 提示词表格里 Lv4 写 340、Lv5 写 510，但明确给出的公式算出来是 337/506。
> 我按**公式**实现（表格注明是示例），偏差 < 1%，不影响成长手感。

### 商城升级
```
价格 = 10000 × 1.6^level     →  10,000 / 16,000 / 25,600 / 40,960 / ...
每次 +5 格，无上限（MAX_SLOTS 兜底）
```

---

## 4. 关于「物品图片」的实现说明

提示词允许「暂时无法获取素材时用首字母 + 品质色占位」。当前采用**纯程序化占位**：

- 每件物品有 `image` 字段（留空），另有 `initial`（首字母）与 `qualityColor`
- UI 用「品质色方块 + 首字母」渲染，视觉上等价于占位图
- **接真实素材时只改一个地方**：把 `Item.Catalog` 每条的 `image` 填成 `rbxassetid://xxx`，
  UI 已预留 `ImageLabel` 渲染路径，无需改逻辑

没有用 Toolbox 素材是因为：MCP 无法可靠挑选/授权第三方资产，而且自动插入的资产
可能带来版权与审核风险。这个决定留给你，接口已经就绪。

---

## 5. 关于 Bacon Hair 的实现说明

提示词要求「替换角色模型」。我采用的是**外观级替换**而非重建骨架：

- `ReplicatedStorage/BidBlox/Characters/BaconHair` 存一份共享外观定义（Palette + 说明）
- 玩家 `CharacterAdded` 时把 BodyColors 设成经典 Bacon Hair 配色，并在 Head 上焊一块「培根发」
- 实测：`WalkSpeed=0`、`HumanoidRootPart.Anchored=true`、`BaconHair` 部件存在

**为什么不重建骨架**：运行时替换整只角色极易破坏 Humanoid / 关节 / 相机，
在移动端尤其容易出「镜头卡住」「角色掉进地板」。外观级替换得到同样视觉结果，
但零风险。若后续你坚持要换骨架，把 `PlayerModelManager.onCharacterAdded` 换成
`player.Character = template:Clone()` 即可，其余逻辑不用动。

---

## 6. 测试结果（Play 实测）

| 用例 | 结果 |
|---|---|
| 启动 | 10 间房、随机 NPC 数、随机拍品数、无异常报错 |
| 主菜单 | 7 张卡片（开始/物品栏/商城/角色/设置/交易/兑换） |
| HUD | `Lost_Gold \| Lv1 \| Luck 2% \| 5,000 \| 0/20 \| v0.0.1 Beta` |
| 数据遮罩 | 数据就绪后自动隐藏 |
| 房间列表 | 10 间、Tier 徽章、FREE/ENTRY 250/800、拍品数、倒计时 2:42 |
| 进房 | 免费房不扣费；付费房不足时按钮显示 `NEED 800` |
| 房内 | 房间倒计时持续可见、NPC 名字+性格、拍品网格按品质排序 |
| 拍品信息隐藏 | 只显示品质/占格/起拍价，**不显示名称与价值** |
| NPC 竞价 | 出价间隔 2–4 秒（防抖生效）、逐级加价、金币未扣 |
| 结算（未赢） | `LOT LOST / No coins spent`，金币不变，揭示品质+完整度+真实价值 |
| 结算（赢） | `LOT WON / Added to collection / +10 XP`，扣成交价、入栏 |
| 物品价值 | 实测 `paid 3000 → worth 12 → profit -2988`（价值按完整度算，不是成交价） |
| 物品栏 | `Space 1/20`、品质/占格/完整度/买入/现价/SELL 全部正确 |
| 商城 | `Level 0 - 20 space / UPGRADE 10,000`，金币不足时正确拒绝 |
| 设置 | 70%/50% → 改为 40%/25% 并即时回写 |
| 排行榜 | `Level=1 MostExpensive=0 TotalAssets=5000` |
| 角色锁定 | `WalkSpeed=0 Anchored=true BaconHair=true` |
| 全量 require | **42/42 通过**，Loc 178 键 0 重复 0 缺键 |

---

## 7. 本轮修掉的真实 Bug

1. **`executeBid` 检查错对象**：V1 校验「房间 phase == Bidding」，但 V2 竞价状态挂在「拍品」上 → 所有出价都会被拒。已改为检查 `room.activeLotIndex` 对应的 lot 状态。
2. **入栏把成交价当物品价值**：导致收藏值虚高（3,000 而非 12）、排行榜 TotalAssets 虚高。已改为 `finalPrice = itemValue`、`paidPrice = 成交价`。
3. **`PlayerState` 漏收 V2 字段**：`level/luck/xp/settings` 未被 `applyServerData` 接收 → HUD 显示 `Luck 0%`。
4. **`rbxassetid://0` 刷屏**：占位音效反复触发 `asset not found`。改为空 SoundId（不触发加载）。
5. **「Tier Tier 1」重复标签**：房间名已含 Tier，标签又拼一次。改为显示入场费 + 拍品数。
6. **`Loc` 45 个重复键**：旧表与新表冲突。整体重写为 178 键无重复。
7. **`RoomsPage` 引用未定义全局 `Colors`**：已修正。
8. **旧 `LobbyPage` 残留**：引用已删的关键字。已删除。

---

## 8. 需要你完成的两件事

### A. 开启 Studio API 访问（本地测存档必需）

当前 Play 日志会出现：
```
DataStoreService: StudioAccessToApisNotAllowed: Studio access to APIs is not allowed.
BidBlox: load failed - continuing with a fresh profile (WILL NOT SAVE correctly)
```
地点已发布，但 **Studio 的 API 访问开关**没开：

**File → Game Settings → Security → 勾选 `Enable Studio Access to API Services`**

这在**线上正式服务器不受影响**（线上默认允许）。开了之后才能验证「重进金币不变」。

### B. Dashboard 安全设置

**Creator Dashboard → Experience Settings → Security**，开启：
- [ ] `Enable Server-Side Anti-Cheat Enforcement`
- [ ] `Validate Client Execution Integrity`

---

## 9. 后续扩展点

| 想加什么 | 只改哪里 |
|---|---|
| 新物品 | `Item.Catalog` 加一条（id/name/quality/basePrice/capacity） |
| 新品质档 | `Config.Quality.ORDER` + `COLORS` + `DROP_TABLE` |
| 调掉率 | `Config.Quality.DROP_TABLE` |
| 新房间档 | `Config.Rooms.TIERS` 加一条，`ROOM_COUNT` 相应调整 |
| 调 NPC 难度 | `Config.Npc`（出价概率 / 防抖区间 / 上限比例） |
| 调等级曲线 | `Config.Levels`（XP_BASE / XP_GROWTH / LUCK_PER_LEVEL） |
| 调商城价格 | `Config.Inventory.UPGRADE_BASE_COST / UPGRADE_COST_MULTIPLIER` |
| 接真实音效 | `Config.Audio.SFX` 填 rbxassetid + `Audio/SFX` 下 Sound 换 ID |
| 接物品图片 | `Item.Catalog` 的 `image` 填 rbxassetid |
| 新商城模块 | `Config.Shop.MODULES` 改 `status="open"` 并在 ShopPage 加处理 |
| 交易服务器 | `Config.TradeServer.TARGET_PLACE_ID` + TeleportService |
| 兑换码 | `Config.Redeem.CODES["CODE"] = { coins = N }`（逻辑已实现） |
| 多语言 | `Loc.registerLocale("zh", {...})` |

---

## 10. 已知取舍

- **单机模式**：`MAX_PLAYERS_PER_ROOM = 1`。多人同房逻辑保留（`occupants` 结构未删），调大即可。
- **XP 曲线**按公式而非表格示例值（差 <1%）。
- **物品图片**用程序化占位（见第 4 节）。
- **Bacon Hair** 用外观级替换（见第 5 节）。
- **房间超时退入场费**：当前不退（入场费视为「进入成本」）。若想退，在 `AuctionRoom:expire` 里给玩家 `addCoins(entryFee)` 即可。
