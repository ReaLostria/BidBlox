# Bid Blox 第 9 轮任务流 V2（已吸收 GLM 答复）

> V1：`BidBlox-第9轮任务流与GLM提问.md`（2026-10-25）
> GLM 答复：`BidBlox-第9轮提问答复.md`（Q1–Q13，含两处对我的数字更正）
> 本文 = **可执行版**：所有数值/协议/顺序已定死，不再留"待定"（除两处需用户拍板，见第 4 节）。
> 更新时间：2026-10-26

---

## 0. 相对 V1 的 9 处变更

| # | V1 写的 | V2 改成 | 依据 |
|---|---|---|---|
| 1 | `LOSS_FEE_REFUND_RATIO = 0.2` | **0.4** | Q6：0.2 在 T3 只撑 4.4 局，达不到「连输 6 局不锁死」；解不等式 r ≥ 0.394 |
| 2 | #4 只改一行锚点 | **只改一行，band 不动**；band 二步改写成"观测后触发规则" | Q1：同时降到 0.95× 仍无正期望（0.95 > 0.85 = B\*），会把游戏变成零期望抢时间游戏 |
| 3 | #13 Mythic「从 UI 收掉或补内容」 | **从 `Quality.ORDER` 移除**，字典条目全留 + 加一条脏数据兜底 | Q2：12 处引用逐一核过；`indexOf` 未知品质返 1、`color` 回落白，不会崩 |
| 4 | #2「neverLoaded 时 closeSession 跳过最终写」 | **网关设在 `Persistence.save` 入口**（一处封死 autosave/flush/closeSession 全部路径）+ HUD 常驻横幅 | Q5：只堵 closeSession 堵不全；且离线模式要"能玩但不存"，不是"不让进" |
| 5 | #3「load 时生成新 sessionId」 | 同向，但**必须同批加**：心跳 60s + TTL 300→**120** + `closeSession` 显式释放锁 + load 前置 advisory 检查 | Q4：只换 fresh id 不加释放 → 优雅离开 5 分钟内重进会被自己挡死 |
| 6 | #1 只加 `paymentTaken` | 再加**逐件 `pcall` 包 grantItem** | Q3：扣款后若 grant 抛错会被 `autoCommitHaul` 接成 `abandonHaul` → 退款 + 留货 = 复制 |
| 7 | #27「最小加价」待定 | **`max(BID_INCREMENT, ceil(highest×0.02))`**，服务端 + Validator + 客户端三处；「最后 5 秒延时」**已存在**（`maybeExtend`），不用做 | Q8：2% 只约束玩家，NPC 步长本就 4~9%；连点打满也只到 ~3,080，够不到天花板 |
| 8 | #35「定词表」 | 词表锁定：**Space=容量 / Size=物品占格 / Value=价值 / Garage=标的**，Slot 与 Worth 废弃；只删 5 组重复键 | Q10：`Slot 2×1` 语义错误（Slot 指不了 2×1） |
| 9 | 移动端「两种分辨率都要」 | **只做"手机不崩"最小修**（#19 两处重叠 + #22 触控尺寸按 `Config.UI.MIN_TOUCH_SIZE=44`） | Q12：正式支持等公开测试拿到设备分布再投入；全量重排成本 ×2 |

### GLM 对我两处数字的更正（我接受）

1. **每局净收益不是 +2,200，是 +400~650** —— 我漏算了 NPC 竞争（成交价会被抬到 2,300~4,600，中位 ≈2,900）。
   → 影响：Q7 里"12,000 ≈ 5.5 局回本"是错的，真实 ≈ **27 局 / 45~90 分钟**，这个价格其实**正好**。
2. **"上限价接盘仍亏 32%"应为 26%** —— `1 − 0.85/1.15 = 0.261`。

---

## 1. 锁定决策表（执行时照这张表，不再讨论）

| 编号 | 决定 | 关键常量 |
|---|---|---|
| #1 | `paymentTaken` 置位点唯一（`commitHaul` 扣款成功）；`abandonHaul` 只在 `paymentTaken` 时退款；`pendingPayment`/`paymentTaken` **不进存档** | — |
| #4 | `warehouseProbe.basePrice = math.max(1, self.totalValue)` | 硬顶 = 1.15×V，铁律语义更新 |
| #3 | fresh sessionId（永不读存档值）+ 心跳 60s + TTL 120s + closeSession 释放 + load advisory | `LOCK_HEARTBEAT=60`、`SESSION_LOCK_TIMEOUT=120` |
| #2 | Offline 分支登记 `neverLoaded` 会话；`Persistence.save` 入口拦截；HUD 横幅 | Loc `OFFLINE_MODE_BANNER` |
| #11 | 败局给 XP + 房费按比例返还 | `LOSS_XP=5`、`LOSS_FEE_REFUND_RATIO=0.4` |
| #13 | 从 `ORDER` 移除 Mythic；T3 掉率提 Epic/Legendary | `DROP_TABLE` T3: Epic 3% / Legendary 0.5% |
| #27 | 玩家最小加价 2% | `ceil(highest*0.02)`，与 `BID_INCREMENT` 取 max |
| #12 | 角色**入口骨架**先做，价格/特权等用户拍板（见第 4 节） | — |
| #35 | 按词表改新键 + 删 5 组重复键（单独一次提交） | — |

