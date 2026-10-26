# 《Bid Blox》竞拍框架 — 交接文档

> **版本：`0.0.1 Alpha`**（固定在 `Config.VERSION`，功能迭代不改这个值）
> 状态：已在 Roblox Studio 完成搭建与端到端测试
> 前身 Bid King 的所有命名已全部更名

---

## 1. 本轮改动总览

| 你的要求 | 实现 |
|---|---|
| 版本固定 0.0.1 Alpha | `Config.VERSION = "0.0.1 Alpha"`，HUD 显示 `v0.0.1 Alpha` |
| UI 接近竞拍之王 | 全站重构：深色卡片分层、拍品大图 + 稀有度色描边、**当前价 vs 市场价值百分比分档**（BARGAIN / FAIR / OVERPRICED）、实时竞价流水条、结算突出**赚了还是亏了** |
| 玩家物品栏 PlayerInventory | 新增 `PlayerInventory` 模块（60 格），竞拍赢下自动入栏，带买卖价与盈亏 |
| 市场售卖 / 玩家交易接口 | 新增 `MarketplaceService` + `TradeService`，含完整方法骨架与安全校验，开关默认关闭 |
| 服务器保存数据、重进金币不变 | 新增 `Persistence` 模块（DataStore + 会话锁 + 重试 + 离线兜底） |
| Auto Save 间隔 | **180 秒 + 0~20 秒随机抖动**，且只写"有改动"的存档 |
| 竞拍后自动保存 | 竞拍结算（赢家）后**立即写盘**；卖出物品后也立即写 |

---

## 2. 目录结构

```
ReplicatedFirst/
└── BidBloxLoading              (LocalScript)  开场加载动画（自建 ScreenGui）★

ReplicatedStorage/
└── BidBlox                      (Folder)
    ├── Config                   ★ 版本 / 经济 / 房间 / 竞拍 / 估值 / NPC / 物品栏 / 持久化 / 市场 / 交易
    ├── Util/
    │   ├── Loc                  ★ 本地化文本表（117 键）
    │   ├── Util                   工具（数值清洗 / deepCopy / 路径等待 / 千分位）
    │   ├── Net                    通信层（Remote 统一登记 + 自检）
    │   └── UITheme                UI 组件工厂
    ├── Modules/
    │   ├── Item                    起拍物 + 价值浮动 + 稀有度配色 + Catalog(9)
    │   ├── NpcBidder             ★ 竞拍者 NPC + 4 种性格原型
    │   ├── Bid                     出价记录
    │   ├── PlayerInventory       ★ 物品栏（ItemStack + 容量 + 锁定/挂单状态位）
    │   ├── PlayerData            ★ 玩家数据（含 inventory / stats / dirty 标记）
    │   ├── PlayerCharacter         玩家角色身份
    │   ├── Skill                   技能抽象基类
    │   └── PlayerState           ★ 客户端只读投影层
    ├── UI/
    │   ├── UIBuilder             ★ 5 个页面构建（HUD / 大厅 / 房间 / 竞价 / 物品栏 / 结算）
    │   ├── UIManager             ★ 页面队列 / HUD 刷新 / Toast
    │   └── Pages/
    │       ├── LobbyPage           房间列表
    │       ├── RoomPage            房内等待开局
    │       ├── AuctionPage       ★ 竞价（含盈亏分档、竞价流水、NPC 状态）
    │       ├── InventoryPage     ★ 物品栏（网格 / 概览 / 出售）
    │       └── ResultPage        ★ 结算（盈亏 / 入栏提示 / 未花钱提示）
    └── Remotes/                   12 个
        ClientToServer: SubmitBid / RequestStartAuction / JoinRoom / LeaveRoom / SellItem / ViewSelf
        ServerToClient: UpdateRoomState / SyncPlayerData / AuctionResult / BidFeed / GameEvent
        只读查询:       RequestSnapshot (RemoteFunction)

ServerScriptService/
└── BidBlox
    ├── Bootstrap                ★ 服务端入口（读档 → 可操作 → Remote → 定时任务）
    ├── Core/
    │   ├── Persistence          ★ DataStore 持久化（重试 / 会话锁 / 兜底 / autosave 循环）
    │   ├── PlayerInventory           见上（Modules 下）
    │   ├── AuctionRoom          ★ 单房间状态机 + NPC 竞拍 AI + 结算入栏
    │   ├── RoomManager          ★ 房间管理 + 进出房 / 开局请求 + registry
    │   ├── GameManager          ★ 玩家数据归属 + 存档读写 + 推送
    │   ├── InventoryService     ★ 物品栏业务层（卖系统 / 挂单 / 交易入口）
    │   ├── MarketplaceService   ★ 市场（系统回收已可用；挂单实现但默认关闭）
    │   └── TradeService         ★ 玩家交易（完整骨架，默认关闭）
    └── Security/
        ├── RateLimiter             按玩家 + 按通道限流
        ├── AntiCheatLogger         可疑日志 + logRoutine + 处罚接口
        ├── InputValidator          入参校验
        └── SecurityManager         安全总控 + 出价 / 房间校验链

StarterPlayer/StarterPlayerScripts/
└── BidBloxClient/GameClient     (LocalScript) 客户端唯一入口（5 页注册 + view 驱动）
```

