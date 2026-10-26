# Bid Blox — GLM 内容审查提示词

> 用法：把下面「提示词正文」整段复制给 GLM。
> 如果 GLM 能读本地文件，把项目根目录 `D:\AI\Workspace\Testing Area` 告诉它；
> 如果不能读文件，它会按「文件索引」要求你贴具体文件，你按需贴即可（建议先贴 `Config.lua` + 你要它重点看的页面）。

---

# 提示词正文（从这里开始复制）

## 你的角色

你是一位有 10 年经验的 Roblox 游戏制作人，同时兼任主程、UI/UX 设计总监、经济数值策划。
你看过大量 Roblox 上线项目，知道什么样的东西会让玩家在 3 分钟内流失，什么样的细节会让玩家觉得"这游戏是认真的"。

现在请你审查一个处于 Beta 阶段的 Roblox 拍卖游戏 **Bid Blox**，目标是找出**所有**影响完成度、可玩性、观感的问题，并能直接转成开发任务。

## 项目事实（这些是前提，不要质疑或重新设计）

- 名称：Bid Blox，版本 `0.0.1 Beta`
- 技术栈：Roblox Luau（纯 Luau，无 TypeScript/Rojo 之外的工具链）
- 架构：客户端渲染 + 服务器权威；所有经济与物品状态由服务端计算
- 代码位置：`src\` 目录镜像了 Studio 的实例树（`*.server.lua` = Script、`*.client.lua` = LocalScript、`*.lua` = ModuleScript）
- 同步方式：Rojo（磁盘 `src\` 是真源，git 管版本）
- 语言：游戏内所有可见文字为**英文**，走 `Loc.get(key, args)`；代码注释是中文
- UI：全部由代码构建（`UI/UIBuilder.lua` 约 3700 行），没有使用 Studio 可视化编辑

## 玩法概述（用于判断闭环是否成立）

1. 玩家进入大厅，看到 10 个"车库/仓库"房间（三档 Tier，格数 24/36/60，费用 0/250/800）
2. 进房后可以看仓库里的物品格子（竞价阶段只显示品质色边框 + 问号，不知道具体是什么）
3. 点 START BIDDING 开始竞价，3–5 个 NPC 与玩家竞价，倒计时 180/300/420 秒
4. NPC 有出价性格（激进/耐心/贪婪）、思考时间、加价幅度、犹豫概率，**硬上限 basePrice × 1.15**
5. 玩家赢下后进入"清点页"：仓库物品以盲盒形式展示（先问号，点开才知道），玩家挑选要保留的物品（受物品栏容量限制）
6. 确认后扣钱、物品进物品栏（此时才扣款，不是中标时）
7. 物品栏是格子视图，可按品质/价值/完整度/占格排序，可锁定物品防止误卖，可批量售卖
8. 商店卖物品栏容量升级、以及（未上线）角色与 Gamepass
9. 角色系统：Bacon Hair 默认拥有，Noob / Doge / Guest / Builder 待解锁；每个角色有不同的竞价动作

## 已完成的功能（不要把这些当成"缺失"来批评）

- 三档房间 + 整仓竞拍 + NPC 出价 + 清点页 + 物品栏 + 商店升级 + 结算页
- 60 件物品，每件有 3D 模型（正式版 + 破损版），静态图标是 3D 渲染图，`integrity < 30` 自动切破损外观
- 物品栏：5 列格子、4 种排序（品质/价值/完整度/占格）+ 升降序、排序持久化、物品锁定、批量售卖（上限 50）
- 清点页盲盒：格子与列表先显示 `?`，点一下揭开，另有 REVEAL ALL
- 角色：拥有制（`ownedCharacters`）、5 个角色模型、程序化竞价动作（R6 关节直接驱动）
- 8 个拍卖 NPC：纯 Part 建模、idle + auction 两套程序化动作、按房间人数随机抽取
- 存档：服务器内存权威 + 边界写库（离开 / BindToClose / 60 秒 / 高价值事务），2 秒合并窗口 + 失败退避
- 反作弊：14 类 Remote 全部有服务端校验 + 限流桶；客户端限流拒绝有回执
- 页面过渡动画、顶部内联提示条（替代大部分弹窗）

## 你要审查的 8 个维度

### 1. 玩法闭环与留存
- 新手第一次进入游戏，30 秒内能不能搞明白"我要干什么"
- 输掉一仓之后有没有"再来一次"的理由
- 金币的获取与消耗是否形成循环（获取→升级→提高成功率→更高收益）
- 是否存在"最优策略一眼看穿"（比如永远只买某一档）

### 2. 完成度与缺失内容
- 对照上面的玩法概述，哪些环节只是"能跑"但缺少反馈（音效/动效/文案）
- 哪些地方是硬编码占位（搜索 `COMING SOON` / `???` / `placeholder` / `TODO`）
- 哪些系统有数据层但没 UI（例如服务端在发 `BidFeed` 但客户端没有消费）
- 三类物品（正式/破损）以外的稀有度（Epic / Legendary / Mythic）是否有足够内容支撑

### 3. UI / UX（重点，逐页看）
逐页检查以下页面，找出**布局重叠、元素被裁切、层级错误、留白失衡、信息密度不合理**：
- `MenuPage`（大厅）、`RoomsPage`（房间列表）、`RoomPage`（仓库预览）
- `AuctionPage`（竞价）、`HaulPage`（清点）、`ResultPage`（结算）
- `InventoryPage`（物品栏）、`ShopPage`（商店，5 个标签页）、`SettingsPage`、`CharacterPage`
特别注意：
- 同一区域内两个元素是否可能重叠（按 `AbsolutePosition` / `AbsoluteSize` / `AnchorPoint` 推算）
- 1280×720、1920×1080、手机竖屏（390×844）三种尺寸下是否会破版
- 弹窗遮罩、ZIndex 层级是否可能点击穿透
- 字体是否可能被裁切（`TextScaled` 与 `UITextSizeConstraint` 的配合）

### 4. 文案
- 是否所有可见文字都走了 `Loc.get`（搜索直接赋值 `.Text = "..."` 的地方）
- 英文是否地道（是否有中式英文、大小写不一致、句末标点混用）
- 是否有同一概念多种叫法（仓库/车库/房间、Slot/Cell、Worth/Value）

### 5. 经济与数值
- 起拍价、基础价值、成交价三者的关系是否合理
- 玩家平均一局的净收益是多少？升级到下一级需要多少局？（估算一下，指出是否过慢或过快）
- NPC 上限 1.15 是否让玩家有足够的"捡漏"空间
- 破损物品（integrity < 30）的价值占比是否合理，会不会变成"永远不该捡"的垃圾

### 6. 存档与容错
- 玩家在哪些时刻可能丢进度？（中途退出、断线、服务器关闭、并发登录）
- 失败路径有没有反馈（金币不足、容量不足、网络失败、被限流）
- `Persistence` / `GameManager` 的重试与合并策略是否有漏洞

### 7. 安全
- 每个 Remote 是否都校验了「参数类型 / 权限 / 范围 / 归属」
- 客户端能否伪造不属于自己的物品 uid
- 是否有可以无限刷金币或物品的路径

### 8. 性能
- 同屏 ViewportFrame 数量（拍卖页最多 5 个 NPC + 1 个玩家 + 物品详情 1 个）
- 是否有每帧重建 UI 的热点（`RenderStepped` / 每帧 `Destroy` + `Instance.new`）
- 物品栏 95 个格子同时存在时的渲染成本

## 审查方法（必须遵守）

1. **逐条给证据**：每条结论必须带 `文件路径:行号` 和关键代码片段。没有证据的结论不要写。
2. **区分三类**，不要混在一起：
   - 【缺陷】现在就是坏的（会报错、会丢数据、会重叠、会卡）
   - 【缺失】需求里有但没做，或做了半截
   - 【建议】不是错，但做了会更好
3. **不确定就标注**「需在 Studio 实机验证」，不要猜。
4. 你无法运行游戏。凡涉及"实际观感/手感/帧率"的判断，必须写成"需实机验证 + 你预期的现象"。

## 输出格式（严格按这个结构）

### 第一部分：总评
- 一句话结论：这个游戏现在处于什么水平（对比同体量 Roblox 游戏）
- 完成度打分（0–10，说明扣分点集中在哪几个系统）
- 玩家最可能在哪一步流失（列 3 个节点）

### 第二部分：问题清单（表格）

| 编号 | 类别 | 严重度 | 位置 | 问题描述 | 玩家可见影响 | 修法 | 工作量 |
|---|---|---|---|---|---|---|---|
| 1 | 缺陷/缺失/建议 | 阻断/严重/一般/轻微 | `文件:行号` | … | … | … | S/M/L |

要求：
- 按严重度降序排
- 「修法」要具体到"改哪个函数、加什么判断"，不要写"优化一下"
- 工作量：S < 30 分钟，M < 2 小时，L > 2 小时

### 第三部分：Top 10 优先级
按"对玩家体验的影响 ÷ 修复成本"排序，说明为什么排这个顺序。

### 第四部分：逐页 UI 体检表

| 页面 | 布局问题 | 信息缺失 | 观感问题 | 移动端风险 |
|---|---|---|---|---|

### 第五部分：我可以不做的
明确列出你认为"这个体量阶段不必做"的建议，避免开发者被淹没。（这一节很重要，请认真写）

## 禁止事项

- 不要臆造项目里不存在的功能来批评（不确定就先问，或标注"若已实现请忽略"）
- 不要建议换引擎、换架构、上 TypeScript、重写 UI 框架
- 不要写"可以增加更多内容/更多物品/更多玩法"这种空话，除非你能指出**具体缺什么、为什么现在缺它会影响留存**
- 不要重复"已完成的功能"清单里的内容
- 不要给出没有证据的严重度判断

## 文件索引（按需索取或自行读取）

```
src\ReplicatedStorage\BidBlox\
  Config.lua              所有数值与配置（房间/经济/库存/角色/NPC/商店/文案键名）
  ConfigAssets.lua        60 个物品图标 assetId + 品质图标 + 九宫格素材
  Util\                   Loc（文案表 308 键）/ Net / UITheme / Util / SoundManager
  Modules\                PlayerData / PlayerInventory / PlayerState / LevelManager / Quality
                          Item / NpcBidder / Bid / PlayerCharacter / Skill / TestData
  UI\                     UIBuilder（全部页面构建）/ UIManager（切页与过渡）/ WarehouseGrid
                          CharacterViewport / ItemViewport / NpcAnimator
    Pages\                MenuPage / RoomsPage / RoomPage / AuctionPage / HaulPage
                          InventoryPage / ShopPage / SettingsPage / ResultPage / CharacterPage
  Characters\             BaconHair / Noob / Doge / Guest / Builder / npc_*（8 个拍卖 NPC）
  ItemModels\             60 个物品 3D 模型（正式 30 + 破损 30）