---

## 2. 批次（按 GLM Q13 的调度优先级重排）

### B1 钱与档（本次先做，约 3 小时）
顺序：**#1 → #5 → #9 → #2 → #3 → #7**

| 序 | 条目 | 改动 | 文件 |
|---|---|---|---|
| 1 | #1 | `self.paymentTaken=false`；`commitHaul` 扣款成功后置 true；`abandonHaul` 加 `if self.paymentTaken` 门；`grantItem` 逐件 `pcall` | `AuctionRoom.lua` |
| 2 | #5 | `placePlayerBid` 入口 `canAfford(amount)` → `BidRejected` | `AuctionRoom.lua` |
| 3 | #9 | `MenuPage` 补 `require UIManager` | `MenuPage.lua` |
| 4 | #2 | Offline 分支登记会话 + `save` 入口 `neverLoaded` 拦截 + 客户端横幅 | `Persistence.lua` / `GameManager.lua` / `UIBuilder.lua` / `GameClient` |
| 5 | #3 | fresh sessionId + 心跳 + 释放锁 + advisory | `Persistence.lua` / `Bootstrap` / `Config.lua` |
| 6 | #7 | `closeSession` 遇 AlreadySaving 轮询补一次（≤3s）；`flushAll` 用满 30s | `Persistence.lua` / `Bootstrap` |

**验收（必须实机）**
1. 满仓赢拍不确认 → 超时 → **金币不变**（不再 +N）
2. 赢拍 → 确认 → 金币 −成交价 → 立即关服 → 重进金额正确、物品在栏
3. 模拟 load 三次失败 → 进离线模式 → 横幅可见 → 玩 5 分钟 → 退出重进 → **原档完好**
4. 优雅离开 → 10s 内重进 → 直接进（不被锁）
5. 破产（金币 0）出价 → 被拒 + 有提示，不产生流拍

### B2 经济重锚（B1 之后，约 2 小时）
**#4 → #11 → #13 → #28**

1. `warehouseProbe.basePrice = self.totalValue`（一行）
2. `LOSS_XP=5` + `LOSS_FEE_REFUND_RATIO=0.4` + 败局文案
3. `Quality.ORDER` 移除 Mythic + T3 掉率（Epic 3% / Leg 0.5%）+ 脏数据兜底
4. `XP_REWARD` +50%；T1 Waste 40%→25%

**验收**
- 日志出现 `ceilingBase` 反映新锚；T1 连跑 10 局 `finalPrice ≤ 1.15V` 且 `P50(finalPrice/V) ∈ [0.5,0.8]`
- 玩家按「算清 V、出价 ≤ 0.85V」打 10 局，净收益中位数 > 0
- 输局金币不变、日志有 `loss compensation +5 xp`
- 品质图例/排序只出现 6 档

### B3 反馈链（约 4 小时）
**#8 → #10 → #25 → #26 → #32 → #27(最小加价)**

- #8 `statusLabel` 上移 + zIndex 高于 Leave 按钮
- #10 删 `GameClient` 的 Outbid 分支（保留页面本地）
- #25 限流拒绝统一回 `RateLimited` toast（新 Loc）
- #26 写库最终失败 → `SaveState` 事件 → toast
- #32 **3 行渐隐滚动条**（性格色圆点 + `"{name} raised to {amount}"`，最多 3 行 FIFO，4s 淡出，自己出价不进 feed）
- #27 最小加价三处：`placePlayerBid` / `validateBidBeatsHighest` / 客户端预检置灰

**验收**
- 连点出价触发限流 → 有 toast；被 NPC 超越 → 只响一次；竞价时 feed 可见且不残留
- 最后一秒 +10 被拒并提示；贴 5s 出价 → +5s（最多 2 次，35s 封顶）