★ = 本轮新增或重写

---

## 3. 数据持久化

### 3.1 保存策略（`Config.Persistence`）

| 参数 | 值 | 说明 |
|---|---|---|
| `AUTOSAVE_INTERVAL` | 180 秒 | 自动保存间隔。**只写脏档**，没变过的玩家不浪费写盘配额 |
| `AUTOSAVE_JITTER` | 20 秒 | 随机抖动，避免所有玩家同一秒集中写 |
| `SAVE_ON_AUCTION_END` | true | 竞拍结算后立即写（赢家必存） |
| `SAVE_ON_LEAVE` | true | 玩家离开必存 |
| `SAVE_RETRY_COUNT` / `DELAY` | 3 / 2s（指数退避） | 写失败重试 |
| `SESSION_LOCK_TIMEOUT` | 90 秒 | 会话锁，防止两服同时写导致回档 |
| `ALLOW_OFFLINE_FALLBACK` | true | DataStore 不可用时以新档继续，不卡加载 |

**立即保存的触发点**：竞拍赢下拍品、卖出物品、玩家离开。
其余走 3 分钟一次的 autosave（仅脏档）。

### 3.2 保存内容

```lua
{
  schemaVersion = 3, savedAt = <unix>, userId, name,
  coins, totalSpent, totalEarned,
  wins, losses, passedRounds,
  stats = { roundsPlayed, itemsWon, totalPaid, biggestWin },
  attributes = { level, experience, reputation },
  inventory = { maxSlots, stacks = { { uid, itemId, name, rarity,
                  baseValue, marketValue, paidPrice, acquiredAt,
                  roundId, source, listed, locked, metadata } }, ... },
  sessionId, sessionLockUntil,
}
```

`PlayerData:toSaveData()` ↔ `loadSaveData()` 已有往返测试覆盖（金币 / 物品栏 / 统计均无损）。

### 3.3 本地测试注意

**Controller 里本轮 Play 日志会出现**：
```
BidBlox: Failed to get DataStore - You must publish this place to the web to access DataStore.
BidBlox: Persistence unavailable - progress will NOT be saved.
```
这是**未发布地点的预期行为，不是代码问题**。要在 Studio 里验证存档，二选一：
1. **发布地点**（File → Publish to Roblox），之后 Play 即可读写；
2. **File → Game Settings → Security → Enable Studio Access to API Services** 勾上。

线上（已发布的正式服务器）无需任何额外设置。

---

## 4. 物品栏与预留接口

