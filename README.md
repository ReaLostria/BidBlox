# Bid Blox — 源码审阅快照

Roblox 拍卖经营游戏《Bid Blox》的**代码快照**，专供代码审阅使用。
版本 `0.0.1 Beta`，placeId `137004120772725`。

本仓库是**只读快照**：这里是全部游戏逻辑源码，不含美术资源二进制、截图、构建产物。

---

## AI 内容生产工作流（`content-tools/`）

本仓库除了游戏源码，还包含一套**多 Agent 协作的内容生产流水线**：四个分工不同的 Bot 接力产出结构化内容草稿，其中审校 Bot 会对上游的每一条事实断言做机器校验，不通过就带着**具体错误位置**打回重写。

| Bot | 职责 | 产出 |
|---|---|---|
| Bot1 调研员 | 从 `src/` 与 `docs/` 抽取可验证事实（配置值、规则、数值），建立事实库 | `01_brief.json` |
| Bot2 撰稿 | 只用事实库里的事实写作，逐条标注出处 | `02_draft_vN.json` |
| Bot3 审校 | 事实探针 + 风格检查，输出 blocker/warning 与**重写指令** | `03_review_vN.json` |
| Bot4 制作 | 通过后打包成可发布素材（标题/正文/封面/标签/字幕分段） | `04_output/production_pack.json` |

- 运行入口：`content-tools/run_content_pipeline.ps1`（Windows PowerShell 5.1 可跑，无第三方依赖）
- 完整说明：[`content-tools/README.md`](content-tools/README.md)
- 现成运行记录：[`content-tools/runs/demo_run_01/`](content-tools/runs/demo_run_01/) —— 首稿被拦 5 条，重写后通过，含逐轮 JSON 与日志

---

## 给审阅者的三条关键事实

1. **`src/` 是真源。** 真实的 Roblox place 通过 [Rojo](https://rojo.space/) 与本目录双向同步；磁盘上这份代码就是线上跑的那份，不存在"另一个版本"。
2. **服务端权威。** 所有钱、物品、等级只在 `ServerScriptService/` 里算；客户端 `src/ReplicatedStorage/BidBlox/UI/` 只负责画界面和发请求。任何"客户端改了就能生效"的判断都是误读。
3. **所有可见文字走 `Loc.get(key, args)`。** 界面里出现英文字面量 ＝ 缺陷（少数调试输出除外）。

---

## 目录结构

```
src/
  ReplicatedStorage/BidBlox/
    Config.lua            所有数值（经济、房间档次、掉落表、NPC、UI 尺寸）—— 硬编码数值视为缺陷
    ConfigAssets.lua      图片资源 ID 表（物品图标正式版/破损版、菜单图标、九宫格）
    Audio/                音效定义（SoundManager 按名字取）
    Characters/           玩家角色模型（BaconHair / Noob / Doge / Guest / Builder / 8 个 NPC）
    Modules/              纯数据与规则：Item / Quality / PlayerData / PlayerInventory /
                          LevelManager / NpcBidder / Bid / Skill / PlayerState …
    Util/                 Loc（文案）/ Net（Remote 封装）/ UITheme（配色与基础控件）/
                          SoundManager / Util
    UI/                   UIBuilder（所有页面构建，约 3400 行）/ UIManager（切页与动画）/
                          WarehouseGrid（仓库格子墙）/ ItemViewport（3D 物品视口）/
                          CharacterViewport（角色视口 + 动作）/ NpcAnimator /
                          Pages/（10 个页面控制器）
  ServerScriptService/BidBlox/
    Bootstrap.server.lua  所有 Remote 的入口与校验（约 900 行）
    Core/                 AuctionRoom（整仓竞拍状态机）/ RoomManager / GameManager /
                          Persistence（存档 + 会话锁）/ InventoryService /
                          MarketplaceService / LeaderboardManager / PlayerModelManager / TradeService
    Security/             RateLimiter / InputValidator / AntiCheatLogger / SecurityManager
  StarterPlayer/StarterPlayerScripts/GameClient.client.lua   客户端事件中枢
  ReplicatedFirst/BidBloxLoading/                            加载画面
content-tools/             NPC 与道具的程序化建模生成器（纯 Luau，跑在 Studio 里建模型）
                           + 多 Agent 内容生产流水线（agents/ · runs/ · run_content_pipeline.ps1）
docs/                      设计文档、历史审查报告、审计结论
```

---

## 游戏怎么玩（评审需要的最小上下文）

1. 大厅列出 10 个车库（Garage Tier 1/2/3），不同档次：格数 24/36/60、入场费、NPC 数量、时长。
2. 进房 → 开拍。仓库里每件物品占 1–6 格，用**品质色边框 + 问号**展示，拍前看不到是什么。
3. 出价与 NPC 竞价。NPC 有心理上限，**硬上限 = `basePrice × 1.15`**（这条不能破）。
4. 赢下后进入清点页（45 秒）：格子仍是盲盒，点一次揭示、再点看详情；挑要留的，按容量收纳。
5. 确认时**才真正扣钱**，物品进背包。
6. 物品栏是格子墙，可按品质/价值/完整度/占格排序，可锁定（锁定件不能一键卖），可批量卖。
7. 卖出价 = `物品价值 × 0.85`。

一条实测数据：赢一仓 15 件、总值约 1,800、出价 5,767 → 净亏约 3,100（盲拍必亏，符合设计意图）。

---

## 已知限制（不必再报）

- 交易系统 `MarketplaceService` 处于 `ENABLED = false`，未接 UI。
- 角色购买只做了"解锁 / COMING SOON"入口，价格待定，没有 EquipCharacter Remote。
- 8 个拍卖 NPC 的外观是纯 Part 程序化拼的（非 Mesh），审阅时请按"内容占位"理解。
- 没有单元测试框架；验证方式是真机 Play（结果记录在 `docs/`）。

---

## 这次希望你看什么

优先级从高到低：

1. **致命正确性**：钱/物品/存档会不会凭空增减、丢失、复制；状态机有没有走不到的死角。
2. **完成度**：按"一个 Roblox 经营游戏该有的东西"对照，缺什么（用 `docs/BidBlox-第9轮任务流-V2.md` 的清单核对已完成项）。
3. **UI/UX**：每个页面的信息层次、可读性、重叠、移动端可用性。
4. **经济数值**：掉落表、价格、赔付比例能不能撑住长期留存。
5. **代码质量**：重复、死代码、隐式耦合、命名与 `Config` 覆盖情况。

输出请带 `文件:行号`，并区分【缺陷】【缺失】【建议】。

## 最新一轮（2026-10-26）

先读 [docs/BidBlox-UI审查交接-2026-10-26.md](docs/BidBlox-UI审查交接-2026-10-26.md)：本次 UI 改动（按钮按压反馈 / 数字滚动 / 环形倒计时 / 竞价页 CTA）、两个已修真 bug、以及 15 条定向提问。它包含『上一轮报告 3 处失真的纠正』，请先看那一节再下结论。

