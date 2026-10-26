# BidBlox 第 9 轮 GLM 提问答复（Q1–Q13）

> 答复对象：`BidBlox-第9轮任务流与GLM提问.md`（DeepSeek，2026-10-25）
> 答复依据：本轮对 `src/` 的静态精读（AuctionRoom / NpcBidder / Persistence / GameManager / Config / Item / Quality / MarketplaceService / WarehouseGrid 全部重读过原文），外加 `BidBlox-内容审查报告.md` 附录 A/B 的既定数字。
> 标注约定：所有 `文件:行号` 均可直接 grep 定位；未实机验证的推断会显式标注【推断】。

---

## 0. 速览表（每问一句话结论）

| 问 | 一句话结论 | 落点批次 |
|---|---|---|
| Q1 | 锚 `totalValue`（一行必修）；**不要**同时降到 0.95×（数学上仍无正期望）；band 调整等观测数据后再做二步改 | B2 |
| Q2 | 选 ①：从 `Quality.ORDER` 移除，字典条目全部保留；下游 12 处引用逐一核对过，零风险 | B2 |
| Q3 | `paymentTaken` 方案成立；**不需要**写进存档（三条理由）；补一个"扣款后 grant 逐件 pcall"防二次洞 | B1 |
| Q4 | 完整协议：fresh sessionId + 心跳 60s + TTL 120s + closeSession 释放 + load 前置 advisory 检查；不需要 lastHeartbeat 独立字段 | B1 |
| Q5 | 选"离线继续"：neverLoaded 网关设在 `Persistence.save` 入口（一处封死全部写路径），配常驻横幅；重试/离线弹窗做 1.5h 版本 | B1 |
| Q6 | T1 输局零成本（费用=0），螺旋在 T3 才是数学问题：`LOSS_FEE_REFUND_RATIO=0.4` 才能做到 N≥6，0.2 不够 | B2 |
| Q7 | 12,000 不算低（修后约 1~1.5h 解锁，正合适）；"+2,200/局" 前提错了，真实 ≈ +400~650/局；重点是把梯子一次定齐 | B4 |
| Q8 | 采纳 `max(INCREMENT, ceil(highest×2%))`；"最后5秒延时" **已经存在**（maybeExtend）；不会拉快价格爬升 | B3 |
| Q9 | 给出 Studio 自测五步 + 阈值表；按实例数推断大概率落"必须拆"档，paintItems 需处理 8 种视觉状态（清单在内） | B6 |
| Q10 | 词表全表在内：占格用 **Space**、物品尺寸用 **Size**（Slot 废弃）、价值用 **Value**、标的用 **Garage**（Room 不再对玩家露出）；5 组重复键的留删逐组给出 | B6 |
| Q11 | 3 行渐隐滚动条（单行不够看），零服务端改动，2h 内可交付 | B3 |
| Q12 | 正式支持**暂缓**，做"手机不崩"最小修；依据与最小修清单在内 | B5 |
| Q13 | #1 → #4 → #8 → #5 → #9 → #2，六条理由逐条给 | 排程 |

**对你两处前提数字的更正**（不影响你的结论方向，但影响数值决策）：
1. Q7 的"每局净收益 ≈ +2,200"是零竞争假设（1,540 买入 3,740 卖出）。NPC 会竞争，真实 E[成交价] ≈ 2,600~3,300，每赢局净收益 ≈ **+440~1,100**，详见 Q6/Q7。
2. Q1 的"上限价接盘仍亏 32%"应为 **26%**（1 − 0.85/1.15 = 0.261）。

---

## Q1｜#4 估价基准到底锚哪个？

**结论：锚 `totalValue`（ΣfinalPrice），系数 band 暂不动；不要同步降到 0.95×。**

### 1.1 为什么锚 totalValue（这条没有争议，直接修）

- 根因行：`AuctionRoom.lua:361-366` 探针 `warehouseProbe = { basePrice = self.totalBasePrice, integrity = 100, ... }`。
- `NpcBidder.prepareForItem` 只读 `item.basePrice` 一个字段（probe 里的 integrity/quality/capacity 是死参数，不用改也不用心疼）。
- `NpcBidder` 的硬顶与个体天花板全部以 `basePrice` 为基数（`NpcBidder.lua:179-181` 附近：`amount = math.min(price + step, cap)`，cap 双保险 = min(个体 ceiling, basePrice×1.15)）。
- 所以改一行 `warehouseProbe.basePrice = math.max(1, self.totalValue)` 后：
  - NPC 硬顶：`1.15 × V`（原 `2.28 × V`）
  - 个体天花板 band：`clamp(1.05~1.15 × personality × luckDampen) × V`（原 `× 2.08~2.28 V`）
  - V = ΣfinalPrice（即玩家可回收口径的标记价值），T1 均值 ≈ 4,400（附录 A）
- 与 AGENTS.md 铁律的关系：**"NPC 上限绝不超过 basePrice × 1.15"** —— 换锚后硬顶 = 1.15×totalValue，铁律在新语义下继续成立，无需改规则文本（建议在 Config 注释里写明"basePrice 指仓库实现价值 totalValue"）。

### 1.2 系数与 SELL_REFUND_RATIO 的数学关系（你问的核心）

设 V = 仓库实现价值，玩家盈亏平衡出价：

```
B* = SELL_REFUND_RATIO × V = 0.85 × V        （T1 ≈ 3,740）
玩家接盘上限价的亏损 = 1 − 0.85 / cap系数
  cap=1.15V → 亏 26%     cap=1.05V → 亏 19%     cap=0.95V → 亏 10.5%
```

**关键设计判断：上限的作用不是保证玩家正期望，而是给"错误"定价。**
正期望的真正来源是：**常态成交价 < B\***。按附录 B 的 NPC 节奏（1.2~3.5s 思考 × 55% 出价率，25s+最多2次延时5s），时间窗口能把价格推到的位置 ≈ 起拍 × 1.5~3 ≈ **2,300~4,600**，中位 ≈ 2,900 ≈ 0.66V < 0.85V。知情玩家（integrity 可见，V 可算）在 B* 以下出手就有稳定毛利 ≈ 0.85V − 成交价。

