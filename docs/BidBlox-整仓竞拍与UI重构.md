# Bid Blox —— 整仓竞拍 + UI 重构交接文档（`0.0.1 Beta`）

> 本轮针对你的四条反馈：音效/图片/排行榜缺失、改成整仓竞拍、金币显示不见、UI 重叠严重。
> 全部在 Studio 实机验证，证据见"验证记录"一节。

---

## 一、整仓竞拍（核心机制改动）

### 旧玩法
一个房间里有 N 个拍品，玩家挑**其中一件**竞价。

### 新玩法
**一个房间 = 一个仓库**，玩家拍的是整个仓库。

```
起拍价 = 仓内所有物品起拍价之和
```

验证：某仓 5 件物品，`Σ(物品起拍价) = 315`，仓库 `startingPrice = 315` ✅

### 阶段机

| 阶段 | 说明 |
|---|---|
| `Waiting` | 房间存在，可以看仓库构成，未开拍 |
| `Bidding` | 整仓竞价，NPC 按「基础价总和 × 105%~115%」封顶 |
| `HaulSelection` | 你赢了，揭示全部物品，自选保留哪些 |
| `Done` | 本轮结束，房间倒计时到点后销毁 |

### 竞价期间你能看到什么

规格要求"隐藏名称与价值"，所以竞价时只给：

- 物品数量、总占格、起拍价
- **品质构成色带**（按品质占比铺彩色段 + 图例 `RARE x2  UNCOMMON x2  COMMON x2`）
- 每件物品只显示品质 + 占格，名称显示 `???`，价值显示 `???`

这是判断"值不值得拍"的唯一线索，符合盲拍博弈的设计意图。

### 清点阶段（新增）

赢下后进入 `HaulPage`：

- 揭示每件物品：名称、品质、完整度、真实价值
- 默认按「单位容量价值」从高到低**贪心预选**，装满容量为止
- 逐件 KEEP 切换，实时显示 `Space 6/20`、`4 selected - 21 value`
- 超容量时禁止继续勾选，并在状态栏提示
- 45 秒倒计时，超时自动按预选结果提交
- 赢家彻底掉线则整仓作废并**退款**（不该让玩家白扣钱）

提交时服务端复核：uid 必须属于本仓、不能重复、总占格不得超过剩余容量。

### 服务端新增
- `AuctionRoom` 完全重写为仓库模型（`spawnWarehouse` / `openBid` / `commitHaul` / `autoCommitHaul` / `abandonHaul`）
- 新 Remote：`CommitHaul`
- `SecurityManager.executeBid` 的校验对象从「拍品」改回「房间」——上一版我改成查 `activeLotIndex`，整仓模式下所有出价都会被拒

---

## 二、UI 重构：把"重叠"变成可测量指标

### 上一版为什么会重叠
两个具体原因，都不是审美问题：

1. **Toast 一直显示**：`Visible=true` + 填充透明但**描边透明度 0**，所以屏幕上永远挂着一个空圆角框，压在卡片上。
2. **布局游标只用了 Y，X 硬编码成 0**：所有文字贴着卡片左边缘被裁切。我给游标补了 `ox`（起始 X）字段，并统一改用 `UDim2.new(cursor.ox, 0, y, 0)`。

### 现在的做法
所有卡片内部用**槽位游标**逐段推进：

```lua
local c = Cursor.new(0.06, 0.14)   -- 左边距 6%，从 14% 高度开始
local tY = c:nextY(0.24, 0.02)     -- 占 24%，间距 2%
local dY = c:nextY(0.18, 0)        -- 再占 18%
```

只要各段尺寸之和 ≤ 1，元素之间**不可能重叠**。HUD 用固定区段划分：

| 区段 | X 范围 |
|---|---|
| 头像 | 0.012 – 0.062 |
| 身份（名字/等级/XP/幸运） | 0.070 – 0.280 |
| 金币 | 0.300 – 0.500 |
| 物品栏 | 0.520 – 0.650 |
| 版本号 | 0.845 – 0.990 |

### 自动重叠检测（本轮新增的验证手段）
写了个测试：把 10 个页面各布局一次，取出**所有可见文字控件的绝对屏幕矩形**，两两求交，重叠面积超过较小控件的 20% 即判失败。

