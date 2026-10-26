# Bid Blox 内容审查报告（0.0.1 Beta）

> 审查时间：2026-10-25
> 审查方式：静态代码审查（`src\` 全部 52 个 Lua 文件 + 重点模块精读），按《BidBlox-GLM-内容审查提示词.md》的 8 个维度 / 5 部分输出格式执行。
> 行号均以磁盘 `src\` 源码为准（Rojo 真源）；涉及实际观感/手感/帧率的条目已标注「需实机验证」。

---

## 第一部分：总评

**一句话结论**：这是一个工程素养明显高于同体量 Roblox 游戏的 Beta 项目——Remote 校验、池化、缓存、状态机都做得像样——但**经济数学结构性必亏、三条数据毁灭/刷钱路径、以及多处反馈链断裂**，使它目前处于「能玩、但留不住人」的水平。

**完成度打分：6 / 10**
扣分集中在：经济数值平衡（-1.5）、存档容错（-1）、稀有度内容（-0.5）、UI 细节（-0.5）、反馈与音效接线（-0.5）。

**玩家最可能流失的三个节点**：

1. **第一局结算页**：盲拍数学上几乎必亏（见问题 #4），玩家赢下仓却看到净亏，且报错/亏损原因不可见（#8 statusLabel 被遮挡）——「我不知道自己做错了什么」。
2. **连败 2–3 局后**：败局零补偿零 XP、房费不退（#11），本金烧光后被锁死在 T1，而 T1 内继续出价仍会烧本金——连败螺旋无出口。
3. **升 2 级之后**：10 级需约 749 局 T1、升级唯一收益是 +2% 幸运、无等级金币奖励（#28），目标感断层；同时 Epic/Legendary/Mythic 内容坍缩（#13），长期收集动机不存在。

---

## 第二部分：问题清单（按严重度降序）

严重度：阻断 > 严重 > 高 > 中 > 一般 > 轻微。工作量：S < 30 分钟，M < 2 小时，L > 2 小时。

| # | 类别 | 严重度 | 位置 | 问题描述 | 玩家可见影响 | 修法 | 工作量 |
|---|---|---|---|---|---|---|---|
| 1 | 缺陷 | 阻断 | `AuctionRoom.lua:979-996` | abandonHaul 无条件 `addCoins(finalPrice)`，不查 pendingPayment 是否已扣；NoSpace/PaymentFailed/WinnerOffline 三条路径钱从未扣也全额退 | 满仓→赢拍→超时=白拿成交价，可无限循环刷币，经济崩坏 | `:980` 加判断：仅 `pendingPayment == nil`（已扣过款）才退，且退扣款时记录的实际金额；未扣款路径直接作废 | S |
| 2 | 缺陷 | 阻断 | `Persistence.lua:132-135, 299-307` + `GameManager.lua:275-289` | load 三次失败→Offline 兜底开空档→离开时 closeSession force-save 把空档写回库 | 载入瞬断（Roblox 常见节流）后重进，**原存档被空档永久销毁** | closeSession 对 `session.neverLoaded`（Offline 开的档）跳过最终写；或 save 前校验 `session.loaded` | S |
| 3 | 缺陷 | 阻断 | `Persistence.lua:113, 201-205` | sessionId 从存档继承（`:113`），锁判据 `lockId ~= myId` 恒为假→会话锁永不生效；load 也是裸 GetAsync 无锁检查 | 双开同账号并行玩、互相覆写、后写者赢，进度回滚；SESSION_LOCK_TIMEOUT=300 形同虚设 | load 时生成全新随机 sessionId（不采信存档值）；锁拒绝时返回专用错误，上层 kick 新 joiner | M |
| 4 | 缺陷 | 严重 | `AuctionRoom.lua:362` | NPC 估价基准 `basePrice = totalBasePrice, integrity = 100`（满价），但玩家只能按 `0.85 × finalPrice` 回收（integrity 均值 50.5%）→ NPC 上限/真实回收价值 = **2.68×** | 盲拍被 NPC 抬到上限附近平均多付 2.68 倍；实测 4,900 买 1,800 属正常方差非异常（推导见附录 A） | 一行修：`warehouseProbe.basePrice = self.totalValue`（或 ×0.85），使 1.15× 上限锚定真实回收价值 | S |
| 5 | 缺陷 | 严重 | `AuctionRoom.lua:398-435` + `:633-637` | placePlayerBid 不校验余额，结算时才发现付不起→abortBid 免费作废整轮，无惩罚 | 恶意/误操作可超余额出价毁掉整轮拍卖 | 入口加 `canAfford(amount)` 校验或冻结保证金 | S |
| 6 | 缺陷 | 严重 | `GameManager.lua:136-138` | saveProfile 遇 `"Unavailable"` 调 markClean→autosave 只写 dirty→DataStore 恢复后**永不重试** | DataStore 事故期间的进度静默全丢 | 删掉该分支的 markClean，保持 dirty 由 autosave 周期重试 | S |
| 7 | 缺陷 | 严重 | `Persistence.lua:301-306` + `GameManager.lua:242-258` + `Bootstrap.server.lua:813-820` | 离开时遇 AlreadySaving，closeSession 最终写失败且不重试；BindToClose 仅 0.25s 退让一次，failed>0 只 wait 2s | 关服/离开瞬间丢最后几十秒进度 | closeSession 轮询 saving 变 false 后补一次 force save（限时 ~3s）；flushAll 用满 30s 预算 | S/M |
| 8 | 缺陷 | 严重 | `UIBuilder.lua:1816-1831` | statusLabel（y0.931–0.959）与 LeaveButton（y0.910–0.968，x0.022–0.322）真重叠，按钮后创建渲染在上 | **出价过快/无效的错误提示（AUCTION_TOO_FAST、TOAST_INVALID）被 Leave 按钮盖住，玩家看不到失败原因** | statusLabel 上移或 leaveButton y 避让；需实机验证确认遮挡 | S |
| 9 | 缺陷 | 严重 | `MenuPage.lua:99` | 使用 `UIManager.showHint` 但头部未 require UIManager → 点击 Redeem 卡抛 "attempt to index nil" | 点兑换码卡：无任何提示 + 控制台报错 | 加 `local UIManager = require(...)` | S |
| 10 | 缺陷 | 严重 | `GameClient.client.lua:184` + `AuctionPage.lua:183` | 被超价音效双通路触发（Outbid 事件 + 页面状态翻转各放一次 BidOutbid） | 同一次被超价响两遍，回声感 | 删 GameClient:184 分支（保留页面本地检测，它还带 surprised 动作） | S |
| 11 | 缺失 | 严重 | `AuctionRoom.lua:671-711`（败局 `xpGained = 0`，无 addCoins） | 败局零补偿零 XP、房费不退（`RoomManager.lua:342`），无任何保底/低保金 | 连败螺旋：本金烧光锁死 T1，且 T1 出价仍烧本金 | Config 增 `LOSS_XP`（5）/ `LOSS_COIN_REFUND_RATIO`（0.2 房费返还） | S |
| 12 | 缺失 | 严重 | `Config.lua:240-246` + 全 src 无 `ownedCharacters[x]=true` 写入路径 | 四角色（含 Noob）解锁入口完全不存在：商店 tab status="soon"（`Config.lua:227`）、角色页未拥有 chip 直接隐藏（`CharacterPage.lua:44-69`）、服务端无购买处理 | 四个角色（含动画内容全部就绪的 Doge/Guest/Builder）玩家永远无法解锁 | 商店 characters tab 转 open + 加金币购买价 + 服务端 buyCharacter Remote（含校验）；注意 ShopPage.lua:370-373 详情弹窗按钮要一起改 | L |
| 13 | 缺失 | 严重 | `Config.lua:40-44` + `Item.lua:165-207` + `ItemViewport.lua:165-170` | 稀有度三层断裂：Mythic 0 物品+0 掉率（空壳）、Legendary 5 件但 0.01% 掉率不可得、Epic 5 件无专属视觉/机制（粒子只给 Legendary/Mythic） | 7 级品质坍缩为 4 级；图鉴/收集动机不存在 | T3 掉率调 Epic≈3%/Leg≈0.5%（有 5 件内容兜底）；Mythic 要么补内容要么从 ORDER 与 UI 移除；Epic 加粒子 | S |
| 14 | 缺陷 | 高 | `AntiCheatLogger.lua:148-161` + `SecurityManager.lua:44-52` | warn/kick/ban 全是 print 占位（"(placeholder, not enforced)"），trust 阈值打满也零执行 | 安全日志齐全（logSuspicious 40+ 调用点）但零处置，公开测试时作弊者无成本 | 先接最低限度：trust score 耗尽→kick | M |
| 15 | 缺失 | 中 | `Bootstrap.server.lua:519-590, 368-426` | BuyUpgrade/SellItem/SellItems 无 view/phase 门，竞价/清点期间可花/卖金币 | #1 刷钱链的进阶使能条件；也可能在扣款临界点造成 PaymentFailed 折腾 | 仿 ViewSelf（`:671-704`）模式加 data.view/room.phase 检查 | S |
| 16 | 缺陷 | 中 | `AuctionRoom.lua:590-595` | allNpcsGaveUp 提前落锤条件 `remaining < BIDDING_DURATION - 2` 语义可疑：开拍 2 秒后 NPC 全弃拍即提前结算 | 突兀提前结束拍品（需实机验证） | 复核条件意图，至少要求竞价进行过一段时间 | S |
| 17 | 缺陷 | 中 | `WarehouseGrid.lua:174-176, 217-284` | refresh() 无条件全量 Destroy+重建（T3 60 格 ≈200+ 实例），每点一格揭示就整格重建 | 需实机验证：T3 快速连点揭示偶发掉帧 | 拆 buildCells（仅网格尺寸变化时）与 paintItems（只改 Visible/样式） | M |
| 18 | 缺陷 | 中 | `UIBuilder.lua:1485-1486` | RoomPage NPC 名字标签节距 0.089 < 宽度 0.095，相邻标签盒子重叠 | "Camille" 这类 ≥6 字符名字必与下一个相撞 | 节距 ≥ 宽度，或截断 maxText | S |
| 19 | 缺陷 | 中 | `UIBuilder.lua:365-377` + `:898-993` | 移动端两处重叠：HUD 头像压玩家名 ≈16px；RoomsPage 卡 TierIcon 压 "N bidders" ≈15px | 手机竖屏 390px 下文字被图压住 | avatar/identity x 错开；TierIcon 改 anchor 布局 | S |
| 20 | 缺陷 | 中 | `UIBuilder.lua:1514-1522` | RoomPage SlotPopup 无 Active=true 无遮罩（对比 `:3427` 的 ItemPopupOverlay 有） | 弹窗开着点空白→穿透触发下层格子再弹窗 | 补 `Active = true` 或统一走 overlay | S |
| 21 | 缺陷 | 中 | `UIBuilder.lua:1908-1925` + `:2060-2074` | Haul/Inventory 汇总条两组 label 盒子重叠（0.48–0.70 / 0.70–0.75），相向对齐长文本相撞 | 选中数多+剩余空间小时字形相撞（需实机验证） | 两侧留 gap 或右对齐改固定锚 | S |
| 22 | 缺陷 | 中 | `UIBuilder.lua:2699-2728` | 设置页滑杆 minus/plus 仅 ≈18px 宽，且不支持拖拽（只绑 MouseButton1Click） | 移动端调音量需精准点击 18px 小目标多次 | min offset 尺寸 ≥36px + 支持拖拽 | S |
| 23 | 缺陷 | 中 | `Config.lua:78-80` → `NpcBidder.lua:41,257` → `AuctionPage.lua:151` | NPC 性格英文词（"Aggressive"/"Patient"/"Greedy"）直接上图，绕过 Loc，违反「文案走 Loc」铁律 | 三段性格词无法本地化/统一管理 | 客户端按 `npc.archetype` id 映射新 Loc 键 NPC_ARCHETYPE_*（服务端只发 id） | S |
| 24 | 缺陷 | 中 | `InventoryPage.lua:458-459` + `CharacterViewport.lua:112-119, 524-548` | buildItemGlyph 连续调用两次（tile 双倍重建）；viewport destroy 在 ownsFrame=false 时 Camera 残留（ShopPage.lua:65-72 为此打过手工补丁） | 换图标瞬时双倍 churn；长时间游玩 InstanceCount 缓涨（需实机验证） | 删重复调用；destroy 无条件 Destroy camera | S |
| 25 | 缺陷 | 中 | `Bootstrap.server.lua:191, 230, 243, 370, 398, 431, 521, 596` | 限流拒绝（除 SubmitBid 外）全部静默 return | 被限流玩家以为「点了没反应」，反复点→更久限流 | screenRequest 失败时 fireClient 通用 RateLimited toast（新增 Loc 键） | S |
| 26 | 缺失 | 中 | `Loc.lua:288`（死键）+ 全服务端 | 写库失败无任何客户端提示，`TOAST_SAVED` 是死键；仅 RequestSnapshot 的 persistence 字段可间接看出 | 玩家不知道进度没存上，退出即丢 | 最终失败分支 fire SaveState 事件 + 新 toast 键（客户端 GameClient:139 分发 showToast） | S |
| 27 | 缺陷 | 一般 | `Item.lua:130-139` + `AuctionRoom.lua:402` | 竞拍期快照暴露 quality+integrity，同品质池仅 5 件价差 ≤1.7 倍 → EV 可算到 ±20~30%；且玩家出价无最小加价限制（NPC 有） | 「盲拍」可被精确算期望，最优解退化为最后 1 秒 +1 狙击 | 竞拍期隐藏 integrity 只留品质+占格；或加玩家最小加价规则 | S |
| 28 | 缺陷 | 一般 | `Config.lua:202` + `Item.lua:167-171` | 10 级需约 749 局 T1（败局零 XP、无等级奖励）；Waste 掉率 40%（T1）占 1~3 格均价仅 33 | 等级曲线不可推进；格子被垃圾填充 | XP_REWARD 上调 50% 或败局给 XP；T1 Waste 掉率 40%→25% | S |
| 29 | 缺陷 | 一般 | `UIBuilder.lua:803` + `MenuPage.lua:56-58` | 菜单 Play 卡 "10 garages open" 恒为硬编码 10，不读真实房数（也违反「数值走 Config」） | 大厅显示的房间数是假的 | 改为 `Config.Rooms.ROOM_COUNT` 或服务端实际数 | S |
| 30 | 缺陷 | 一般 | `Loc.lua:226` | SHOP_TAB_CHARACTERS_DESC 承诺 "bought with Robux"，但 Marketplace.ENABLED=false（`Config.lua:386`） | 承诺不存在的付费购买，玩家可见误导 | 改为 "Unlock with coins — coming soon." | S |
| 31 | 缺陷 | 一般 | `UIBuilder.lua:1801-1803` | 快捷出价按钮 "MIN" 字面量绕 Loc；delta 100/500/2000 硬编码违反「数值走 Config」 | 出价增量改动需翻代码 | LOC 键 + `Config.Economy.BID_INCREMENTS` | S |
| 32 | 缺失 | 一般 | `GameClient.client.lua:144, 200-201, 213` + `RoomManager.lua:328` | 事件错位：BidFeed/FeedClear 有发无收（玩家看不到「谁在抬价」）；RoomSummary/AuctionWon/ItemWon/SettingsSaved 有收无发（死分支，其中 AuctionWon 音效永远不响） | 竞价氛围缺失（已知①）；死分支误导后续开发 | 做 BidFeed UI 时一起接 FeedClear；删除 4 个死分支 | M |
| 33 | 缺陷 | 一般 | `MenuPage.lua:102-104` + `ShopPage.lua:329-336` + `GameClient.client.lua:169-171, 185-188` | 反馈缺失：Trade 卡空 handler 零反馈；商店买不起无提示（UIError 已存在未用）；锁格/NPC 退出无音效 | 关键操作无回应感 | 空 handler 删除或禁用态；买不起接 UIError；补两个音效 | S |
| 34 | 缺陷 | 轻微 | `CharacterPage.lua:141-143` + `:124-129` + `ShopPage.lua:234-245` | 已拥有未装备角色无装备入口（流程断头）；角色属性瓦片两处都填玩家数据（已知②实锤：ShopPage 与 CharacterPage 同病） | 「买/解锁角色」后无处装备；属性瓦片语义错误 | 加「Equip」按钮；瓦片改填角色加成或明确「当前玩家加成」语义 | S/M |
| 35 | 缺陷 | 轻微 | `Loc.lua` 多处 | 同概念双键冗余 5 组（ROOMS_CLOSES vs ROOMS_CLOSES_IN、ROOMS_NEED vs ROOMS_ENTRY_LOCK、AUCTION_BIDS vs AUCTION_BIDS_COUNT、ROOMS_BIDDERS vs ROOMS_NPCS、CHAR_DEFAULT vs CHARACTER_BACON_NAME）；Slot/Space、Worth/Value、garage/room 术语不统一；大小写/dash 风格混用；"Unrealised" 英式孤例 | 文案维护成本、观感粗糙 | 定词表（建议 Space/Value/Garage）新键不再分裂；删冗余键需查引用 | M |
| 36 | 缺陷 | 轻微 | `Config.lua:67, 210` + `Config.lua:148` | 配置注释错位：Economy.SELL_BATCH_MAX 挂着 SELL_REFUND 的注释；Inventory.SELL_BATCH_MAX 注释写「每次升级增加的格子数」；BID_INCREMENT=10 与 NPC_RAISE_RATIO 等已无引用（第8轮 P3 已记） | 数值表可读性，易误调 | 修正注释、删除死配置 | S |
| 37 | 缺陷 | 轻微 | `ResultPage.lua:67-69` + `SecurityManager.lua:138-139` + `Bootstrap.server.lua:263-268` + `InputValidator.lua:147` | 小项合集：charCaption 仅 mount 时写一次（复用 viewport 时名字可能陈旧）；executeBid 成功后竞态失败冷却不回滚（多等 0.3s）；SelectLot/RequestStartAuction 双桶 openBid 频率可翻倍（状态机挡住仅噪音）；validateBidBeatsHighest 非 finite highestBid 放行 | 均为细节 | 各自一行修 | S |

### 干净面（审查确认无问题，免复查）

- 14+1 个 Remote 的类型/范围/归属校验齐全（`Bootstrap.server.lua` 逐个核对通过）。
- uid 伪造链路封闭：服务端生成（`PlayerInventory.newStack:33`），grantItem 不传 uid（`AuctionRoom.lua:828-839`），归属全走本人 inventory 索引。
- commitHaul 扣款+发货原子（无 yield、committed 标志防重放，`AuctionRoom.lua:783-845`）。
- 物品栏 95 格有 cardPool/rowPool 池化复用 + dataSignature 缓存；商店视口有 MAX_CARD_VIEWPORTS=6 预算。
- 服务端循环全事件驱动，无高频空转；全 src RenderStepped 仅 2 处自转、Heartbeat 1 处，均有 gate。
- TestData.lua 生产不可达（无 require）；服务端 toast 41 处全走 Loc，无漏网。

---

## 第三部分：Top 10 优先级（影响 ÷ 修复成本）

1. **#1 abandonHaul 退款校验（S）**——唯一「阻断级+一处改动」的刷钱洞，公开测试当天就会被发现；经济可信度归零级问题。
2. **#4 NPC 估价基准改 totalValue（S）**——一行修，直接决定核心玩法的数学方向；不修，其余所有经济调整都是在这条歪的基线上做。
3. **#2 Offline 空档覆写真档（S）**——唯一「永久性」数据损失（其余丢进度都可容忍），触发条件是常见的载入瞬断。
4. **#5 出价余额校验（S）**——一行防御，堵住毁房滥用。
5. **#8 拍卖页 statusLabel 遮挡（S）**——所有「为什么我的出价无效」的反馈都被它吞掉，是新手困惑的第一放大器。
6. **#11 败局补偿（S）**——一个 Config 项斩断连败螺旋，是留存的最大单项杠杆。
7. **#6 Unavailable markClean（S）**——删两行，消除 DataStore 事故期间的静默全丢。
8. **#10 被超价音效去重（S）**——竞价中最常触发的反馈，双响直接暴露「没打磨」的观感。
9. **#13 掉率表调整（S）**——一处 DROP_TABLE 数字，让 Epic/Legendary 从「不存在」变成「可追求」，支撑长期动机。
10. **#3 会话锁 sessionId（M）**——双开覆写虽低频但毁档性质恶劣；因是 M 成本排最后，建议随存档模块的下一次改动一起做。

---

## 第四部分：逐页 UI 体检表

| 页面 | 布局问题 | 信息缺失 | 观感问题 | 移动端风险 |
|---|---|---|---|---|
| 全局 HUD | 移动端头像压玩家名 ≈16px（`UIBuilder.lua:365-377`，#19） | — | 金币标签 390px 下可用宽 ≈29px，"999,999" 缩到 ~9px 字（`:426-431`，需实机验证） | 中 |
| MenuPage | 无越界 | Trade 卡空 handler；Redeem 卡点击抛错（#9）；Character 卡 COMING SOON 却可点进已完成页面 | 卡片无按下反馈（AutoButtonColor=false 仅 hover tween，`:703-769`，需实机验证手感） | 低 |
| RoomsPage | TierIcon 压 "N bidders" ≈15px（`:898-993`，#19）；tierPill 隐藏才避开 feeText 同位冲突 | startText 永久隐藏（设计内） | — | 中 |
| RoomPage | infoCard 两行左右文本盒子重叠 0.52–0.66（`:1430-1452`）；NPC 名字标签互撞（`:1485-1486`，#18）；SlotPopup 点击穿透（`:1514-1522`，#20） | — | — | 高（三处叠加） |
| AuctionPage | **statusLabel 被 LeaveButton 盖住（#8，P0）**；BIDDERS 头与 NPC 槽净空仅 ≈2.8px + 半透明槽底（`:1721-1750`，已知①量化：视觉重叠非几何重叠，把 NpcSlot y 0.175→0.20 即可） | BidFeed 无消费→玩家看不到「谁在抬价」（#32） | NPC 名+性格两行在 ≈45px 高槽内缩到 ~10px（需实机验证可读性）；五 NPC 槽每个仅 ≈45px 宽 | 高 |
| HaulPage | 汇总条两组 label 重叠 0.48–0.70（`:1908-1925`，#21） | — | 列表卡顶部按钮 ≈40×28px 低于触控下限 | 中 |
| ResultPage | 无硬伤 | — | charCaption 仅首次 mount 写入，复用时可能陈旧（低概率，#37） | 低 |
| InventoryPage | 汇总条重叠 0.70–0.75（轻微，#21） | — | 排序按钮 "LOW > HIGH" maxText 11 极小；itemPopup 右列 ≈114px 描述缩字（需实机验证） | 中 |
| ShopPage | 5 tab 纵排、detail 卡布局无越界 | 角色 tab status=soon 与实装不符；Skill 值显示 "SOON"（`ShopPage.lua:242`） | 已拥有角色点击无按压反馈 | 低 |
| SettingsPage | 无越界 | changelog 正文 4 行硬编码英文（`UIBuilder.lua:2797-2804`） | **滑杆 ± 按钮 ≈18px**（`:2699-2728`，#22）+ 不支持拖拽 | 高 |
| CharacterPage | chip 居中算法无越界 | 已拥有未装备无装备入口（#34） | 属性瓦片填玩家数据（#34） | 低 |

---

## 第五部分：我可以不做的（这个体量阶段不必做）

1. **整页 UI 池化/虚拟滚动重构**——物品栏已有 cardPool 复用+dataSignature 缓存，95 格当前方案够用；只有 WarehouseGrid 全量重建（#17）值得做拆分，且应等实机确认掉帧后再做。
2. **ItemViewport/NpcAnimator 的 RenderStepped/Heartbeat 优化**——全部有 gate，空转成本可忽略。
3. **多语言（zh locale）**——单 en 是 Beta 正确选择；现在只做「把字面量收进 Loc」和「删冗余键」两件为将来铺路的事即可，术语统一（#35）做到「新键不再分裂」即可，不必全量替换。
4. **Marketplace/Trade 系统**——ENABLED=false 不可达，`buyListing` 的复制 bug（买家扣款得货、卖家不删货不得钱，MarketplaceService.lua:165-208）挂账即可；但**启用前必须单独过审**。
5. **完整 DataStore session-lock 方案**——#3 的两行 sessionId 修复已消除最坏后果；成熟的搬迁保护可等多人在线后再投入。
6. **applyEffect 物品特效体系 / Skill 技能系统**——两者都是无调用者的休眠壳（Item.lua:155-156、Skill.lua:56,92-93），玩家无感知；先删或挂账，别为「未来功能」维护死代码。
7. **Mythic 品质补内容**——与其给 Mythic 编 5 件新物品，不如先从 UI 收掉或调掉率让 Epic/Legendary 活起来（#13）。
8. **T3 NPC 上限「形同虚设」的语义修正**——修完 #4 后上限锚点变了，先重测 NPC 梯子行为再决定是否调加价步长；现在动它是过早优化。
9. **四个客户端死分支（RoomSummary/AuctionWon/ItemWon/SettingsSaved）的「接线」**——正确动作是删除（S），不存在「把它们接上」的需求。
10. **60 张图标/模型的美术返工**——管线已验证可用；第 8 轮 P2 清单里的 NPC 造型细节（granny 头巾、dealer 格子衫等）属于锦上添花，排在所有 S 级问题之后。

---

## 附录 A：经济期望值推导（问题 #4 的数学）

物品池均价（Item.lua:165-207 Catalog，同品质池内均匀抽取）：
Waste 33 / Common 216 / Uncommon 1000 / Rare 4600 / Epic 13590 / Legendary 60840。

品质掉率（Config.lua:40-44）与每格期望 basePrice：
- T1 = .40×33 + .35×216 + .20×1000 + .05×4600 = **518.8**
- T2 = **1063**；T3 = **1620**

完整度期望（Item.lua:65-77）：luck=0 时 1~100 均匀，E=50.5%；`finalPrice = basePrice × integrity/100`（Item.lua:78）。
填充期望：占格 45%~95% 均值 70% × 总格数 24/36/60 → 16.8 / 25.2 / 42 格。

| 档位 | E[Σfinal] 标记价值 | 起拍价(=0.35×标记, Item.lua:81-84) | NPC 上限(=1.15×Σbase) | 卖出实收(×0.85) |
|---|---|---|---|---|
| T1 | ≈4,400 | ≈1,540 | ≈10,020 | ≈3,740 |
| T2 | ≈13,530 | ≈4,735 | ≈30,820 | ≈11,500 |
| T3 | ≈34,350 | ≈12,020 | ≈78,260 | ≈29,200 |

关键比值（三档相同，纯系数）：起拍价/标记价值 = **0.35**（起拍价捡漏稳赚 2.4×）；NPC 上限/标记价值 = **2.28×**；NPC 上限/卖出实收 = **2.68×**（全清仓口径必亏 63%）。

实测案例校验：4,900 买 15 件总值 1,800（净亏 3,100）——15 件均值 120/件远低于 T1 期望 487/件，是低完整度+垃圾占比高的 composition；T1 仓库价值标准差 ≈ ±2,000，1,800 只是 -1.25σ，**并非异常，而是结构**。

根因：`AuctionRoom.lua:361-366` 传给 NPC 的估价探针 `basePrice = totalBasePrice, integrity = 100`（满价），而玩家回收端是 `0.85 × finalPrice`（MarketplaceService.lua:46）。两个估值基准差 2.68 倍。

配套修法：① #4 一行修（基准改 totalValue）；② #11 败局补偿斩断连败螺旋；③ 可选——integrity 分布上移（30~100）整体抬高期望价值约 30%。三者全做后经济闭环转正。

## 附录 B：NPC 节奏与最优策略（背景结论）

- 25 秒竞价 + NPC 1.2~3.5s 思考 × 55% 出价率 × 15% 犹豫 → 每局约 5~25 次出价、价格爬升 1.5~3 倍起拍价——节奏健康，不会秒杀也不会磨满 420 秒（180/300/420 是房间存活时限不是竞价时长，Config.lua:109/121/133 vs :156）。
- 单步加价 ≤500 的硬帽使 T3 上限 78k 在时限内永远摸不到——上限约束只在 T1 小仓生效；修 #4 后需重测。
- 玩家出价冷却 1.0s < NPC 最小间隔 1.2s，玩家手速占优。
- 当前最优策略退化：算 EV → 最后 1 秒 +1 狙击（#27 两个成因）。

## 附录 C：与第 8 轮 P1 清单的交叉确认

| 第8轮 P1 项 | 本报告结论 |
|---|---|
| BidFeed 无 UI 消费 | #32 实锤，另发现配套 FeedClear 也无消费 |
| 三新角色无入口 | #12 升级：四个角色（含 Noob）解锁路径完全不存在，动画内容已就绪只差入口 |
| 商店角色瓦片显示玩家属性 | #34 实锤，且 CharacterPage.lua:124-129 同病 |
| 详情弹窗拖拽旋转未实现 | 维持挂账（S/M，输入处理） |
| buyListing 复制 bug | 维持挂账（不可达），启用前必须过审 |
| 文档「每 60s 自动存档」 | **与实现不符**：实际 180s+jitter≤20（Config.lua:371-372），建议改文档 |

## 附录 D：审查覆盖范围

- 维度1/5（玩法闭环+经济）：Config / Item / Quality / NpcBidder / LevelManager / AuctionRoom / GameManager / PlayerData / PlayerInventory / InventoryService / MarketplaceService。
- 维度6/7（存档+安全）：Bootstrap.server（14+1 Remote 逐个） / Security\* / Persistence / RoomManager / Net。
- 维度3/4（UI+文案）：UIBuilder（10 个 build*Page + HUD/弹窗） / Pages\* / UIManager / WarehouseGrid / UITheme / Loc / GameClient。
- 维度2/8（完成度+性能）：全 src 占位扫描（30 命中）/ Net.lua 事件表 × 消费点逐名核对 / SoundManager 调用点核对 / RenderStepped·Heartbeat·Viewport 全量 / 稀有度三层核查 / 角色入口证据链。
- 未覆盖：实机观感、帧率、Studio 内存态与磁盘一致性（均标注「需实机验证」）。