**为什么不建议同时降到 0.95×：**
- 0.95V > B*（0.85V），NPC 仍会在你每一次理性出价之后继续抬——玩家只有"延时耗尽后的最后一秒抢拍"一条盈利路径，期望被压到 ≈ 0。数字上：NPC band 均匀降到 [0.85, 0.95]×V 时，玩家赢价 ≈ 0.80~0.90V，毛利 −5%~+5%，游戏变成零期望的抢时间游戏。
- 修锚是"消灾"，调系数是"调口味"，一次只动一个变量——这也是你自己第 8 轮待办里"先修 #4 再重测 NPC 梯子"的既定原则（报告"可以不做"第 8 条）。

**如果观测后确实要调 band，正确的调法（二步改，不是 0.95）：**
- 正期望条件公式：**玩家可稳定盈利 ⇔ 多数 NPC 天花板 < 0.85V**。
- 所以要的不是整体平移到 0.95，而是**拉开分布、把中位压到 B* 之下**：per-NPC band 从 `[1.05, 1.15]×V` 改为约 `[0.55, 1.00]×V`（性格/座次/luckDampen 决定个体落点），并加下限 clamp `ceiling ≥ 1.1 × startingPrice`（防止天花板低于起拍导致 NPC 集体沉默、allNpcsGaveUp 退化）。硬顶 1.15V 不动，铁律不破。
- 触发条件（决策规则，写进日志验收）：改锚上线后统计每局 `finalPrice / V` 与 `玩家净收益/V`，跑一周；若 **P50(净收益) < 0.10V** 或玩家胜率 < 45%，则执行 band 二步改；否则不动。
- 两种路径（只改锚 / 改锚+band）下的收入估计我在 Q6/Q7 里都算过，区间一致（+400~1,300/胜局），所以后续 Q6/Q7 的数值决策对两条路径都稳健。

### 1.3 验收

1. 日志出现 `ceilingBase=totalValue`（`AuctionRoom.lua:377` 的日志行会自动反映新锚）。
2. T1 连跑 10 局：`finalPrice` 全部 ≤ 1.15×V，且 P50(finalPrice/V) ∈ [0.5, 0.8]。
3. 玩家按"算清 V、出价 ≤ 0.85V"策略打 10 局，净收益中位数 > 0。

---

## Q2｜#13 Mythic 怎么处理？

**结论：选 ①——从 `Quality.ORDER` 移除，其余字典条目全部保留。**

### 2.1 理由（Beta 阶段视角）

- 三档掉率全是 0（`Config.lua:41-43`，T3 也只有 Legendary 0.01），且 `Item.lua` 物品池里没有 Mythic 物品 → 它是**玩家永远见不到的死内容**。0.0.1 的每一次 UI 露出都在传达完成度：排序菜单/品质图例里挂一个永远空着的最高档，比"不存在"更扎眼。
- ②（标注"未开放"）保留了全部暴露面，只加了一行解释文字——成本差不多，观感更差；③（补 5 件物品）是纯内容工作，与 B4 的预算冲突，而且 Legendary 60,840 的"天花板时刻"刚被 #13 调活，再插一层 Mythic 会稀释它。将来以"赛季/活动限定"回归，叙事上也比常驻空档好。

### 2.2 移除后的下游兜底（你问的重点，已逐一核对）

全 src `Mythic` 共 **12 处**，处置如下：

| 位置 | 处置 | 理由 |
|---|---|---|
| `Config.lua:22` `Quality.ORDER` | **移除 "Mythic"** | 唯一必改行；所有遍历 ORDER 的循环（排序、图例、品质徽章）自动收缩为 6 档 |
| `Config.lua:30` `COLORS.Mythic` | 保留 | 字典键查询，无人遍历 COLORS 本体；删了反而要防 nil |
| `Config.lua:34` `WEIGHT.Mythic=64` | 保留 | 同上 |
| `Config.lua:41-43` `DROP_TABLE.Mythic=0` ×3 | 保留 | `Quality.roll` 跳过 0 权重项（已核实），0 键无害 |
| `Config.lua:39` 注释 | 顺手改成"已收起，活动回归再启" | 防止后人困惑 |
| `Quality.lua:36` `Quality.Mythic` 常量 | 保留 | 见下方 indexOf 兜底 |
| `Quality.lua:5` 头注释 | 顺手更新层级说明 | 文档一致性 |
| `ConfigAssets.lua:109,123`（品质图集/槽位图 id） | 保留 | 未引用的资产 id，无害 |
| `ItemViewport.lua:168` 粒子表 Mythic 项 | 保留 | 按品质查表的 key，移除 ORDER 后永远不会命中 |

**indexOf 兜底（你问的"粒子、排序"）：** `Quality.indexOf` 对未知品质返回 **1（Waste）而不是 nil**（已核实源码），`Quality.color` 未知品质回落 Common 白。也就是说即使某处残留一个 `"Mythic"` 字符串，最坏表现是"排最底 + 白色"，**不会崩**。粒子表按 key 查询，查不到就不画，同样安全。

**最后一道保险（推荐加，1 行）：** `Item` 反序列化时 `if Quality.indexOf(q) == 1 and q ~= "Waste" then q = "Common" end`——防将来手工改档/回档脏数据。掉率为 0，正常永远触发不到。

### 2.3 验收

1. 物品栏排序下拉/品质图例只出现 6 档；
2. `py -3 tools/lua_syntax_check.py` 全绿；grep `Mythic` 仅剩字典与注释；
3. 新档 T3 连刷 20 局（改临时掉率 Epic/Legendary 拉满）无 nil 报错。

---

## Q3｜#1 修法与扣款时序冲突，最小改动？

**结论：`paymentTaken` 方案成立，3 行核心改动 + 1 处防二次洞；pendingPayment 与 paymentTaken 都**不需要**写进存档。**

### 3.1 最小补丁（按你给的方案落地）

```lua
-- RoomClass 构造（新增状态）
self.paymentTaken = false

-- commitHaul 现状 AuctionRoom.lua:813-821，扣款成功分支加一行：
if self.pendingPayment and self.pendingPayment > 0 then
    local paid, payResult = data:spendCoins(self.pendingPayment, "WarehouseWin")
    if not paid then
        return false, "PaymentFailed"      -- 没扣到钱：paymentTaken 保持 false
    end
    self.paymentTaken = true               -- ← 新增：全服唯一置位点
    self.pendingPayment = nil
end

-- abandonHaul 现状 AuctionRoom.lua:979-996，把无条件退款改为：
if self.paymentTaken and self.finalPrice > 0 and self.winnerUserId ~= 0 then
    data:addCoins(self.finalPrice, "HaulAbandonedRefund")
end
self.pendingPayment = nil
```

