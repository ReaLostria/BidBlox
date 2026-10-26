# Bid Blox · UI 改造与审查交接（2026-10-26）

> 用途：把这一份交给 Qwen，让它**在看过上一轮报告的基础上，重新审 UI**。
> 上一轮它的代码判断有 3 处失真（我列在 §5），所以这次先在 §4 给出「本次改动的证据」，再在 §6 给出「请你审什么」。

---

## 1. 我采纳了什么、拒绝什么

| 上一轮建议 | 我的处置 | 理由 |
|---|---|---|
| 阶段二·按钮按压反馈 | ✅ 已实现 | 确实是真缺口（全项目 `MouseButton1Down` = 0 处） |
| 阶段二·数字滚动 | ✅ 已实现 | 金币/当前价变化一直是硬切 |
| 阶段二·环形倒计时 | ✅ 已实现 | 线性进度条读秒感弱 |
| 阶段三·竞价页重排 | ✅ 部分实现 | 底部吸底出价条 + 环形倒计时 + 下一手有效价 CTA |
| 阶段一·目录重排（Theme/Components/Pages/Services） | ❌ 不做 | 现结构能跑通，重排等于重写 3400 行 `UIBuilder`；只抽原子组件才划算 |
| 阶段四·移动端视口降级 | ❌ 暂不做 | 前提判断错了（见 §5），先测帧率再谈 |
| 清理"硬编码中文文案" | ❌ 不做 | 无此问题（见 §5） |
| 出价预冻结 escrow | ⏸ 未做 | 方向对但真实风险是「45 秒清点窗口内消费导致 commitHaul 扣款失败」，修法应更便宜 |
| 广播增量化 | ⏸ 未做 | 收益真实，但排在回归之后；需要先打点 |

顺带修了 2 个**真 bug**（§3），其中 XP 那个是致命的。

---

## 2. 本次改动清单（可直接对照源码）

### 2.1 新增三个 UI 原子能力（`src/ReplicatedStorage/BidBlox/UI/UIBuilder.lua`）

| 函数 | 作用 | 关键实现 |
|---|---|---|
| `UIBuilder.pressFx(target, opts)` | 给"自绘热区"（卡片 `Hit` 按钮）补按压反馈 | 用 `UIScale` 缩放 0.94↔1，**不改 `Size`**（否则触发 `UIGridLayout`/`UIListLayout` 重排）；`Active=false` 时自动回弹 |
| `UIBuilder.rollNumber(label, value, opts)` | 数字从旧值滚到新值 | `Heartbeat` 里按 `os.clock()` 线性插值 + `quad` 缓出；用 `label:SetAttribute("RollToken")` 防重入（同一 label 连续调用只有最后一次生效） |
| `UIBuilder.ringTimer(parent, props)` | 24 段刻度环形倒计时 | 24 个 `Frame` 绕圆心旋转排列，按 `fraction` 点亮；`setFraction/setText/setFillColor`；**不依赖贴图**（避免再上传 9-slice 资产） |

新增 `local RunService = game:GetService("RunService")`（`rollNumber` 需要）。

### 2.2 全局按钮按压反馈（`src/ReplicatedStorage/BidBlox/Util/UITheme.lua`）

在 `UITheme.button` 末尾统一加：

```lua
if props.pressFx ~= false then
    local scale = Instance.new("UIScale")  -- 0.94 按下 / Back 缓出回弹
    ...
end
```

一处生效 → **全项目 60+ 个按钮自动获得手感**，无需每个调用点改。仍可用 `pressFx = false` 关闭。

### 2.3 竞价页改版（`UIBuilder.buildAuctionPage` + `UI/Pages/AuctionPage.lua`）

改前（线性进度条版）：
```
BidCard: 居中「Current bid」→ 大字价格 → Highest → 线性进度条 → 秒数
InputCard: 居中输入框(0.24) + PLACE BID(0.72) + 4 个快捷档
```
改后：
```
BidCard 左半: 24 段环形倒计时（中心显示剩余秒数，≤5 秒变红）
BidCard 右半: Current bid + 大字价格 + Highest + **Next valid bid: 3,062**
InputCard: 输入框 + 快捷档 + **CTA 直接写金额「PLACE BID 3,062」**
```

关键代码：

```lua
-- UIBuilder.lua：环形 + 右栏
local ring = UIBuilder.ringTimer(bidCard, { name="BidRing", size=UDim2.new(0.34,0,0.74,0), ... })
local priceX = 0.36
-- nextBidLabel 在 y=0.71

-- AuctionPage.lua：每帧刷新
elements.ring.setFraction(ratio)
elements.ring.setText(tostring(secondsLeft), (secondsLeft <= 5) and Negative or AccentAlt)

-- 下一手有效价：与服务器 placePlayerBid 的 minStep **同口径**
local step = math.max(Config.Economy.BID_INCREMENT or 1, math.ceil(highest * 0.02))
elements.bidButton.Text = Loc.get("AUCTION_BID_PLACE") .. "  " .. Util.commaFormat(highest + step)
```

