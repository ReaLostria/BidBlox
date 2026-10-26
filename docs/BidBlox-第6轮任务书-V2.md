# Bid Blox — 第 6 轮开发任务书 V2（已定稿，等你放行）

> 状态：**方案已全部确认，等待开工许可**
> 更新：2026-10-19 V2（V1 的 12 个开放问题 + 6 个追加问题已全部有结论）
> Studio：`Bid Blox`（placeId `137004120772725`）
> V1 归档：`BidBlox-第6轮任务书-待审核.md`

---

## 0. 已完成的验证（Play 模式实测）

| 验证项 | 结果 |
|---|---|
| ViewportFrame + Animator 能否播官方 R6 动画 | ✅ **能**（idle len=1.00、wave len=1.50） |
| 关节偏转是否生效 | ✅ wave 右肩偏转 **4.232 rad**，与真实场景**完全一致** |
| `KeyframeSequenceProvider` 代码注册动画能否播放 | ❌ 不能（返回 AnimationTrack 但 Length=0） |
| 官方 R6 动画资产是否存在 | ✅ 已用 `GetProductInfo` 逐个验证 10 个，`AssetTypeId=24` |

---

## 1. 决策记录（全部已确认）

| 编号 | 决策 |
|---|---|
| Q1 | 动画采用 **官方资产打底 + 程序化补位**（混合方案） |
| Q2 | 一键售卖支持 **手动勾选 + 全选 Waste + 全选低于 N 价值**，批量 > 3 件时弹确认 |
| Q3 | 存档改为 **会话内存权威**（服务器内存为准，只在边界写库） |
| Q4 | 客户端 **0.6 秒硬冷却取消**，改为乐观更新 |
| Q5 | Bacon Hair 描述采用 **C 版**；Noob 用我拟的版本 |
| Q6 | 视口纯客户端，页面隐藏即销毁模型；同客户端最多 1 个活跃视口 |
| Q7 | Noob **锁住不可选**（可点开预览）；角色只影响 **UI 立绘**，不影响场景角色 |
| Q8 | 打招呼：打开角色页 / 切换角色各播 1 次 → 转 idle 循环 + 保留自转 |
| Q9 | **重画 6 张商店标签图标**；3D 物品图留接口 |
| Q10 | 窄屏降级布局做，但放每批任务最末 |
| Q11 | 游戏内文案 **只英文**；中文开发笔记写入 `D:\AI\AIGen\BidBloxAssets\`（需 `danger-full-access`） |
| Q12 | 开工前做 `ServerStorage` 快照 + 你手工导出 `.rbxlx` |
| N1 | Noob 锁定态**可点开看预览**（右侧显示立绘 + 描述），但没有"设为当前"按钮 |
| N2 | **删除**商店里的 `Characters` 标签 |
| N3 | `auction` 动作：**Bacon 用官方 Point**；**Noob 用程序化"举手"**（新做） |
| N4 | `lose` = 垂头 + 双臂下垂 + 轻微摇晃 + 小幅摇头 |
| N5 | 角色视口**要背景/舞台**；后续升级为可售卖场景（见第 4 节） |
| N6 | 角色视口**只在点击 Start Auction 之后**出现 |

### 角色描述文案（已定）

**Bacon Hair**（C 版）：
> Old money, new money, junk money — Bacon Hair has counted all three. Cool head, quick hand, no regrets.

**Noob**：
> The original. Yellow skin, blue shirt, zero experience — walks into auctions nobody expects him to win.

### 动作分配表（最终）

| 动作 | Bacon Hair | Noob |
|---|---|---|
| `idle` | 官方 `180435571` Idle1Loop（循环） | 同左（共用） |
| `wave` | 官方 `128777973` WaveAnimation | 同左（共用） |
| `auction` | 官方 `128853357` Point Animation | **程序化举手**（举右手过肩，小幅上下） |
| `win` | 官方 `182435998` DanceLoop（播 2.5s） | 同左（共用） |
| `lose` | 程序化（垂头 + 双臂下垂 + 轻晃 + 摇头） | 同左（共用） |
| `surprised` | 程序化（快速后仰 0.6s） | 同左（共用） |

---

## 2. 任务批次（顺序不变）

| 批次 | 内容 | 独立可上线 |
|---|---|---|
| **批 1** | T1 售卖性能 + 一键售卖 | ✅ |
| **批 2** | T3 `UIMotion` 动效层（只加基础设施） | ✅ |
| **批 3** | T2 抽 `WarehouseGrid` + 拍成页双栏重构 | ✅ |
| **批 4** | T5 动作系统 + 拍卖页角色视口 + T4 Noob/角色页 | ✅ |
| **批 5** | T6 商店标签页重构 | ✅ |

---

## 3. T1 的最终技术方案（已推翻 V1 的"去抖"）

### 真实根因（读代码确认，按影响排序）

| # | 根因 | 证据 |
|---|---|---|
| 1 | **客户端 0.6 秒硬冷却** | `InventoryPage.lua:56-59` `sellCooldown = now + 0.6` |
| 2 | **每卖一件整页重绘 + 图标重建** | `InventoryPage.lua:47` 全量遍历 → `buildItemGlyph` 内部 `Destroy()` + `Instance.new` |
| 3 | **每卖一件强制写 DataStore，且失败静默** | `InventoryService.afterChange` → `saveNow`；`Persistence.save` 的 `AlreadySaving`/`Throttled` 分支静默跳过 → **丢档风险** |

### 改造方案

| 环节 | 改法 |
|---|---|
| 客户端冷却 | **取消** |
| 售卖请求 | 新增 Remote `SellItems { uids = {...} }`，单次上限 50 |
| 客户端更新 | 乐观更新：立刻移除卡片 + 金币立刻 +N；服务端回执只做校准 |
| 图标 | 缓存到 entry，仅在 `itemId`/`capacity` 变化时重建 |
| 服务端权威 | 玩家数据以**服务器内存**为准 |
| 写库时机 | ① 玩家离开 ② `BindToClose` ③ 每 60s 自动存档 ④ 高价值事务（购买/升级/拍卖结算） |
| 并发写 | 单协程串行队列，同一玩家永不并发 |
| 失败处理 | 保留最后 payload + 退避重试 |

### 一键售卖 UI

```
┌─────────────────────────────────────────────┐
│  MY COLLECTION            空间 12/20         │
│  市值 3,840      P/L +1,234                  │
├─────────────────────────────────────────────┤
│  [全选] [全选 Waste] [全选 <100]  已选 4 件   │
├─────────────────────────────────────────────┤
│  ☑ [图] Ruby Necklace   RARE     SELL 3,264 │
│  ☑ [图] Silver Ring     UNCOMMON  SELL 136  │
│  ☐ [图] Wooden Crate    COMMON    SELL 96   │
├─────────────────────────────────────────────┤
│  [     SELL 4 ITEMS · +3,400 COINS    ]     │
└─────────────────────────────────────────────┘
```
批量 > 3 件 → 弹确认 `Sell 4 items for 3,400 coins?`

---

## 4. N5 · 场景实现方案与约束（重要）

### 现在能做（ViewportFrame 内搭舞台）

可以在 `WorldModel` 里放一整套场景模型：地台、背景板、货架、吊灯（用自发光材质假光）、灰尘粒子。

**但有一个硬约束**：

> `ViewportFrame` **不渲染动态光源**。`PointLight` / `SpotLight` / `SurfaceLight` 在里面**完全不生效**，
> 只有 `ViewportFrame.LightDirection` / `Ambient` / `LightColor` / `AmbientColor` 这一套简化的方向光。

所以场景必须是**平涂/低多边形卡通风格**：靠材质色差、明暗面、烘焙贴图做层次，不能指望实时光影。

角色本身（Mesh + 贴图）在 ViewportFrame 里渲染正常，这点已验证。

### 以后做"场景售卖"的两条路

| 方案 | 能力 | 代价 |
|---|---|---|
| **A. 继续用 ViewportFrame** | 可以卖无限多个场景，切换快，纯客户端零服务器成本 | 永远没有实时光影/倒影 |
| **B. Workspace 真实场景 + 专用相机接管** | 完整光照、阴影、反射，能做出"聚光灯打在角色身上"的效果 | 同一时刻只能有一个场景；需要接管 Camera；离开页面要还原；实现复杂度高 |

**我的建议**：
- 拍卖页左下角小视口、角色页 → **方案 A**（轻、够用）
- 以后做**全屏场景展示/售卖页** → **方案 B**（值得为视觉效果付代价）

这样"场景售卖"完全可实现，只需在 `Config.Scenes.LIST` 里加条目，跟角色一样切换。

---

## 5. 新增 / 修改模块清单

### 新增

| 模块 | 类型 | 批次 |
|---|---|---|
| `UI.WarehouseGrid` | ModuleScript | 批 3 |
| `UI.UIMotion` | ModuleScript | 批 2 |
| `UI.CharacterRig` | ModuleScript | 批 4 |
| `UI.CharacterAnimations` | ModuleScript（动作定义表） | 批 4 |
| `Config.Scenes.LIST` | 配置 | 批 4 |
| Remote `SellItems` | RemoteEvent | 批 1 |
| Remote `SelectCharacter` | RemoteEvent | 批 4 |
| `PlayerData.ownedCharacters / activeCharacter` | 数据字段 + 迁移 | 批 4 |

### 修改

| 模块 | 改动 | 批次 |
|---|---|---|
| `Core.InventoryService` | 去掉 `saveNow`；新增 `sellItems` 批量 | 1 |
| `Core.GameManager` | 新增 `scheduleSave` / `flush` / 串行写队列 | 1 |
| `Core.Persistence` | 支持重试与合并 | 1 |
| `Bootstrap` | 注册 2 个新 Remote | 1 / 4 |
| `UI.Pages.InventoryPage` | 多选 + 一键售卖 + 图标缓存 | 1 |
| `UI.UIManager` | 页面切换接动效 | 2 |
| `UI.UIBuilder` | 重写 `buildHaulPage` / `buildShopPage` / `buildCharacterPage`；改造 `buildAuctionPage` / `buildResultPage` | 3-5 |
| `UI.Pages.*` | 对应控制器重写 | 3-5 |
| `Util.Loc` | 新增约 30 条英文文案 | 全部 |
| `Config` | `UI.MOTION_*` / `Sell.BATCH_MAX` / `Characters.LIST` / `Scenes.LIST` | 全部 |

---

## 6. 验收清单（每批必跑）

```
Edit:
  重复模块 0 | require 全通过 | Loc 缺键 0
  Tier1/2/3 装箱 重叠=0 越界=0 面积不符=0

Play:
  客户端项目错误 0 | 服务端项目错误 0

端到端:
  进房 → 开拍（角色出现）→ 出价（auction 动作）→ 赢下
  → 拍成页（左仓库右物品栏）→ 确认 → 结算（win 动作）→ 回大厅 → 再开一局

售卖:
  连卖 20 件无卡顿；写库次数 ≤ 2

存档:
  停止 Play → 重启 → coins / xp / 件数 / 角色选择 完全一致
```

---

## 7. 开工前的人工步骤（需要你操作）

1. 我创建 `ServerStorage.BidBloxBackup_20261019_B` 快照（4 个根节点）
2. **你手工导出磁盘备份**：
   - Studio 菜单 `File` → `Save to File As...`
   - 路径建议 `D:\AI\Workspace\Testing Area\backup\BidBlox-20261019-B.rbxlx`
   - 确认文件生成后再告诉我"可以开工"

---

## 8. 剩余开放问题

**无。** 全部决策已锁定。等你放行后从 **批 1（T1 售卖优化）** 开始。