- 三条不扣款路径（NoSpace / PaymentFailed / WinnerOffline / NoPlayerData）在 `paymentTaken` 门下**自动**不再退款，不需要逐个改——这正是这个方案的优点：门设在钱的动作上，而不是枚举路径。
- 刷钱链现场复核（供你写验收用）：赢拍 → `resolveBid` 只记 `pendingPayment`（`AuctionRoom.lua:638`，不扣款）→ 满仓 → `autoCommitHaul` 装不下 → `abandonHaul("NoSpace")` → 原代码无条件 `addCoins(finalPrice)`（`:979-996`）→ 净赚成交价，可循环。补丁后此链退款为 0。
- `removePlayer` 的 `autoCommitHaul("PlayerLeft")`（`AuctionRoom.lua:301-332`）不受影响：那是扣款+发货的正常路径。

### 3.2 防二次洞：扣款之后绝不能再走 abandon

现在 `commitHaul` 扣款成功后还有 grantItem 循环（`AuctionRoom.lua:823-845`）。目前它是原子的（无 yield、`committed` 防重放，我在报告"干净面"里核过），**但**循环里任何一次抛错会沿 pcall 被 `autoCommitHaul` 接住转 `abandonHaul("AutoCommitFailed")` → 退款 + 已发到手的部分物品 = 复制。补一行防御：

```lua
-- commitHaul 的 grantItem 循环体逐件 pcall：
local ok, gErr = pcall(function() inventory:grantItem(...) end)
if not ok then warn("[commitHaul] grant failed: " .. tostring(gErr)) end  -- 记日志继续，绝不抛
```

单件发货失败 = 该件丢失但钱已付（极端边角，日志可追），**好过**退款+留货的复制。原则一句话：**paymentTaken=true 之后，abandonHaul 的退款分支永远不该被执行**——如果你想更狠，可以在 abandonHaul 里对 `paymentTaken` 情形直接 `error("unreachable: abandon after payment")`，让它在测试期就炸出来。

### 3.3 断线重连：两项状态谁能跨断线恢复？要不要进存档？

**都不需要，也都不应该。** 三条理由：

1. **房间生命周期内必结算。** 每条退出路径都在服务器侧闭环：竞拍中离开 → `abortBid`；清点中离开 → `autoCommitHaul("PlayerLeft")`（贪心装满、扣款、发货）；赢家彻底消失（registry 查无此人）→ `autoCommitHaul` → `WinnerOffline` → `abandonHaul`（`:936`）。`closeAndReplace` 之前，钱要么付了要么没付，不存在"悬置的 pendingPayment 等下个服务器接着处理"的状态。
2. **写进存档反而制造错误。** 若把 `pendingPayment` 持久化，重连玩家会被一台**已经不存在那个房间的服务器**扣款；而断点处（扣款与发货之间）服务崩溃，恢复到上次存档意味着"钱没扣、货没发"，两边一致，无损。
3. **commitHaul 的原子性兜住了崩溃窗口。** spendCoins 与 grant 循环之间无 yield（`:783-845`），`committed` 防重放；扣款后的存档由 `saveProfile("HaulCommitted")` 紧随其后。崩溃最坏丢的是"这一局从头再来"，不是账目错乱。

验收（并入你 B1 的验收 1/2）：满仓赢拍不确认 → 超时 → **金币不变**；赢家清点页直接关游戏 → 重进 → 金币 = 成交前 − 成交价（`PlayerLeft` 自动清点生效），物品在栏内。

---

## Q4｜#3 会话锁的完整协议

**结论：fresh sessionId（废继承）+ 心跳 60s + TTL 120s + closeSession 显式释放 + load 前置 advisory 检查。锁继续住在数据记录里（单键原子），不拆独立锁库；不需要独立 lastHeartbeat 字段。**

先确认你担心的事，而且比你写的更糟：`closeSession`（`Persistence.lua:299-307`）**从不释放锁**（只写不删，`sessionLockUntil` 残留 now+300）。当前因为 sessionId 继承（`:113`）锁检查恒等通过所以没人被挡；一旦按计划改 fresh sessionId 而不加"释放"，**优雅离开 + 5 分钟内重进也会被自己挡死**——所以释放和 fresh 必须**同一批**落地，缺一不可。

### 4.1 锁记录结构

不新增键，继续用玩家数据记录内的两个字段（save 的 UpdateAsync 本来就是单键原子 check-and-set，拆独立 `lock_<userId>` 键等于引入第二个失败点）：

```lua
-- record（现有字段沿用）
sessionId        : string   -- 每次会话新随机生成（uuid 或 HttpService:GenerateGUID(false)）
sessionLockUntil : number   -- = 最近一次心跳/写盘时刻 + LOCK_TTL（它本身就是 lastHeartbeat+TTL）
savedAt          : number   -- 已存在，仅诊断用
```

**"要不要存 lastHeartbeat"——不需要。** `sessionLockUntil > now` 这个判定里已经编码了心跳新鲜度；独立字段只服务日志，不值得多一次写。

### 4.2 常量

```lua
Config.Persistence.LOCK_HEARTBEAT     = 60   -- 心跳周期（秒）
Config.Persistence.SESSION_LOCK_TIMEOUT = 120  -- = 2×心跳（从 300 下调）
```

### 4.3 流程（五处改动）