### 4.1 已开放

| 能力 | 入口 | 说明 |
|---|---|---|
| 竞拍入栏 | `AuctionRoom.settle` → `PlayerData:grantItem` | 赢家自动获得，物品栏满时**退款并记为流拍**（不会钱物两空） |
| 查看物品栏 | `InventoryPage` / `RequestSnapshot` | 网格展示：稀有度、买入价、现价、盈亏 |
| 卖给系统 | `SellItem` Remote → `InventoryService.sellItem` | 按市场价值 × `SELL_REFUND_RATIO`（0.85）返金币，立即存档 |

### 4.2 已实现但默认关闭

**A. 市场挂单**（`Config.Marketplace.ENABLED = false`）

```lua
-- 服务端调用
MarketplaceService.listItem(playerData, uid, price)   -- 挂单
MarketplaceService.cancelListing(playerData, listingId)
MarketplaceService.buyListing(buyerData, listingId)    -- 扣买家款、扣手续费、给卖家结算
MarketplaceService.getListings({ itemId = "..." })     -- 浏览
```
对应业务层入口：`InventoryService.listItem / cancelListing / getMarketListings`。
挂单中的物品会被标 `listed = true`，**不能重复出售**。

**B. 玩家间交易**（`Config.Trading.ENABLED = false`）

```lua
TradeService.propose(initiatorData, targetData, offerItems, offerCoins, requestItems, requestCoins)
TradeService.accept(trade, provider)
TradeService.confirm(trade, userId, provider)   -- 双方确认后自动 execute
TradeService.execute(trade, provider)           -- 原子交换，任一步失败整体回滚
TradeService.sweepExpired(provider)             -- 超时清理（已有定时任务在跑）
```
交易中的物品会被标 `locked = true`，期间不能出售也不能再次交易。

**要开放它们只需要**：把对应 `Config` 开关改成 `true`，再补 UI 按钮调用上面的业务层方法即可 —— 数据结构、状态位、安全校验、超时清理都已就位。

### 4.3 为后续功能预留的扩展点

| 想加什么 | 现成的东西 |
|---|---|
| 物品鉴定 / 强化 / 耐久 | `ItemStack.metadata`（自由 table，已随存档持久化） |
| 市场手续费 / 税率 | `Config.Marketplace.FEE_RATIO` |
| 交易限额 / 账号门槛 | `Config.Trading.MAX_COINS_PER_TRADE` / `MIN_ACCOUNT_AGE` |
| 银行 / 仓库扩容 | `PlayerInventory.maxSlots`（已随存档保存） |
| 成就 / 统计面板 | `PlayerData.stats`（roundsPlayed / itemsWon / totalPaid / biggestWin） |
| 新存档字段迁移 | `Config.SAVE_SCHEMA_VERSION` + `Persistence.migrate()` |

---

## 5. UI 说明（参考竞拍之王）

- **HUD**（每页共用）：头像 + 玩家名 + 金币 + 物品栏格数按钮 + 所在房间 + 版本号
- **大厅**：三张房间卡，带档位徽章、主题色条、实时人数 / NPC 数 / 状态、最近成交价
- **房内**：房间头卡、下一件拍品、竞拍者（NPC）卡片带性格标签与配色、玩家列表、START AUCTION
- **竞价**（核心）：
  - 左：拍品大图（稀有度色描边）+ 名称 + 稀有度徽章 + 市场价值 + 浮动倍数
  - 右：当前价（大字）+ **相对市场价值百分比分档**（绿=BARGAIN / 橙=FAIR / 红=OVERPRICED）
    + 最高出价人 + 倒计时进度条 + 出价输入 + 4 档快捷加价
  - 左下：竞拍者状态（LEADING / 出价额 / OUT）
  - 右下：**BID HISTORY** 实时流水（谁出的、出了多少，NPC 紫色 / 玩家白色）