```
横屏 总重叠 = 0
竖屏 总重叠 = 0
```

这个检测抓出了三个我肉眼看截图没发现的问题：
- 竞价页快捷按钮 `UDim2.new(0.115 + (i-1)*0.235, 0.56, 0, 0)` 把 `0.56` 当成了 **X 像素偏移**，Y 变成 0，四个按钮全叠在 PLACE BID 上
- 竖屏菜单卡片被挂到了 `page` 而不是滚动容器，7 张卡全堆在左上角（58 处重叠）
- 竖屏列表与 HUD 的安全间距

### 按钮文字上限
`TextScaled` 会让大按钮的文字放大到离谱。给 `UITheme.button` / `label` 都加了 `UITextSizeConstraint`（默认 24 / 30），需要时可单独传 `maxTextSize`。

### 主菜单结构
```
        [HUD: 头像 名字 等级/XP 幸运 | 金币 | 物品栏 | 版本]
BID BLOX
Pick a garage, bid on junk, find treasure

┌───────────────────────┐  ┌──────────────────────┐
│  START BIDDING     >  │  │ COLLECTION     0/20  │
│  10 garages open      │  ├──────────────────────┤
│                       │  │ SHOP                 │
│                       │  ├──────────────────────┤
│                       │  │ TOP COLLECTORS       │
│                       │  │ #1 Lost_Gold - 5,000 │
└───────────────────────┘  └──────────────────────┘
[CHARACTER ] [SETTINGS] [TRADE SERVER] [REDEEM CODE]
```

竖屏时改为单列滚动列表。

---

## 三、金币显示

**根因**：数字标签实际位置在 x=1002–1168，而「0/20」按钮占 861–1045、版本号占 1075–1235 —— **两头都被压住**，只剩 30px 缝隙装不下 `5,000`。

不是颜色问题，不是层级问题，是纯几何冲突。重做 HUD 区段后正常显示（金币图标 + 数字独占 0.300–0.500 区间）。

---

## 四、排行榜（两套并存）

### 问题一：文件夹名大小写
引擎只认**全小写** `leaderstats`。原代码写的是 `Leaderstats`，所以原生排行榜完全不出现。已修正。

### 问题二：数据提供者注入时序
`LeaderboardManager.init(provider)` 的注入在运行时没生效。改成**显式传参**，不再依赖初始化顺序：

```lua
leaderboard = LeaderboardManager.getTop(5, function(p)
    return GameManager.getPlayerData(p)
end)
```

### 自绘面板
因为内置排行榜属于 CoreGui，我的截图工具抓不到、无法自证，所以在主菜单加了一个 `TOP COLLECTORS` 卡片（前三名，自己那行高亮金色）。两套同时存在：

- 原生 `leaderstats`：`Level` / `MostExpensive` / `TotalAssets`
- 自绘面板：`#1  Lost_Gold  -  5,000`

---

## 五、音效

上一轮我留的是空 `SoundId`（等于没有）。本轮换成**引擎内置音源** `rbxasset://sounds/*`。

原因：这台 Studio 访问不了资源 CDN，所有 `rbxassetid` 都返回 `SslConnectFail`（连玩家头像配件都加载失败）。内置音源随客户端发布，不走网络。

逐个探测 + 实际播放验证：

```
可播放(9/9): AuctionLose, AuctionStart, AuctionWin, BidPlaced, BidRejected,
             ButtonClick, CoinEarn, Error, LevelUp
ButtonClick Playing=true TimePosition=0.30
```

`pop_mid.wav` 这个文件不存在，已换掉。

---

## 六、物品图片：运行时生成真实位图

这是本轮最花心思的一项，因为两条常规路都走不通：

| 方案 | 结果 |
|---|---|
| `rbxassetid` 位图 | ❌ CDN 不可达，无法验证，塞错 ID 会变破图 |
| `rbxasset://` 内置贴图 | ⚠️ 只有 5 张可用（笑脸/白圆/占位图），做不了物品美术 |
| **`EditableImage` 运行时生成** | ✅ 完全本地，不下载任何东西 |

