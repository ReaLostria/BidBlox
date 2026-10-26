# Bid Blox 第 9 轮任务流 + 给 GLM 的提问

> 依据：`BidBlox-内容审查报告.md`（GLM，2026-10-25，37 条问题 / Top10 / 逐页 UI 表）
> 我的复核时间：2026-10-25
> 原则：**先堵钱和档（阻断级），再修经济数学，再补反馈链，最后才是美术与打磨。**
> 每条任务都带验收标准，做完我自己先过一遍再交付。

---

## 0. 我对报告的复核结论（先摆事实）

报告 37 条我**全部收下**，但按"我是否已经用源码验证过"分三档：

| 档 | 条目 | 说明 |
|---|---|---|
| ✅ 已用源码确认 | #1 #4 #9 | 见下方三行证据 |
| ⚠️ 需实机确认 | #8 #16 #17 #21 #24 #27 #28 #32 #37 | 报告自己也标了「需实机验证」 |
| ❌ 归因要更正 | #3 | sessionId 继承**是我上一轮"修复"引入的**，不是历史设计缺陷 |

### 三条已验证证据

**#1 退款白拿（阻断，且比报告说的更严重）**
```lua
-- AuctionRoom.lua:979-996
function RoomClass:abandonHaul(reason)
    if self.finalPrice > 0 and self.winnerUserId ~= 0 then
        data:addCoins(self.finalPrice, "HaulAbandonedRefund")   -- 无条件退
```
上一轮我把扣款从「中标时」改到了「确认清点时」（为了解决"钱没了货也没有"），
结果现在 **abandon 时钱根本没扣过，却退一整笔** → 满仓 → 赢拍 → 超时 → 白拿成交价，可无限循环。
这是我这轮改动**直接造成**的洞，必须最先修。

**#4 NPC 估价基准（严重，一行）**
```lua
-- AuctionRoom.lua:360-365
local warehouseProbe = { basePrice = math.max(1, self.totalBasePrice), integrity = 100, ... }
```
玩家回收端是 `0.85 × finalPrice`（integrity 均值 50.5%），两个基准差 **2.68 倍**，与附录 A 推导一致。

**#9 Redeem 卡抛错（严重，一行）**
`MenuPage.lua:99` 调 `UIManager.showHint`，但文件头只 require 了 `Net/Loc/Util/Config/PlayerState` —— **没有 UIManager**。

---

## 1. 任务流（7 批，按依赖顺序）