1. **load 前置检查（advisory）**：`GetAsync` 读记录，`sessionLockUntil > os.time()` → 返回专用错误 `"SessionLocked"`，Bootstrap 捕获后 kick + Loc 新键（如 `KICK_SESSION_LOCKED = "Your profile is open on another server. Try again in ~2 minutes."`）。它是为了体验（别让玩家先进来玩半天再发现存不进），**权威判定仍在 save 的 UpdateAsync**（防 TOCTOU）。
2. **load 成功（修 `:113`）**：`sessions[userId] = { loaded = true, sessionId = newGuid(), ... }`——**永不读 `data.sessionId`**。继承就是你上轮引入的洞：它让锁检查恒真通过，等于把锁整体短路。
3. **心跳**：每玩家一个轻循环，60s 一次 `UpdateAsync` 只碰 `sessionLockUntil = now + 120`。成本 1 写/分/人，Roblox 配额（60 + 10×人数 写/分）下可忽略。**与 dirty 无关地跑**——这正是心跳存在的意义：挂机玩家不产生存盘，`savedAt` 会陈旧，但心跳不会。
4. **save 的锁检查（`:198-203` 原样保留）**：`lockUntil > now and lockId ~= myId → error`；写成功顺带续期（`:206` 已做）。
5. **closeSession 释放（`:299-307` 新增）**：最终存盘后（含 #7 的重试修完后）补一次 best-effort `UpdateAsync` 置 `sessionLockUntil = 0`，pcall 包住——失败由 TTL 120s 兜底。

### 4.4 过期判定与强夺条件

- **唯一强夺规则：`now > sessionLockUntil`（过期即夺）。**
- 不存 placeId/jobId、不做跨服存活探测：单 place 项目没有"同 placeId"判别的用武之地，jobId 跨服务器无法验证存活，加了只是假安全。
- 崩溃场景：服务器死亡 → 心跳停 → 锁 ≤120s 过期 → 重进放行。**最坏等待 2 分钟**，且崩溃场景下内存态本来就丢了、可丢的只有"上次存盘之后"的进度——等待成本可接受。
- 优雅离开：显式释放，**瞬时**重进。这就是对"崩溃后快速重进不被自己锁死"的正解：不是靠信任旧 sessionId（那是把锁变成摆设，两个服务器拿同一个 id 互不设防），而是"优雅走=立刻还锁，崩了=最多等 2 分钟"。
- 部署迁移：线上旧记录带着旧 sessionId + 300s 锁，上线后第一次冲突最多等 5 分钟自然过期，一次性成本，不做迁移代码。

### 4.5 验收

1. 优雅离开 → 10s 内重进：直接进（旧协议会挡 300s）。
2. 模拟崩溃（Play 停止不留存档）→ 130s 内重进：提示 SessionLocked；130s 后重进：放行。
3. 双端同账号（两个 Studio 客户端）同时进：后到者被 advisory 拒绝，先到者全程读写正常。

---

## Q5｜#2 Offline 空档 vs 拒绝进入

**结论：Beta 选"离线继续 + 全链路禁写"，反对"读失败不让进"。但你任务流里写的"`neverLoaded` 的档 `closeSession` 跳过最终写"**堵不全**——真正稳的做法是把网关设在 `Persistence.save` 入口，一处封死所有写路径。**

### 5.1 为什么不选拒绝进入

- Roblox 的 DataStore 503/限流是**常态扰动**而非异常：重试 3×1.5s（现有 `LOAD_RETRY`）失败后，往往再等 30s 就恢复。拒绝进入等于把一次 10 秒的抖动放大成"这游戏进不去"——公开测试日恰好是负载最高、DataStore 最容易抖的一天，你会亲手把技术故障变成首因差评。
- 离线模式 + 明示横幅，是把风险变成**知情共识**；拒绝进入是把风险变成**流失**。

### 5.2 现状的确切覆盖路径（比报告里写的更窄，好消息）

逐条核过 `Persistence.lua`：
- Offline fallback（`:132-135`）**不创建** session 条目（`sessions[]` 只在 load 成功时建立，`:106` 附近）；
- 因此 autosave/scheduleSave→`saveProfile` 已被 `NoSession` 门挡住（`GameManager.lua:123-125`）——**这条路径今天是安全的**；
- **真正的覆写向量是 `closeSession(player, payload)`**（`GameManager.lua:275-289` 的 `onPlayerRemoving` 传入 payload）：它绕过 `saveProfile` 直接 `Persistence.save`，`session=nil` 照写不误，用空档覆盖真档。

### 5.3 修法（网关设在 save 入口）

```lua
-- (a) Persistence.load 的 Offline 分支（:132-135）：登记"从未装载"的会话，而不是裸返回
sessions[userId] = { loaded = false, neverLoaded = true, sessionId = newGuid() }
return nil, "Offline"     -- 上层照旧开新档，行为不变

-- (b) Persistence.save 入口新增一处（覆盖 autosave / flushSave / closeSession / 未来一切调用方）：
if session and session.neverLoaded then
    return false, "NeverLoaded"
end

-- (c) GameManager.saveProfile 的静默分支（:133-138）把 "NeverLoaded" 与 Throttled 并列，
--     避免 autosave 每 3 分钟刷一条 warn；数据保持 dirty（无副作用）

-- (d) closeSession 收到 "NeverLoaded"：log("offline session discarded (neverLoaded)")，
--     清 sessions 条目，不当作错误
```

- (a)+(b) 之后：**整局一个字节都不会落盘**（不只是最终写），玩家可玩、商店可买、拍卖可打，退出全弃——这是知情共识下的"试玩模式"。
- 附带边角：离线会话不写盘，也就不会刷新锁；上一段真实会话残留的锁会自然过期（≤120s，Q4 新协议）。真实会话的第一次写会覆盖它。无需处理。

### 5.4 要不要给"重试 / 离线继续"的选择？

**给，但分两级：**
- **必做（Beta）**：重试 ×3（已有）→ 失败自动进离线模式 + HUD 常驻横幅（Loc 新键 `OFFLINE_MODE_BANNER = "Save failed — progress won't be saved this session"`，由 `sessions[userId].neverLoaded` 驱动）。零交互成本，先消灭"静默丢档"。
- **值得做（1.5h，B1 有富余就上）**：三级弹窗 `[Retry] [Play offline] [Quit]`。多数载入失败是瞬态，一个 Retry 按钮能把大部分会话拉回正轨；"我知道进度不存"的明示选择，能把事后客诉（"我玩了俩小时全没了"）变成事先同意。B1 排不下就进 post-Beta，横幅版已把最坏情况封死。

**不要做的**：离线模式里禁消费/禁拍卖——制造一个"半残游戏"比"不保存的完整游戏"更伤测试反馈质量。

### 5.5 验收