新增 Loc 键 1 个：`AUCTION_NEXT_BID = "Next valid bid: {1}"`。

### 2.4 状态广播合并（`Core/AuctionRoom.lua`）

服务端原来在每个变动点（tick / NPC 决策 / 玩家出价 / 结算）都给房内每人推一份**完整快照**，12 个调用点。一次出价风暴里同一帧可能推 3~5 份。

改成 **0.1 秒合并窗口 + 阶段切换强制立即发送**：

```lua
local BROADCAST_COALESCE = 0.10

function RoomClass:broadcastState(immediate)
    if immediate then ... 直接发 ... end
    if self._broadcastPending then return end      -- 窗口内的重复触发直接丢弃
    self._broadcastPending = true
    local epoch = self._broadcastEpoch + 1
    self._broadcastEpoch = epoch
    task.delay(BROADCAST_COALESCE, function()
        if self._broadcastEpoch ~= epoch then return end   -- 已被更新的窗口取代
        self._broadcastPending = false
        if self.phase == Phases.Expired then return end
        for _, player in ipairs(self:getOccupantPlayers()) do
            Net.fireClient(player, "UpdateRoomState", self:getSnapshotFor(player))
        end
    end)
end
```

- 传 `immediate = true` 的 7 处：`openBid`(1) / `resolveBid`(2) / `abortBid`(1) / `commitHaul`(1) / `resetToWaiting`(1) / `removePlayer`(1) —— **阶段切换绝不延迟**
- 走合并的 4 处：`placePlayerBid` / `startLoop`(2) / `tickBidding`
- **payload 形状完全没变**（仍是 `getSnapshotFor` 全量），客户端零改动。真正的增量（`RoomStatic` / `RoomDelta`）留到下一轮。

### 2.5 清点窗口内禁止买升级（`Bootstrap.server.lua`）

原来只在 `phase == "Bidding"` 时挡。但清点窗口（45 秒）里买升级会把钱花掉，等 `commitHaul` 扣款时余额不足 → **赢了却拿不到货**。现在 `Bidding` 与 `HaulSelection` 都挡：

```lua
if buyRoom and (buyRoom.phase == "Bidding" or buyRoom.phase == "HaulSelection") then
    -- InventoryActionFailed / AuctionInProgress
end
```

这比做完整 escrow（预冻结）便宜得多，且把风险窗口直接关掉。

---

## 3. 修掉的两个真 bug

### 3.1 锁/排序：Lua `and/or` 把 `false` 吞成 `nil`（`Bootstrap.server.lua`）

```lua
-- 错：locked=false 时整条表达式返回 nil
local locked = type(payload) == "table" and payload.locked or nil
-- 对
local locked = nil
if type(payload) == "table" then locked = payload.locked end
```

后果：**解锁请求被判 `MalformedPayload` 直接 return**，服务端永不解锁 → 玩家看到 UI 可卖但卖不掉；同款 bug 让 `SetSortMode` 的**升序排序从未生效**。
实测（Play + 真实 Remote + 快照对比）：`lockedAfterLock=true | lockedAfterUnlock=false | sold=true | items 21→20 | coins +3,655`。

### 3.2 输家 0 XP（`Core/AuctionRoom.lua`）

Bid 记录字段是 `bidderUserId`，而我上一版写成 `bid.userId` → `didLocalBid` 恒 false → 我自己加的"防刷 XP"门把发奖整条路堵死。
修法：把 `didLocalBid` 计算提到 `if data then` 之前、只留一段循环，回包字段改用真实发放值 `xpAwarded`（原来用 `lossXp`，没出价也报给客户端）。

---

## 4. 本次可核验的证据

| 证据 | 位置 / 命令 |
|---|---|
| 语法 | `py -3 tools/lua_syntax_check.py src\*.lua` → 本次 2/2、4/4 文件 clean |
| 模块加载 | Studio `require` 遍历 → `RS 35/35 | SS 13/13 | bad=0` |
| 竞价页实机截图 | 见对话附图：环形 19 秒 / 当前价 3,001 / Highest: Tobias / Next valid bid: 3,062 / CTA `PLACE BID 3,062` / 4 个 NPC 小视口 / 3 行流水 |
| 提交 | `c092244`（本次 UI）、`3a3f105`（XP）、`6e1636b`（锁/排序）、`1a3292b`（广播合并 + 清点期禁买升级） |
| 源码镜像 | `https://github.com/ReaLostria/BidBlox`（`src/` 是真源） |
| 启动日志 | `BidBlox: Ready - v0.0.1 Beta | 10 garages | persistence=ON`，无客户端报错；`RS 35/35 | SS 13/13` |
| 帧耗时打点（Q9） | 物品栏格子墙首帧：`WHG_render 4.61 ms  grid=12x8  items=18` → 落在「3~8ms 该做脏格增量」区间 |
| 清点页盲盒 | 实机点格子 → 该格从 `?` 变为物品图标，其余保持 `?`；行仍是 `???` + 品质色 |

---

## 5. 上一轮报告里 3 处失真（请这次避免）