- **物品栏**：概览条（格数 / 收藏总市值 / 浮动盈亏）+ 3×2 物品网格（稀有度色条、买入价、现价、盈亏、SELL 按钮）
- **结算**：结果横幅（LOT WON / OUTBID / PASSED IN）+ 成交价 + **盈亏徽章**（Profit/Loss/Break even）
  + 明细（估值 | 你付了 | 现值）+ 花费说明（Added to collection / No coins spent / 满格退款）

所有尺寸 `UDim2.fromScale` + `TextScaled`，手机 / 平板 / PC 一致。

---

## 6. 测试清单（均已实测通过）

| 用例 | 结果 |
|---|---|
| 开场加载动画 | `BID BLOX` 逐字母弹入，约 2.9 秒结束 |
| 房间列表渲染 | 3 个房间 + 档位徽章 + 人数 + NPC 数 |
| 伪造房号 `room_hacked` | 被拒（`RoomNotFound`），停留大厅 |
| 未开拍就出价 | 被拒（`InvalidGameState`） |
| 进房 / 开局 | RoomPage → AuctionPage，NPC 名单与性格正确 |
| NPC 竞拍 | 依各自心理价与预算轮流加价，逐个 OUT，日志可见退出价 |
| 赢下拍品 | 扣款 = 成交价，拍品入栏，HUD 格数 +1 |
| 未赢 | **金币完全不变**，结算页显示 "No coins spent" |
| 结算页 | `LOT WON / Profit 826` 或 `Loss 228`，明细与花费说明正确 |
| 物品栏 | 显示稀有度 / 买入价 / 现价 / 盈亏 |
| 卖给系统 | 按 85% 市场价值入账，物品栏清空，金币立即增加 |
| 重复卖出同一件 | 被拒，金币不变 |
| 存档往返 | mock DataStore：金币 3800、物品 1、wins 1 全部还原 |
| 写入重试 | 注入 2 次失败 → 第 3 次成功 |
| 保存节流 | 5 秒内重复请求被 `Throttled` 跳过（0 次写盘） |
| 会话锁 | 另一服务器持锁时拒绝覆盖 |
| 全量 require | 31/31 模块通过 |
| 文案一致性 | 91 处 `Loc.get` 调用，0 缺键，0 重复键 |

---

## 7. 本轮修掉的真实 Bug

1. **`UIManager.init` 永久挂起**：`ToastLabel` 是 `Toast` 的子节点，却写成 `screenGui:WaitForChild("ToastLabel")` → 客户端卡死。改为确定性 `FindFirstChild` + 明确报错。
2. **`PlayerState.applyServerData` 丢弃物品栏**：服务端一直在推送 `inventory`，客户端没有读取，导致"服务端已入栏、客户端物品栏空白"。
3. **`Loc` 表重复键**：`ROOM_PLAYERS` 被定义两次，后者覆盖前者，导致房间人数显示成 `PLAYERS`。
4. **`Loc.get` 多返回值**：`string.gsub` 返回两个值，用括号收口避免污染调用方。
5. **`Loc.get` 的 `%` 转义**：替换值含 `%`（如 "86%"）会抛 `invalid use of '%'` 并中断渲染。
6. **`UIBuilder` 里 `Frame` 补间 `TextTransparency`**：不存在该属性，直接报错。
7. **物品栏满时钱物两空**：赢家入栏失败时自动退款并记为流拍。
8. **`Persistence` 不可用时刷屏告警**：改为只提醒一次。

---

## 8. 部署提醒

**Creator Dashboard → Experience Settings → Security**，开启：
- [ ] `Enable Server-Side Anti-Cheat Enforcement`
- [ ] `Validate Client Execution Integrity`

平台级能力负责"运行环境是否可信"，本框架服务端校验负责"这次请求是否合法"，两者互补。

本地若要测试存档：**发布地点** 或 勾选 `Game Settings → Security → Enable Studio Access to API Services`。