1. 断网起服（或临时把 `Persistence.available` 置 false）→ 进游戏玩 5 分钟、买一件、拍一局 → 退出 → 恢复网络重进 → **原档完好，离线进度全弃**；
2. 离线期间 output 无 save warn 刷屏（(c) 生效）；
3. 横幅全程可见。

---

## Q6｜#11 补偿数值怎么算？

**结论：T1 输局在金币上是零成本（费用=0），"连败螺旋"在 T1 不存在，存在的是无收入停滞；螺旋是 T3 的数学问题。`LOSS_FEE_REFUND_RATIO = 0.4`（不是 0.2）才能做到"从 5,000 起连输 6 局不触锁死线"；`LOSS_XP=5` 采纳，另说明它救的是进度不是金币。**

### 6.1 一次"赢拍后全卖"的净收益期望（修后口径）

锚修完（Q1）后，T1：V≈4,400、起拍 S≈1,540、卖出实收 R≈3,740、房费 F=0。

- **E[成交价 | 你参与竞争]**：NPC 节奏在 25~35s 窗口把价格推到起拍 ×1.5~3（附录 B 实测节奏），即 **2,300~4,600，中位 ≈2,900**。你说的"按 1,540 起拍赢下"只在全员秒弃时发生，不是期望口径。
- **E[净收益 | 赢且全卖] = 3,740 − 2,900 ≈ +800**（区间 +440~+1,100）。
- 每局期望 = w×800 + (1−w)×0（T1 输局零成本），w=0.5~0.7 → **+400~560/局**；有效 20~30 局/小时 → **专注玩家 +8k~17k/小时，休闲 +4k~7k/小时**。这就是后续 Q7 定价与 B2 验收的收入基准。

### 6.2 输掉一局，除房费外还有什么成本？

**金币上没有。** 全源码只有三个扣钱点：入房费（`AuctionRoom.lua:286-289`，仅 >0 时）、成交扣款（`commitHaul` `:813-821`）、消费（商店）。被超价不扣款、流拍不扣款、T1 房费=0。真实成本是三项隐性的：
1. **时间**（60~90s/局）；
2. **XP=0**（败局零经验，`resolveBid` 败方路径 xpGained=0）→ 进度停滞；
3. **不可读性**（#8 statusLabel 被盖住，玩家看不懂自己为什么输）——留存杀伤最大的其实是这条，所以 B3 与 B2 同等重要。

### 6.3 连败螺旋定量模型

锁死线的定义：金币 < 该玩家还能赢的最低门槛。T1 起拍区间 = 0.35×V，V∈[2,830, 5,970]（填充 45~95%）→ **S ∈ [990, 2,090]，取最坏 2,090 + 100（加价余量）≈ 2,190 为锁死线**。

| 档位 | 房费 | 净亏/局（r=补偿率） | 从 5,000 到锁死线可连输局数 N = (5,000−2,190)/(F×(1−r)) |
|---|---|---|---|
| T1 | 0 | 0 | **∞**（无螺旋；停滞问题，见 6.4） |
| T2 | 250 | 250(1−r) | r=0 → 11.2 局；r=0.2 → 14.1；任意 r 都 ≥6 ✅ |
| T3 | 800 | 800(1−r) | r=0 → 3.5；**r=0.2 → 4.4 ❌**；r=0.3 → 5.0 ❌；**r=0.4 → 5.8≈6 ✅**；r=0.5 → 7.0 ✅ |

解不等式 (2,810)/(800(1−r)) ≥ 6 → **r ≥ 0.394，取 0.4**。
（若你把锁死线画在 T1 平均起拍 1,540 而非最坏 2,090，r=0.3 即可；但按最坏值设计才叫下限保障。）

**给 B2 的数值：`LOSS_FEE_REFUND_RATIO = 0.4`（T3 单局净亏 480，T2 150），`LOSS_XP = 5`。**
- 你原案 0.2 在 T3 只撑 4.4 局，达不到你自己定的 N≥6；
- 不建议 0.5 以上：补偿太厚会鼓励"摆烂刷经验"，0.4 时 T3 六连败净损 2,880，肉痛但可恢复；
- `LOSS_XP=5` 的意义：升 2 级要 100 XP（`XP_BASE=100`，`Config.lua:202-206`）→ 20 局败仗也能升级 → luck 增长 → integrity 期望上移 → 收入能力恢复。**它救的是"还有理由玩下去"，不是金币**——这句写进 Loc 的补偿文案里。

### 6.4 T1 停滞问题的真正解（不靠补偿）

T1 玩家金币 < 990（最低起拍）时永久无法赢拍，补偿也无济于事（费用已是 0）。防线有二，都在你既定任务里：
1. **Q1 修锚后的 T1 结构性 +EV**：从 1,000~2,000 金币起步的玩家打"低价值仓"（V 偏低、S≈990 的局）仍能正期望回血——前提是 NPC band 别把盈利空间堵死（Q1 二步改的观测指标就在防这个）；
2. **B2 的 #28（Waste 40%→25%）与 #13（Epic/Legendary 提率）**抬高 V 分布下沿，等于抬高"还能玩的最低金币"门槛之下的生存率。
不建议加"救济金"式直补：它会被刷金币攻略盯上（送小号连环败领钱），Beta 别开这个口子。

### 6.5 验收（细化你的 B2 验收）

1. 改后 T1 五局（3 输 2 赢）净收益中位数 > 0，且输局金币**完全不变**、output 出现 `loss compensation +5 xp`；
2. T3 模拟六连败（金币 5,000 起）→ 第 6 局仍能付 800 房费 + 起拍加价；
3. 数值表截图存档（r=0.4、F 表、锁死线 2,190 的推导注释写进 Config）。

---

## Q7｜#12 角色定价

**结论：12,000 不算低，保留。"+2,200/局"的前提错了——真实 ≈ +400~650/局（Q6 口径），12,000 ≈ 20~30 局 ≈ 专注 40~90 分钟解锁，恰好落在"首购应发生在第一次会话内"的设计区间。真正要防的不是"第一小时就解锁"，而是梯子断层——建议本次把四档一起定死。**

### 7.1 校正回本测算

- 每局期望（T1，修后）：赢率 w≈0.5~0.7 × 净 +800 − 输局 0 → **+400~560/局**；
- 12,000 ÷ 450(中值) ≈ **27 局 ≈ 45~90 分钟专注游玩**。你算的"5.5 局回本"用的是零竞争收益，是上限不是期望。
- 顺带回答隐含问题：这个回本速度对"首个角色"是**正确偏快**——首购的教学意义（学会金币是拿来花的）大于经济意义，玩家第一次会话结束前应该完成一次有意义的消费。