### 实现
`ReplicatedStorage/BidBlox/UI/ItemIconLibrary`（286 行）

- 64×64 画布，`buffer` 逐像素写入，`WritePixelsBuffer` 提交，`Content.fromObject` 挂到 `ImageLabel.ImageContent`
- 9 种原型，每个独立配色：`ring`(金) `crown`(亮金) `blade`(钢) `shield`(铜红) `bottle`(药绿) `hammer`(铁灰) `gem`(蓝宝石) `scroll`(羊皮纸) `crate`(木)
- 绘制技巧：椭圆/矩形/锥形填充 + 描边（边缘压暗）+ 左上高光 + 环形按半径生成明暗过渡
- 按物品 id 关键字匹配原型（`silver_ring`→ring、`excalibur`→blade、`crown_of_kings`→crown…），匹配不到则按体积兜底
- 生成结果按原型缓存，9 个图标只算一次

### 降级
如果运行环境不支持 `EditableImage`，自动退回「品质色块 + 形状剪影 + 首字母」，并打一条 warn。不会报错、不会空图。

### 想换成真美术图
只改一个地方：`Item.Catalog` 每条的 `image` 字段填 `rbxassetid://xxx`。UI 已经预留 `ImageLabel`，接上即可覆盖生成图标。

---

## 七、验证记录

### 全量模块
```
require ok = 43/43
Loc keys   = 213，重复 0，缺失 0
```

### 布局
```
横屏 10 页 总重叠 = 0
竖屏 10 页 总重叠 = 0
```

### 整仓竞拍端到端（实机）
```
进房 garage1_7（起拍 8）
开拍 → AuctionPage
出价 4950 → YOU ARE LEADING
结算 → HaulPage     Paid: 4,950 | Space: 6/20
                    4 selected - 21 value | CONFIRM (4 items)
清点卡: 共 4, 已选 4, 有图标 4        ← 预选生效、图标全部渲染
点击 CONFIRM → ResultPage: LOT WON
                    Kept 4, discarded 0 | Haul value: 21
                    You paid: 4,950 | Added to collection | +10 XP
HUD: 金币=50  占用=6/20
物品栏: 4 件 / 4 个图标 | Space 6/20 | Collection value: 21
```

### 音效
9/9 可播放，实际出声。

### 图标库
9 个原型全部生成成功，图库页视觉确认可辨识。

---

## 八、已知限制

1. **物品图标是程序化像素画，不是美术资源。** 想要真美术图需要你上传并给 ID。
2. **原生排行榜无法自证。** 它属于 CoreGui，我的截图工具抓不到。数据层已验证（`leaderstats` 三值正确），建议你在正式客户端看一眼。
3. **Studio API 访问仍关闭**，真实 DataStore 读写没验过（`Enable Studio Access to API Services`）。
4. **单机模式**：`MAX_PLAYERS_PER_ROOM = 1`。多人同房结构保留，调大即可。
5. **重连保档**未验证（依赖第 3 条）。

---

## 九、文件清单

```
ReplicatedStorage/BidBlox/
├── UI/
│   ├── UIBuilder            1929 行，11 个页面构建器 + 游标布局
│   ├── ItemIconLibrary       286 行 ★ 运行时位图图标生成
│   ├── UIManager
│   └── Pages/                10 个控制器（含新增 HaulPage）
├── Util/
│   ├── SoundManager          引擎内置音源
│   └── Loc                   213 条，无重复
└── Config                    HAUL_DURATION=45 等

ServerScriptService/BidBlox/
├── Core/
│   ├── AuctionRoom          ★ 整仓竞拍状态机
│   ├── LeaderboardManager   ★ getTop(count, provider)
│   └── ...
└── Bootstrap                  589 行，新增 CommitHaul 处理
```

---

## 十、下一步建议

按性价比排序：

1. **开 Studio API 访问**，验证「重进金币不变」——这是唯一还没验的核心链路
2. **在正式客户端看排行榜**——确认原生 leaderstats 是否出现
3. **物品图标换成真美术**——你给 30 个 `rbxassetid`，我改 `Item.Catalog.image`
4. **多人同房**——把 `MAX_PLAYERS_PER_ROOM` 调到 2~4，验证多玩家同时竞价