| 上一轮结论 | 事实 | 判据 |
|---|---|---|
| 「`data` 在 `result.xpGained` 处越界」 | `data` 在玩家循环体内，合法 | `AuctionRoom.lua` 循环体 `local data = ...` 与引用在同一 scope |
| 「库存每格挂 ViewportFrame，移动端会掉帧」 | 物品栏是 **2D ImageLabel** 格子墙；全项目 ViewportFrame 20 处 = 详情弹窗 1 / 拍卖页 NPC 5 / 商店角色卡 6 / 角色页 + `CharacterViewport`/`ItemViewport` 内部 | `grep -c ViewportFrame` 逐文件统计 |
| 「没有 Design Tokens / 没有圆角阴影 / 有硬编码中文文案」 | `UITheme.lua` 就是令牌（Colors + 工厂函数）；`UICorner` 17 处、`UIStroke` 14 处；中文只出现在 2 处 `warn()` 开发者日志 | 同上 |

**唯一说对的 UI 缺口**是「没有按钮按压反馈」——已修（§2.2）。

---

## 6. 请你（Qwen）这次重点审这些

请在**读完 §2 的改动**之后回答，每条都必须引用 `文件:行号` + 代码片段，没证据的结论请不要写。

### A. 环形倒计时的正确性
1. `UIBuilder.ringTimer` 用 24 个旋转 `Frame` 拼环——**在 45° 与 135° 的四个斜向段落会不会出现明显缝隙或重叠**？几何上给出判据（`thickness` 5px、`size 2.2×thickness`）。
2. `setFraction` 的 `lit = ceil(fraction * segments)`：剩余 0.4 秒时显示 1 段还是 0 段？边界是否符合"最后一刻还在亮"的直觉。
3. 环形每秒重绘 24 个 `BackgroundColor3` —— **是否值得改成只在 `lit` 变化时写**（现在已经是这样，请确认没有遗漏）。

### B. 数字滚动的并发安全
4. `rollNumber` 用 `label:SetAttribute("RollToken")` 做代次控制：连续两次调用（`highestBid` 快速跳动）时，**第一个连接是否一定会断开**？给出可能的竞态路径。
5. `Heartbeat` 里读 `label.Parent` 判存活 —— 页面被 `Destroy` 后 `Parent` 为 nil，此时 `label.Text` 还能不能写（会不会报错）？

### C. 竞价页信息层级
6. 现在一屏有 5 个数字（当前价、最高者、下一手、倒计时、仓库 Start price），**主次是否清楚**？如果要压掉一个，你压哪个、为什么。
7. 「PLACE BID 3,062」把金额写进按钮：金额随 NPC 出价每 2~3 秒变化，**按钮文字频繁跳变是否会分散注意力**？有没有更好的做法（例如金额只在 hover/长按时显示）。

### D. 全局按压反馈的风险
8. `UITheme.button` 里给每个按钮建 `UIScale`：项目里按钮 60+，其中约 30 个在**滚动列表**里（房间卡、物品卡）。`UIScale` 在滚动列表里会不会引起 `AutomaticCanvasSize` 抖动？
9. 按下 0.94、回弹 1.0 用 `Back` 缓出：**`Back` 会略微超过 1.0（overshoot）**，在 `ClipsDescendants = true` 的卡片里会不会被裁边。

### E. 仍然存在的问题（我承认没做）
10. 竞价页右下 `FeedCard` 与 `CharCard` 目前是上下叠放，`charCard` 高度被 `feedH` 挤掉一截；**这和"角色立绘应该最大"的设计意图冲突**吗？请给一个你认可的取舍。
11. 移动端仍未适配（只保证不崩）。请只针对**竞价页**给一个"最小改动"的窄屏方案（不要给整套响应式框架）。

### F. 一句话结论
12. 就现在这个状态，你会不会把它当作「可上线的 UI 基线」？如果不会，**只列 3 件必须做完的事**。

### G. 本轮新增的两处非 UI 改动（也请过一眼）
13. 广播合并窗口 100ms：**会不会让「NPC 加价 → 客户端看到「Vera raised to X」」出现可感知的成批到达**（3 条流水同时出现）？如果会，`BROADCAST_COALESCE` 取值该怎么定（现在是 0.10）？
14. `immediate = true` 的 7 个调用点，我按「阶段切换 / 玩家进出房」挑的：**还有没有漏掉的，比如 `tickBidding` 里提前落锤那一刻**？漏掉会表现为「结算慢了 100ms」。
15. 清点窗口禁买升级 —— 这条把 escrow 的风险窗口关掉了，但**代价是玩家在 45 秒内不能升级**。你觉得这个取舍合规吗，还是应该改成「允许但预留余额」？

---

## 7. 明确不在本次审查范围

- 广播增量化（`RoomStatic`/`RoomDelta`）—— 排在性能回归之后
- 出价预冻结 escrow —— 方案未定
- 交易系统（`MarketplaceService.ENABLED = false`，不可达）
- 角色购买/装备 —— 只做了入口，价格待定
- 8 个 NPC 模型的美术细节 —— 已单列待办（granny 围巾、dealer 格子衫、butler 燕尾、ghost 头框）