### 7.2 Noob 特权 ×0.90 上限的有效性检验（你定过的方案，我补个数学）

修锚后 NPC band = [1.05,1.15]×V，×0.90 → **[0.945, 1.035]×V**。两个结论：
1. **安全**：0.945V > B*=0.85V，特权不会把 NPC 天花板压到玩家盈亏平衡之下（否则等于"买了必赚"，拍卖失去张力）。这条要写成一个设计不变量：**角色特权不得使 NPC 天花板 < 0.85V**；将来若按 Q1 二步改把 band 降到 [0.55,1.00]，×0.90 → [0.495,0.90]，0.90 仍 > 0.85，勉强安全；若 band 再降到 [0.45,0.95]，×0.90 → 0.855 ≈ B*，**特权将逼近"无风险赢"，需要重调**——把这条依赖写进角色配置注释。
2. **体感存疑**：T1 常态成交价 ≈0.6~0.75V（时间窗决定），天花板 [1.05,1.15]V 在 T1 几乎不参与定价——**×0.90 在 T1 是个感知不到的特权**，而买 Noob 的恰恰是 T1 玩家。建议给 Noob 换/加一个每局都摸得到的分量，例如：`NPC_RAISE_PCT band ×0.9`（4~9% → 3.6~8.1%，直接放缓抬价速度）或 `NPC think 时间 ×1.15`。两个都上也可以（都不破 0.85V 不变量）。

### 7.3 建议价格区间与校准指标

- **区间：首档 12,000 维持；四档梯子 12k → 35~40k → 110~130k → 350~450k（每档 ≈ 上一档 2.8~3.2 倍）。**
- 梯子依据：修后专注收入 ≈ 8k~17k/h，休闲 ≈ 4k~7k/h。第 n 档价格 ≈ 玩家在该档解锁时点 3~6 小时的预期收入，总梯子 ≈ 470k ≈ 专注 30~40 小时——给 Beta 留出两周量级的成长纵深，且每一档都"够得着但不轻松"。
- **校准指标（上线后看这四个数）**：
  1. 首购时间中位数：目标 45~90 分钟；
  2. D1 首购渗透率：目标 50~70%（低了=太贵或欲望不足，高了=太便宜）；
  3. 特权回本：≤ 购买时点 3 小时收入；
  4. 顶档持有率（两周）：目标 <10%（ aspirational 挂件）。
- 数据源用 Roblox 自带 Analytics（Funnel/Economy 事件）即可，不必自建。

### 7.4 验收（并入 B4）

买 Noob → 解锁 → 装备 → HUD 立绘变 → 重进保持；特权数值在 Config 有注释（含 0.85V 不变量与 band 联动警告）；若采纳 7.2 的换特权，补一条"同局 NPC 抬价步长可见变小"的人工对照。

---

## Q8｜#27 保留品质+完整度的前提下怎么削狙击

**结论：采纳你的 `max(BID_INCREMENT, ceil(highest×0.02))`；它不会拉快价格爬升（数字在下面）；你提的备选"最后 5 秒加价延时 5 秒"**已经存在**——`maybeExtend`（`AuctionRoom.lua:501` 起，`EXTEND_ON_LATE_BID=5 / EXTEND_BY=5 / MAX_EXTENSIONS=2`，玩家出价路径 `:422`、NPC 路径 `:469` 都在调用），总窗口上限已是 35s。所以这条的任务只剩"最小加价"本身。**

### 8.1 对 25 秒窗口的定量影响

- **爬升速度：变慢，不是变快。** 该规则只约束玩家（NPC 步长本就是 4~9% 或 ≥10，`NpcBidder.lua:179-181`）。玩家最坏情况连点 25 次（1s 冷却）→ 1,540×1.02²⁵ ≈ **2,526**；含两次延时（35s）→ ≈3,080。都低于修后天花板 4,620——**天花板依然只是兜底，不是常态终点**。
- **+1 狙击死透**：最低狙击成本从 +10 变成 2%（1,540 时 ≈31，2,700 时 ≈54，4,620 时 ≈93）。真·反狙击由已有的延时机制承担（最后 5s 出价 → +5s，给 NPC 反应窗，最多 2 次）——两层叠加后"最后一秒 +1 无效 + 贴秒出价会给对手 5s"，够了。
- **可读性**：2% 在 2,700 量级 ≈ 54 金币，四位数计数器上肉眼可辨；玩家冷却 1s 不变，不存在"来不及反应"。
- 真正会拉快爬升的是把 2% 设太高（5% 会追平 NPC 步长），2% 恰好。

### 8.2 落点（三处，别只改客户端）

1. **服务端权威**：`placePlayerBid` 校验 `amount ≥ highestBid + max(BID_INCREMENT, ceil(highestBid×0.02))`，不满足 → `BidRejected("LOW_INCREMENT")`（新 Loc 键）；
2. **Remote 边界**：`InputValidator.validateBidBeatsHighest` 同规则（顺带修报告 #37 的 finite 检查）；
3. **客户端预检**：出价按钮低于最小步长时置灰+提示，纯体验。
边角：`highestBid=0`（首口价）不适用 2%，沿用"≥ startingPrice"；全程整数域，ceil 后取整。

### 8.3 不建议再加的东西

- 随机落锤时间（反狙击经典方案）：对休闲玩家是黑箱，观感"游戏作弊"，Roblox 受众不合适；
- 加密 any 延时上限以上再加轮次：MAX_EXTENSIONS=2 已把窗口钉死在 35s， auctions 不会无限拖。
- #27 本身维持你的决定（integrity 可见）：Q1 修锚后"读数-折叠加纪律"就是玩法核心，隐藏 integrity 反而把玩法退化回盲盒。

### 8.4 验收

1. 最后一秒 +10 出价被拒（Loc 提示正确）；
2. 贴 5s 内出价 → 倒计时 +5s，最多两次，35s 封顶（现行为回归确认）；
3. 全程用 2% 步长抬价打满 35s，终价 ≤ 3,100（T1），证明"磨加价"不能磨到天花板。