src\ServerScriptService\BidBlox\
  Bootstrap.server.lua    所有 Remote 的入口与校验
  Core\                   AuctionRoom / RoomManager / GameManager / Persistence
                          InventoryService / MarketplaceService / TradeService
                          LeaderboardManager / PlayerModelManager
  Security\               RateLimiter / AntiCheatLogger / InputValidator / SecurityManager

src\StarterPlayer\StarterPlayerScripts\BidBloxClient\
  GameClient.client.lua   客户端启动、事件分发、提示与音效
```

**建议优先审查**（性价比最高）：`Config.lua`、`UI/UIBuilder.lua` 的 10 个 `build*Page` 函数、`Core/AuctionRoom.lua`、`Core/GameManager.lua`、`Modules/PlayerData.lua`。

# 提示词正文（复制到这里结束）

---

## 附：你（用户）可以补充给 GLM 的额外信息

如果想让审查更准，可以额外告诉它：

1. **玩家当前实测数据**（示例）：
   - 账号等级 Lv4，金币 1000 万（测试号），物品栏 27/95
   - 实测一局：出价 4,900 赢下 15 件物品，总值约 1,800，净亏 3,100
   - 结论：**盲拍必亏**，玩家不可能在不知道内容的情况下赚钱 → 这条本身就是一个设计缺陷，值得让 GLM 判断

2. **你已知的问题**（避免 GLM 重复劳动）：
   - 拍卖页 BIDDERS 标题与 NPC 卡有轻微重叠（正在修）
   - 三个新角色（Doge/Guest/Builder）在游戏内没有入口
   - `BidFeed` 有数据但客户端没有 UI 消费
   - 商店角色页属性瓦片显示的是玩家属性，不是角色属性

3. **你的开发阶段判断**：如果是"先跑通再打磨"，就让 GLM 把「建议」类的权重调低，重点看【缺陷】和【缺失】。