### B4 内容与入口（骨架部分，约 3 小时；价格待用户拍板）
- #12 **只做骨架**：商店 Characters tab 可点进、卡片显示「解锁」态但按钮为 `COMING SOON`（因为价格未定）；服务端 `BuyCharacter` Remote 先写好并**默认关闭**（`Config.Characters.PURCHASE_ENABLED=false`）
- #34 加 Equip 按钮（已拥有角色可装备）+ 属性瓦片语义修正（改标「当前加成」）
- #23 性格改 Loc（服务端只发 archetype id）
- #30 删掉 "bought with Robux" 承诺

**验收**：已拥有角色能装备、HUD 立绘变、重进保持；未拥有角色显示 COMING SOON 且点击只提示；无 Robux 字样。

### B5 UI 重叠与移动端最小修（约 3 小时）
**#18 → #19 → #20 → #21 → #22 → #29 → #31**
- 验收：**390×844** 十页截图无重叠无截断 + 768×1024 抽查 3 页；滑杆 ± 按钮 ≥44px（`Config.UI.MIN_TOUCH_SIZE`）

### B6 性能与清理（约 3 小时，先测量再动手）
**先做 Q9 的打点**（`WHG_render` + MicroProfiler 五场景），按阈值决定：
- ≤3ms 不做 → 3~8ms 只做脏格增量 → >8ms 做完整增量（`paintItems` 8 种视觉状态见 Q9.3）
- 其余：#6（删 markClean 两行）· #15（BuyUpgrade/Sell 加 view 门）· #16（提前落锤条件）· #24（glyph 双调用 + Camera 残留）· #35（词表 + 删 5 组键）· #36（配置注释）

### B7 全量实机回归（必做，约 2 小时）
1. 新档全流程：大厅 → 挑 garage → 出价 → 赢 → 清点（点格揭示 → REVEAL ALL → CONFIRM）→ 物品栏（排序/锁定/批量卖）→ 商店（升级/角色 tab）→ 停 Play → 重进 → coin/items/xp/排序/锁定一致
2. 失败路径：破产出价、满仓赢拍、限流连点、DataStore 不可用
3. 输出验收数据表 + 截图，作为本轮交付证据

---

## 3. 不做（GLM 第五部分 + 我同意）

池化/虚拟滚动重构（除 WarehouseGrid 按测量结果）· ItemViewport/NpcAnimator 优化 · zh locale · Marketplace/Trade 接线 · 完整 DataStore 搬迁保护 · applyEffect/Skill 死代码 · Mythic 补内容 · T3 NPC 上限语义修正 · 四个死分支接线（改为删除）· 60 张图标美术返工

---

## 4. 需要你拍板的两件事（我不擅自决定）

**P1｜角色定价与档位**
GLM 建议：首档 **12,000** 维持（≈27 局 / 45~90 分钟，正好落在"首次会话内完成首购"），四档梯子 **12k → 35~40k → 110~130k → 350~450k**。
你之前说过「角色暂不定价，这方面我先保留」。→ **是否按这个梯子落地？** 不落地的话 B4 就停在骨架（按钮 COMING SOON）。

**P2｜Noob 特权要不要换**
现状：`Underestimated` = NPC 心理上限 ×0.90。
GLM 的数学指出：修锚后 NPC band 是 [1.05,1.15]×V，×0.90 → [0.945,1.035]×V，而 T1 常态成交价只有 0.6~0.75V —— **天花板在 T1 根本不参与定价，这个特权玩家感知不到**，而买 Noob 的恰恰是 T1 玩家。
建议改成（两个都上，均不破「NPC 天花板 ≥ 0.85V」不变量）：
- `NPC_RAISE_PCT` band ×0.9（4~9% → 3.6~8.1%，放缓抬价）
- `NPC think` 时间 ×1.15（犹豫更久）
→ **换不换？** 换的话 B4 一起做。

---

## 5. 风险与假设（写清楚，便于你判断我的判断）

1. **#4 锚点一改，T3 的"上限永远摸不到"会更明显**（加价步长 ≤500 对 34k 的仓是杯水车薪）。GLM 说"先修锚再重测"，我同意 —— B2 之后我会跑 3 局 T3 记录 `finalPrice/V`，如果 P50 < 0.5V 就说明 NPC 根本没竞争力，那时再议步长。
2. **离线模式的横幅**会让公开测试玩家看到"进度不会被保存"——这是**知情共识**，比静默丢档好，但可能劝退。GLM 选这条路，我接受，但会加一句"重启 Roblox 后再试"的引导。
3. **B1 的 #3 会引入"崩溃后最多等 2 分钟"的体验**。这是正确的安全取舍，但如果公开测试期间服务器频繁崩溃，2 分钟等待会被抱怨 —— 届时把 TTL 降到 60s（前提：心跳改 30s）。
4. **所有验收我都自己做一遍**（含停机重进），不会只跑 happy path —— 上两轮翻车就翻在"只验功能能跑通"。