---

## Q9｜#17 WarehouseGrid 全量重建自测方案

**结论：先花 10 分钟打点拿数字再决定拆不拆（你的"实机测过再决定"是对的）；但按实例数推断，落在"必须拆"档的概率偏高（Studio 10~40ms，手机 ×2~3），建议预算直接按"增量改造"预留。**

### 9.1 现状（已核对源码，函数名以实际为准）

`WarehouseGrid.lua:140-374`：`setData` → 签名比对 → `render`；`setRevealed` / `setRevealFilter` / `refresh` 全部走 `render` = **整棵 Destroy + 重建**；`render` 先铺 gw×gh 空格底（Frame+UIStroke），再逐物品 `createItemBox`（TextButton+UICorner+描边+SelBadge+Icon+Label…）；`paintSelection` 只改描边/透明度（**现成的非重建先例**）；`isItemRevealed` 走 revealFilter 闭包。你问的 `paintItems` 实际对应 `render`+`createItemBox` 两个函数。

### 9.2 Studio 自测五步

1. **造满仓**（两选一）：临时把房间生成填充上限调 0.95 跑一局赢进清点页；或临时加一个 dev 命令直接灌 60 件（测完删）。
2. **打点**：`render` 首尾加
   ```lua
   debug.profilebegin("WHG_render")
   local t0 = os.clock()
   -- ...原 render 逻辑...
   debug.profileend()
   print(string.format("[WHG] render %.2fms (%d boxes)", (os.clock()-t0)*1000, n))
   ```
3. **MicroProfiler**：Ctrl+F6 打开，找 `WHG_render` 标签条；不看帧率（帧率被合成器糊弄），只看这一条的毫秒数。
4. **五个测量场景**（各记 max/median）：a) 打开清点页首次 render；b) REVEAL ALL；c) 连续逐格点击揭示；d) 批量卖 50 件后 refresh；e) 选中切换（应 ≈0ms，paintSelection 路径，测它是你的回归基线）。
5. **判定阈值**（Studio 数值，手机≈×2~3）：

| 单次 render | 判定 | 动作 |
|---|---|---|
| ≤3ms | 放行 | 什么都不做 |
| 3~8ms | 边际 | 只做"脏格增量"（变化 box 单独重建），半天 |
| >8ms 或 REVEAL ALL 可见卡顿 | **必须拆** | 按 uid 键控复用的完整增量（2~3h） |

推断依据：24~60 物 × 每件 8~12 实例 + 空格底层 ≈ **300~700 实例/次全量重建**；Roblox UI 实例创建+Destroy ≈ 0.03~0.06ms/个 → 10~40ms。清点页玩家在连点揭示，正踩交互热点。

### 9.3 若拆：paintItems 必须处理的视觉状态清单（8 项）

1. **未揭示**：品质色描边 + 问号占位（用户明确要求保留的形态）；
2. **已揭示**：icon + 名称 + 价格/品质标签；
3. **选中**：走既有 `paintSelection`（描边/透明度，继续非重建）；
4. **锁定**：锁徽标 + 变灰；
5. **revealFilter 切换**：闭包结果变化的格子逐格 update（不重建）；
6. **空格底层**：gw×gh 静态层**建一次永不重建**（增量改造最大的收益点）；
7. **悬停/按压反馈**（若现状有）；
8. **批量卖后移除**：对应 box 销毁或回收进池。

回归必测三项：签名相同不重绘（setData 短路）；重开房间/翻页后旧 uid 的 box 必须释放（防泄漏+防状态残留）；锁定+选中+未揭示的叠加态渲染正确。

---

## Q10｜#35 最终词表

**结论：三问的答案——占格用 Space（但"物品占几格"改叫 Size）、价值用 Value、标的用 Garage（Room 从玩家可见文案退役）。全表如下，按表改新键 + 删 5 组重复键，不做全量替换（同意你的异议）。**

### 10.1 词表

| 概念 | 统一词 | 用在哪 | 处置说明 |
|---|---|---|---|
| 物品占格（w×h） | **Size**（"Size 2×1"） | 物品卡/详情/清点悬浮 | 现在的 "Slot 2×1" 是错的——Slot 指不了 2×1；Slot 一词整体废弃 |
| 格子总数/容量（20/24/36/60、升级） | **Space** | HUD、商店升级、仓库页 | "Slots +8"→"+8 Space"；HUD 现状即 Space，不动 |
| 单个格子 | **Cell** | 仅教程/内部 | 极少露出，避免与 Space 混用 |
| 价值（标记/实现价值） | **Value** | HUD、详情、结算 | Worth 删除；"Unrealised"→"Unrealized"（美式统一，孤例） |
| 成交价 | **Final Price** | 结算页、出价条 | |
| 卖出回收（×0.85） | **Sell for** | 详情、批量卖 | 不写 "Refund"（回收不是退款） |
| 拍卖标的（车库+货+时限） | **Garage** | 房间列表、房内标题、倒计时、"10 garages open" | "Room closes"→"Garage closes"；#29 硬编码顺手换 Loc |
| 竞技会话（进出/人数） | **不露出** | — | Beta 单人房，Leave 按钮去名词化（"Leave"）；多人上线再命名（Table/Session），Room 一词退役可消除列表叫 Garage、屋内叫 Room 的精神分裂 |
| 出价 / 加价 / 被超 | **Bid / Raise / Outbid** | 全部 | NPC feed（Q11）用 "raised to" |

会困惑吗（你问的第三问）：**会**。同一个东西在列表页叫 Garage、进去叫 Room、关闭提示又叫 Room closes，玩家无法建立"我买的是那个车库"的归属感——统一 Garage 后，"拍的是这间库、库关门就流拍"的模型一句话讲清。

### 10.2 五组重复键的留删（每删前 grep 引用，你本来就打算这么做）

| 保留 | 删除 | 理由 |
|---|---|---|
| `ROOMS_CLOSES_IN` | `ROOMS_CLOSES` | 带 IN 的语义完整 |
| `ROOMS_ENTRY_LOCK` | `ROOMS_NEED` | 语义完整（锁定原因） |
| `AUCTION_BIDS_COUNT` | `AUCTION_BIDS` | 带计数的可带参数 |
| `ROOMS_NPCS` | `ROOMS_BIDDERS` | 与 NPC 术语（Q7 特权、Q11 feed）对齐 |
| `CHARACTER_BACON_NAME` | `CHAR_DEFAULT` | 语义完整 |