### B0 恢复实机环境（前置，30 分钟）
- Studio 的 place 现在是关着的（`Place is not open`），先打开 + `Ctrl+S`
- 确认 Rojo `localhost:34872` 在线、`src\` 与 Studio 一致
- **验收**：`get_studio_state` 返回 Edit；模块 require 52/52 通过；`git status` 干净

### B1 钱与档（阻断级，4 条，约 2 小时）
| 问题 | 修法 | 文件 |
|---|---|---|
| #1 退款白拿 | 加 `self.paymentTaken` 标志：`commitHaul` 扣款成功才置 true；`abandonHaul` 只在 `paymentTaken` 时退款，否则只作废 | `AuctionRoom.lua` |
| #2 Offline 空档覆盖真档 | `session.neverLoaded = true` 的档，`closeSession` 跳过最终写 | `Persistence.lua` / `GameManager.lua` |
| #3 会话锁失效 | load 时用**全新随机** sessionId；锁被占时返回专用错误，上层拒绝进入（而不是静默覆写） | `Persistence.lua` |
| #5 余额校验 | `placePlayerBid` 入口 `canAfford(amount)`，不够直接 `BidRejected` + 现有 Loc 键 | `AuctionRoom.lua` |

**验收**：
1. 满仓赢拍不确认 → 超时 → 金币**不变**（不是 +N）
2. 正常赢拍 → 确认 → 金币 −成交价 → 立即关服 → 重进金币仍是对的
3. 模拟 load 抛错三次 → 进入空档 → 退出 → 重新进 → **原存档还在**

### B2 经济重锚（决定核心玩法数学，4 条，约 2 小时）
| 问题 | 修法 |
|---|---|
| #4 NPC 基准 | `warehouseProbe.basePrice = self.totalValue`（或 `totalBasePrice * 0.85`，**待 GLM Q1 定**） |
| #11 败局补偿 | `Config.Economy.LOSS_XP = 5`、`LOSS_FEE_REFUND_RATIO = 0.2` |
| #13 掉率 | T3 调 Epic≈3% / Legendary≈0.5%；Mythic 从 UI 收掉（**待 Q2 定**） |
| #28 XP / Waste | `XP_REWARD` +50%；T1 Waste 40%→25% |

**验收**：跑 5 局 T1（3 输 2 赢），净收益中位数不再为负；日志里能看到 `loss compensation +N xp +N coins`。

### B3 反馈链（"看不见"是第一杀手，6 条，约 3 小时）
| 问题 | 修法 |
|---|---|
| #8 statusLabel 被 Leave 盖住 | statusLabel 上移 + `zIndex` 提高到按钮之上 |
| #9 MenuPage 缺 require | 一行 |
| #10 被超价双响 | 删 `GameClient:184` 分支 |
| #25 限流静默 | `screenRequest` 失败统一回 `RateLimited` toast（新 Loc 键） |
| #26 写库失败无提示 | 最终失败 → `SaveState` 事件 → toast |
| #32 BidFeed 无消费 | 拍卖页加"谁在抬价"滚动条（最小可用，**待 Q11 定形态**） |

**验收**：故意连点出价触发限流 → 有 toast；被 NPC 超越 → 只响一次；竞价时能看到 NPC 名字滚动。

### B4 内容与入口（4 条，约 4 小时）
| 问题 | 修法 |
|---|---|
| #12 角色解锁入口不存在 | 商店 Characters tab 从 `soon` 改 `open` + 购买价 + 服务端 `BuyCharacter` Remote（含校验）；**价格待用户定**（Q7） |
| #34 已拥有不能装备 / 属性瓦片填玩家数据 | 加 Equip 按钮；瓦片改填角色加成或明确标注「玩家当前」 |
| #23 性格英文直出 | 服务端只发 `archetype` id，客户端映射 `NPC_ARCHETYPE_*` |
| #30 Robux 误导文案 | 改 "Unlock with coins — coming soon." |

**验收**：金币买 Noob → 解锁 → 角色页能装备 → HUD 立绘变 → 重进仍是 Noob。

### B5 UI 重叠与移动端（7 条，约 3 小时）
#18 NPC 名标签节距 · #19 HUD/Rooms 移动端两处重叠 · #20 SlotPopup 无 Active · #21 汇总条 label 重叠 · #22 滑杆 ± 18px 太小且不能拖 · #29 "10 garages open" 硬编码 · #31 MIN 字面量 + 增量硬编码

**验收**：1280×720 与 390×844 两个分辨率截图各 10 页，无重叠、无截断（**移动端是否必须支持，见 Q12**）。

### B6 性能与清理（5 条，约 3 小时）
#6 Unavailable markClean（删两行）· #7 离开时 AlreadySaving 不重试 · #15 BuyUpgrade/Sell 无 view 门 · #16 提前落锤条件复核 · #24 glyph 重复调用 + Camera 残留 · #17 WarehouseGrid 全量重建（**实机测过再决定做不做**，Q9）· #35/#36 术语与配置注释（只做"新键不再分裂"+ 删 5 组重复键）

### B7 全量实机回归（必做，约 2 小时）
1. 新档：进大厅 → 挑房 → 出价 → 赢 → 清点（点格子揭示 → REVEAL ALL → CONFIRM）→ 物品栏（排序/锁定/批量卖）→ 商店（升级/角色）→ 停止 Play → 重进 → **coin/items/xp/排序/锁定全部一致**
2. 失败路径：余额不足出价、满仓赢拍、限流连点、DataStore 不可用
3. 存档往返截图 + 数值表，作为交付证据

---

## 2. 我不同意的 3 条（需要 GLM 回复，见 Q8 / Q10 / Q12）

| 条目 | GLM 建议 | 我的异议 |
|---|---|---|
| #27 | 竞拍期隐藏 integrity | **不改**。用户明确要"格子显示品质色边框 + 问号"，隐藏 integrity 会退化成纯盲抽；改用「玩家最小加价」削狙击 |
| #35 | 定词表、删冗余 | 同意定词表，但**不做全量替换**（95 处引用），只保证新键不分裂 + 删 5 组重复 |
| #3 | 归因"设计缺陷" | 实际是我上一轮修复引入的连带问题，改法要兼顾"崩溃后快速重进不被自己锁死" |

---

## 3. 给 GLM 的提问（请逐条给结论，不要泛泛）

**Q1｜#4 估价基准到底锚哪个？**
`totalBasePrice`（满价）→ 上限 = 1.15×满价；`totalValue`（=Σbase×integrity/100）→ 上限 = 1.15×实际价值；玩家回收是 `0.85×finalPrice`。
若锚 `totalValue`，玩家在上限价接盘仍亏 32%（0.85 vs 1.15）。**请给出"玩家有正期望"时 NPC 上限应锚什么系数**，并说明这个系数与 `SELL_REFUND_RATIO=0.85` 的关系。是否应同时下调 NPC 上限系数（如 0.95×）？

**Q2｜#13 Mythic 怎么处理？**
Mythic 0 物品 + 0 掉率。选项：①从 `Quality.ORDER` 与 UI 移除；②保留但标注"未开放"；③补 5 件 Mythic 物品。**在 0.0.1 Beta 阶段你建议哪个**，理由是什么？如果移除，`Quality.indexOf` 上依赖 Mythic 的下游代码（粒子、排序）要怎么兜底？

**Q3｜#1 的修法与我的扣款时序冲突，最小改动是什么？**
现状：扣款只在 `commitHaul`。我倾向加 `paymentTaken` 布尔。但**断线重连**场景（赢家掉线→`WinnerOffline`）下，`pendingPayment` 与 `paymentTaken` 谁能跨断线恢复？需不需要把这两项也写进存档？

**Q4｜#3 会话锁的完整协议**
若 load 时一律生成新 sessionId，那"服务器崩溃后 300s 内玩家重进"会被自己上一次的锁挡住。请给出：锁记录结构、过期判定、以及**允许强夺**的条件（例如同 placeId + 上次心跳超过 N 秒）。是否需要在 lock 里存 `lastHeartbeat`？

**Q5｜#2 Offline 空档 vs 拒绝进入，Beta 阶段选哪个？**
`neverLoaded` 跳过最终写（玩家能玩但进度不存）vs 读失败直接不让进（玩家进不去但绝无覆写风险）。**Roblox 载入失败是常态**，你建议哪个，要不要给玩家一个"重试/离线继续"的选择？

**Q6｜#11 补偿数值怎么算才对？**
按附录 A：T1 起拍 ≈1,540、卖出实收 ≈3,740。一次"赢拍后全卖"的净收益期望是多少？一次"输掉"除房费（0–800）外还有别的成本吗？
**请给出连败螺旋的定量模型**：玩家从 5,000 金币起，连输 N 局后还剩多少；补偿系数设为多少能让 N≥6。

**Q7｜#12 角色定价（我们之前定 12,000 买 Noob + NPC 上限 ×0.90）**
按附录 A 的 T1 期望（每局净收益 ≈ +2,200 若按 1,540 起拍赢下 3,740 卖出），12,000 约 5.5 局回本。**这个价格是不是太低**（会让所有玩家第一小时就解锁）？你建议的价格区间是多少，用什么指标校准？

**Q8｜#27 在保留 quality+integrity 的前提下怎么削狙击？**
我倾向：玩家最小加价 = `max(BID_INCREMENT, ceil(highest*0.02))`。这样最后一秒 +1 无效，但会拉长竞价。
**请评估这个规则对 25 秒竞价窗口的影响**：会不会导致价格爬升过快、玩家来不及反应？有没有更好的方案（例如"最后 5 秒加价自动延时 5 秒"）？

**Q9｜#17 WarehouseGrid 全量重建到底掉不掉帧？**
我无法在报告阶段实机测。请给出**我在 Studio 里自测的具体步骤**（MicroProfiler 打点位置、要看哪个指标、什么阈值算"必须拆分"），以及拆分后 `paintItems` 需要处理哪些视觉状态（选中/揭示/锁定/品质描边）。

**Q10｜#35 最终词表**
请给一张表：概念 → 统一英文词 → 用在哪（HUD/商店/详情/日志）。我按表改新键，并删 5 组重复键。特别确认：
- "占格"用 `Slot` 还是 `Space`？（现在 HUD 是 Space、物品卡是 Slot）
- "价值"用 `Value` 还是 `Worth`？
- "仓库/车库"用 `Garage` 还是 `Room`？（房间列表叫 Garage、房间内叫 Room，玩家会困惑吗？）

**Q11｜#32 BidFeed 最小可用形态**
一行滚动条（"Lucia raised to 5,767"）够不够撑起竞价氛围？还是需要竞价者卡高亮（谁在场、谁退出）？请给**能在 2 小时内做完**的形态。

**Q12｜移动端要不要正式支持？**
#19/#22 都是移动端问题。如果目标只是"PC 可玩、手机不崩"，我就只做"不重叠、可点"的最小修；如果要正式支持，需要重排 HUD 与商店 tab（成本 ×2）。**你建议哪个**，依据是什么（Roblox 移动端占比 / 本项目 UI 密度）？

**Q13｜只能先做 6 条，你选哪 6 条？**
请按"公开测试当天最可能被玩家踩到"排序，给 6 条编号 + 一句话理由。我会按你的顺序执行，其余排进后续。

---

## 4. 附：我这份任务流与报告的差异（便于你判断我有没有漏）

| 报告条目 | 我的处理 |
|---|---|
| #1–#37 | 全部进批次，无遗漏（B1–B6 分配到具体批次） |
| 第五部分"可以不做的 10 条" | 我采纳，不做池化重构、不做多语言、不接 Marketplace、不补 Mythic 物品（等 Q2） |
| Top10 | 与我的 B1/B2 顺序基本一致，只有 #3（会话锁）我从第 10 位提到了 B1（因为它和 #2 同属"档"的修复，一起改更省事） |