大小写/风格：全部 sentence case；尺寸统一 `2×1`（×号，不是 x/X）。**同意不做 95 处全量替换**：旧键能跑就跑，新键按本表，删除的五组单独一次提交便于回滚。

---

## Q11｜#32 BidFeed 最小可用形态

**结论：3 行渐隐滚动条，2 小时内可交付；单行不够看。**

- 为什么不是单行：NPC 1.2~3.5s/次 × 1~5 个在场 → 每 0.5~1.5s 一条，单行闪到读不清；三行滚动（新行推入、4s 淡出）才够"有人在抢"的氛围。
- 为什么不是卡片（在场/退场高亮）：信息增量低（谁在场看 NPC 立绘就够）、2h 做不完、且退场事件服务端现在**不发**（isWilling=false 时静默，无 GIVE_UP 事件）——要做就得先加事件，超出本条预算。放 v2。
- 数据零服务端改动：`AuctionRoom.lua:486-495` 已在 NPC 出价时 fire `BidFeed{ npcName, personality(id+label), amount, bidderKind }`。
- 客户端形态：出价面板上方 60px 区域；每行 = 性格色圆点 + `Loc("FEED_RAISED", {name}, {amount})`（新键 `"{name} raised to {amount}"`）；最多 3 行，FIFO；自己出价不进 feed（按钮反馈已足够）；房间重置/流拍清空（监听 phase 或 FeedClear）。
- 与 #10（双响修复）联动：被超音效一次 + feed 行 = "谁把我超了"完整闭环。
- 验收：2 NPC 局内肉眼可读每条抬价；流拍后无残留行；文本走 Loc。

---

## Q12｜移动端要不要正式支持

**结论：暂缓正式支持；B5 只做"手机不崩"最小修。**

依据：
1. **平台结构**：Roblox 的会话长期以移动端为多数（约三分之二量级，官方投资者材料与行业共识一致），且公开测试的传播链（Roblox 分发、朋友拿手机试玩）天然偏移动端——"手机能玩"不是加分项，是**及格线**。
2. **但优先级由数据定**：全量重排（HUD 重构 + 商店 tab 重排 + 滑杆手势重设计）成本 ×2，而你现在没有任何设备分布/留存数据。正确顺序：最小修保及格 → 公开测试拿到设备占比与 D1（Roblox Analytics 按设备自带）→ 再决定投入。
3. **本项目 UI 密度**：清点页/详情视口本就是桌面取向，重排是大工程，更不该在无数据阶段动手。

最小修清单（= 你 B5 里挑出来做）：
- #19 两处重叠（HUD/Rooms @ 390×844）；
- #22 触控目标：`Config.UI.MIN_TOUCH_SIZE = 44` **已存在**，滑杆 ± 按钮 18px 是违反自家规范——按 Config 修即得，顺带把"不可拖"补成可点按步进（拖拽手势留正式支持阶段）；
- 验收：390×844 十页截图无重叠无截断 + 768×1024 抽查 3 页；不做平板专属布局。
- 隐性关联：Q9 的 WarehouseGrid 在手机上是 ×2~3 成本——"手机不崩"的另一半在 B6 的打点决策里，两批要一起看。

---

## Q13｜只能先做 6 条，选哪 6 条

**按"公开测试当天被踩到的概率×破坏面"排序：**

| 序 | 条目 | 一句话理由 |
|---|---|---|
| 1 | **#1** abandonHaul 刷钱 | 发现成本≈0（金币每局 +4,400 跳涨），当天被录屏传播，经济当天报废；修复 3 行 |
| 2 | **#4** NPC 估价基准 | 每局发生："卖 3,740 的仓要 10,020 才拿得下"=全员体感被抢，差评主源；修复 1 行 |
| 3 | **#8** statusLabel 被盖 | 每局结算玩家看不到发生了什么（连 PaymentFailed 都被遮住），是 #1/#5 困惑的放大器；修复 2 行 |
| 4 | **#5** 余额校验 | 破产玩家（买完 10k 升级必现）每次出价→赢→`resolveBid` abort 整场流拍；修复 4 行 |
| 5 | **#9** MenuPage 崩溃 | 点一次 Redeem 必崩，但仅菜单页；修复 1 行——**塞进 B1 顺手做，不占排程心智** |
| 6 | **#2** Offline 毁档 | 触发需 DataStore 故障（公开测试日高负载时概率上升），后果不可逆；修复=一处 save 网关 + session 登记 |

排程说明：
- **#3（会话锁）不在 6 条里但跟 #2 同文件**——B1 反正要开 `Persistence.lua`，顺手一起改（你本来就把它提到了 B1，同意）；我的"6 条"是调度优先级，不是物理批次。
- **#11/#13 排 B2 首日之后**：补偿与掉率数值依赖修锚后的收入基准（Q6/Q7 的 +400~650/局），先修锚再定补偿，顺序不能反。
- 其余（#10 双响、#25/#26 静默、#32 feed）排 B3；B5/B6 按 Q9/Q12 的结论瘦身。

---

## 附：对你三处异议的正式回应

| 你的异议 | 回应 |
|---|---|
| **#27 不改**（保留品质色边框+问号，隐藏 integrity 会退化成盲抽） | **接受**。修锚后 integrity 可见正是"读数-纪律"玩法的核心（Q1/Q8）；反狙击交给已有延时 + 新增最小加价（Q8），不动 #27。 |
| **#35 不做全量替换** | **接受**。词表照给（Q10）用于约束新键；只删 5 组重复键、单独提交。 |
| **#3 归因更正**（上轮修复引入，且改法要兼顾崩溃后快速重进） | **接受归因更正**——继承 sessionId 让锁检查恒真，这是我报告里"设计缺陷"表述不准。Q4 协议正是为"快速重进"设计的：优雅走=瞬时还锁，崩溃=最多等 120s（心跳 60s×2），不再依赖信任旧 id。 |

—— 答复完。若对 Q1 的 band 二步改触发条件、Q6 的锁死线取值（最坏 2,090 vs 平均 1,540）有不同意见，值得在 B2 动工前再对一次数。
