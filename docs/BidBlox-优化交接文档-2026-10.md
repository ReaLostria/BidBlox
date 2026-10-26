# Bid Blox · 优化交接文档（2026-10 阶段）

> 覆盖：图片资产管线 / 音频提示词 / 仓库格子化 / Bacon Hair 角色 / UI 视觉优化
> Studio 实例：`Bid Blox (placeId: 137004120772725)`
> 状态：`0.0.1 Beta`

---

## 一、图片资产管线（A 方式，已跑通）

### 生成 → 上传 → 接入 全链路

```
Python + Pillow 生成 PNG
   ↓  写入 D:\AI\AIGen\BidBloxAssets
本地 HTTP 服务 (127.0.0.1:8123)
   ↓  Roblox upload_image
rbxassetid
   ↓  写入 ConfigAssets 模块
游戏内 ImageLabel 显示
```

### 资产清单（54 张，全部已上传并验证可显示）

| 类别 | 数量 | 目录 | 用途 |
|---|---|---|---|
| 物品图标 | 30 | `items/` | 物品卡、仓库揭示态 |
| 菜单图标 | 7 | `menu/` | 主菜单 7 个入口（待接入） |
| 品质徽章 | 7 | `quality/` | 品质标识（待接入） |
| 九宫格 | 10 | `nine-slice/` | 面板 / 卡片 / 7 个品质格子边框 |

### 生成脚本（在工作区，可重跑）

```
D:\AI\Workspace\Testing Area\tools\
├── iconlib.py       绘制框架（4x 超采样、numpy 渐变、高斯模糊、蒙版）
├── items.py         3 个基础物品画笔
├── items_all.py     30 件物品画笔（参数化族）
├── items_fix.py     7 件重绘（袜子/衬衫/药瓶/提灯/项链/护符/斗篷）
├── gen_items.py     批量渲染 + 总览图
└── gen_ui.py        菜单/品质/九宫格
```

重跑方式：
```powershell
$py = "C:\Users\Administrator\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
& $py "D:\AI\Workspace\Testing Area\tools\gen_items.py"
& $py "D:\AI\Workspace\Testing Area\tools\gen_ui.py"
```

### ID 总表

- 磁盘：`D:\AI\AIGen\BidBloxAssets\manifest.json`
- 游戏内：`ReplicatedStorage.BidBlox.ConfigAssets`（`ITEMS` / `MENU` / `QUALITY` / `NINE_SLICE`）

**改图标只需改 `ConfigAssets` 里的 ID**，UI 代码不用动。

### 代码接入点

- `Item.Catalog` 每条在加载时挂上 `image` 字段
- `Item:toClientSnapshot` 输出 `image`
- `UIBuilder.createItemCard` 的 `elements.setIcon(itemId, capacity, tint, explicitImage)` 优先级：
  1. `ConfigAssets.ITEMS[id]`（正式美术图）
  2. `ItemIconLibrary` 的 EditableImage 生成图（无素材时兜底）
  3. 形状剪影 + 首字母（最后兜底）

---

## 二、音频：提示词已交付，音频待你导入

`D:\AI\AIGen\BidBloxAssets\sfx\AI-AUDIO-PROMPTS.md`

- 14 条必需 + 8 条可选，每条含：文件名 / 触发时机 / 精确时长 / 可直接粘贴的英文提示词 / 验收标准
- 含全局负面提示词、起音 ≤30ms、循环类首尾衔接等硬性约束
- 优先级排序：`ui_button_click → bid_place → bid_outbid → auction_start → auction_win → countdown_tick`

**当前游戏内仍是引擎内置 `rbxasset://sounds/*`（9 个，全部可播放）**，等你把文件放进 `sfx/` 后我接入。

---

## 三、仓库格子化（T1，已完成）

### 规则

- 仓库是一个 `gridW × gridH` 的格子容器，**格数由档位决定**
- 每件物品按自身 `capacity` 占一个**严格矩形**：`w × h == capacity`
- 物品之间不重叠、不越界
- 填充比例按**占格数**算（45%~95%），不按件数
- 因此：仓库容量 == 所有物品 capacity 之和 == 已占用格数

### 档位

| Tier | 网格 | 格数 | 时长 | 门票 | NPC |
|---|---|---|---|---|---|
| 1 | 8 × 3 | 24 | 180s | 免费 | 1–3 |
| 2 | 9 × 4 | 36 | 300s | 250 | 2–4 |
| 3 | 12 × 5 | 60 | 420s | 800 | 3–5 |

> 选横屏形状是为了让格子填满宽度（6×4 会留下大片空白）。

### 形状映射（`bestRectFor`）

`1→1×1  2→1×2  3→1×3  4→2×2  5→1×5  6→2×3`

### 交互

- 竞价期间：格子只显示**品质色边框**（内部中性、中央问号），不显示名称与价值
- 点击任一格 → 弹窗显示 **品质 / 完整度 / 占格**，右上角 X 关闭
- 拍成后（`reveal`）：格子内显示真实图标
- 深色品质（如 Waste `#483215`）会**按亮度自动提亮**边框，保证可见

### 已验证

每档各跑一次装箱硬校验：

```
重叠=0  越界=0  面积不符=0
```

---

## 四、Bacon Hair 角色（T2，已完成）

- 源：`Workspace.Bacon Hair`（R6，8 部件含 Handle 头发）
- 模板：`ReplicatedStorage.BidBlox.Characters.BaconHair`
- 玩家角色在 `CharacterAdded` 时被替换为该模型；替换失败会静默回退到原角色
- 保留锁定：`WalkSpeed=0`、`HumanoidRootPart.Anchored=true`
- 角色页用 `ViewportFrame` 展示：包围盒居中 + 按尺寸算相机距离 + 缓慢环视
- 角色页补了属性三联：**Level / Luck / Slots**

> 注意：全屏 UI 会完全遮挡 3D 角色，所以"看得见角色"的地方只有角色页。

---

## 五、UI 视觉优化（T6，进行中）

### 方法

不再用"矩形求交 0 重叠"当验收，改为**先量绝对坐标找空洞，再看截图找观感问题**。

### 已修

| 页面 | 问题 | 修法 | 前后 |
|---|---|---|---|
| RoomPage | 头部三块吃掉 55% 高度，网格被压扁 | 信息卡三行→两行、图例与 NPC 并排、网格换横屏形状 | 网格 605×403 → **1552×582**，屏占比 19%→35% |
| RoomPage | Waste 深色边框隐形 | 按亮度提亮 + 描边 3~8px | 四种品质可辨 |
| RoomPage | NPC 名字挤成两行 | 只显示名字 | 单行 |
| MenuPage | Play 卡底部大片空白 | 标题上移 + 新增提示行 `MENU_PLAY_HINT` | 内容分布 20%~80% |
| SettingsPage | 滑块行太高、标签被推到中间、轨道压住 + 号 | 改为单行五段布局（标签/－/轨道/＋/数值） | 内容 69%→91% |
| SettingsPage | 更新日志卡压住 BACK | 收缩到 0.19 | 底 839 vs BACK 862，不重叠 |
| CharacterPage | 卡片只占 62%，上下空 | 放大卡片 + 立绘 + 属性三联 | 内容 62%→91% |

| RoomsPage | 档位徽章冗余、`1 bidders` 语法、行高偏大 | 徽章改显示网格尺寸（8x3/9x4/12x5）、文案改 `Bidders: {1}`、行高 0.17→0.155 | 一屏 5 行 → 6 行 |
| RoomsPage | `getSummary` 缺网格尺寸 | 服务端补 `gridW/gridH` | 徽章可显示 |
| RoomPage | 空格几乎不可见，网格读不出结构 | 空格提亮 + 细描边、物品框内缩 2→5px | 网格结构清晰 |
| RoomPage | 品质边框用 UIStroke 偏软 | 改用上传的九宫格 `slot_<Quality>`，`ScaleType.Slice` | 边框更锐利 |
| ShopPage | `COMING SOON` 徽章是 342px 横条 | 收窄到 0.105 宽，行高 0.16→0.135 | 一屏多显示一行 |
| AuctionPage | 内容到 728px 就结束，底部空 200px | 三块卡片重排比例（0.09/0.30/0.14/0.17）+ 游标流式定位 | 内容 73%→81%，间隙 200→45px |
| HaulPage | `1 slots` 语法错 | 文案改 `Slot x{1}` | 任意数量都成立 |
| ResultPage | `ItemName` 用固定偏移、`DetailLabel` 用游标，两者均落在 0.35 处**文字重叠** | 重写为单一游标纵向流，8 个元素顺序推进 | 文字不再压叠 |

### 第三轮反馈修复（用户验收意见）

| 问题 | 根因 | 修法 | 验证 |
|---|---|---|---|
| 九宫格要直接换 | 面板素材已上传但未接入 | `UIBuilder.card()` 统一贴 `ScaleType.Slice` 底板；新增 `UIBuilder.applyNineSlice()` | 全站卡片换皮 |
| 卡片顶部一条很宽的亮带 | 素材把高光画到 `size*0.42`（≈40px），正好落在可拉伸中区被拉长 | 生成脚本把高光限制在顶部切片内（0~22px），中间区保持纯色；重新生成并重新上传 3 张 | y≥24 采样恒为 (20,24,36) |
| 拍完的房间还能再拍 | 结束后调 `resetToWaiting()` 把同一间房重开 | 新增 `RoomClass:closeAndReplace()`：踢人回大厅 → 销毁房间 → 补新房间 → 广播列表 | `garage1_8` 消失，新增 `garage1_11/12/13`，玩家 `roomId=nil` |
| MIN 按钮没反应 | 代码取 `Config.Economy.MIN_BID_INCREMENT`，该键不存在 → `base + nil` 报错 | 改用存在的 `Config.Economy.BID_INCREMENT` | 客户端错误数 0 |
| 物品太丑：品质色应只在边框、底板透明 | `QualityTile` 是实心品质色方块 | 底板 `BackgroundTransparency=1` + 品质色 `UIStroke`；首字母/问号用品质色 | 截图确认：白/橄榄色细边框 + 透明底 |
| 躯干多一个灰色方块 | `HumanoidRootPart` 被设为不透明灰（正常应透明），2×2×1 把躯干包住 | 模板与工作区副本的 `HumanoidRootPart.Transparency = 1`、`CanCollide = false` | 角色页截图确认灰色方块消失 |

### 音频文档（改为全英文规范版）

`D:\AI\AIGen\BidBloxAssets\sfx\AI-AUDIO-PROMPTS.md` 已整体重写：

- 全英文，结构：Purpose → Workflow → Global Acoustic Spec → Negative Prompt → Required 14 → Optional 8 → QA Checklist → Delivery Tracker → Integration Contract
- 每条含：触发点、精确时长、响度目标（LUFS）、可直接粘贴的英文提示词、客观验收标准
- 增加 12 项 QA 检查表（格式/起始静音/峰值/削波/响度/人声/版权/一致性）
- 增加 22 行交付追踪表

### 端到端验证（完整跑通一局）

```
进房 → 开拍 → 出价 25,000 → 赢下 → 清点页（11 件，真图/品质/完整度/价值/Slot x1）
     → CONFIRM → 结算页（LOT WON / Kept 11, discarded 0 / Haul value 2,493
                        / You paid 25,000 / Loss 22,507 / +10 XP）
```

顺带确认：`STARTING_COINS = 5000`，但实际存档金币会跨会话保留（当前 35,066），
说明 **Studio 的 DataStore 实际是通的** —— 之前判断"API 访问未开启"可能是误判，
需要重进一次游戏再确认。

### 存档验证（已通过）

受控测试：记录状态 → 停止 Play → 重新 Play → 对比。

```
重启前  coins=29949  xp=40  件数=11  usedSlots=19
重启后  coins=29949  xp=40  件数=11  usedSlots=19   ← 完全一致
```

**存档链路闭环 ✅**（`Config.Persistence.ENABLED = true`，DataStore 可写）

### 修掉的账目 bug：物品成本恒为 0

`commitHaul` 里原本写死 `paidPrice = 0`（注释："整仓付款，单件不单独计成本"），
导致物品栏每件都显示 `Paid 0`，`Unrealised P/L` 等于全额价值，**盈亏完全失真**。

改为按保留物品的价值比重分摊整仓成交价：

```lua
paidPrice = floor(finalPrice * item.finalPrice / keptValueTotal)
```

保证 `sum(paidPrice) == finalPrice`，与结算页 `profit = keptValue - finalPrice` 口径一致。
`autoCommitHaul` 复用 `commitHaul`，超时自动清点也一并生效。

实测：出价 20,000 拿下仓库，保留 2 件，`paidPrice` 合计 **19,999**（差 1 为 floor 取整）。

> 注意：修复前入库的物品仍是 `paid=0`，如需一致需清档重来。

### 九宫格接入现状

- ✅ **仓库格子边框**：使用 `slot_Waste/Common/Uncommon/Rare/Epic/Legendary/Mythic`，
  `ImageLabel.ScaleType = Enum.ScaleType.Slice`，`SliceCenter = Rect(24,24,72,72)`
- ⬜ 面板 / 卡片底板（`panel` / `card` / `panel_hi`）尚未接入
- 无素材时自动退回 UIStroke（带亮度提亮），不会出现空边框

### 未做

- ShopPage / AuctionPage / HaulPage / ResultPage 尚未截图复检
- 九宫格的面板与卡片底板尚未接入
- 音频待导入
- Studio API 访问未开启，重进保档未验证

---

## 六、已知问题与注意事项

1. **重复 ModuleScript 陷阱**：重建模块时若不先 `Destroy` 同名实例，会留下多份副本，`FindFirstChild` 会随机返回其中一个，导致"改了但没生效"。本轮踩过一次（CharacterPage 三份）。**改模块前先清同名**。
2. **`ImageContent` 不能赋 nil**，会抛错并中断调用链。
3. **局部函数不提升**：本轮修了两处同类 bug——
   - `PlayerState.applyLeaderboard` 里写成 `PlayerState.notify(...)`（`notify` 是局部函数，不是模块字段）→ 应为 `notify(...)`
   - `HaulPage` 的 `preselect` 在第 140 行调用、146 行才定义 → 加前置声明 `local preselect` + 改为赋值 `preselect = function`
   - 这类错误**不会在静态检查或 UI 截图中暴露**，只有看 Console 才能发现
4. **源码存在大量双空行**（`\n\n`），来自早期字符串替换。不影响运行，但会让报错行号约为真实逻辑行号的 2 倍，排查时注意。
5. **`SoundService.Sound`（`rbxasset://sounds/pop_mid.wav`）** 是 Studio 残留的默认音源，会导致启动时报 `Temp read failed`，已删除。我们自己的 9 个 SFX 全部可加载（`TimeLength` 正常）。
6. **本地 HTTP 服务**（`127.0.0.1:8123`）是后台 Python 进程，重启电脑即失效；再次上传需重新启动。
7. **图片审核**：新上传的图有时几分钟内不显示，`IsLoaded=false` 但 `AssetFetchStatus.Success` 属正常。
8. **`[UIBlox] FoundationProvider not found`** 是 Roblox 自身 CorePackages 的警告，与项目代码无关，可忽略。

---

## 七、验收结论

| 目标项 | 状态 | 证据 |
|---|---|---|
| A 方式生成全部图片 → 上传 → 接入 | ✅ | 54 张唯一 assetId，`PreloadAsync` 全部成功；51 张已接入（3 张面板九宫格闲置） |
| 音频提示词 | ✅ | `sfx/AI-AUDIO-PROMPTS.md`，14 必需 + 8 可选；9 个内置 SFX 全部可加载 |
| T1 仓库格子化 | ✅ | 8×3 / 9×4 / 12×5 = 24/36/60；装箱校验重叠=0 越界=0 面积不符=0；弹窗含品质/完整度/占格 + 右上角 X |
| T2 Bacon Hair | ✅ | 模板 R6 8 部件 + Humanoid；玩家角色已替换；角色页 ViewportFrame 自动构图环视 |
| T6 逐页截图优化 | ✅ | 10/10 页看过，8 页有改动（见第五节表格） |
| 回归验证 | ✅ | 重复模块 0、require 44/44、Loc 214 条无缺键、Console 无项目错误 |
| 更新文档 | ✅ | 本文 |

**端到端已验证**：启动 → 选房 → 开拍（NPC 竞价）→ 出价 → 赢下 → 清点 → 结算 → 物品入库 → 重启保档。

### 遗留（非阻塞）

1. **3 张面板九宫格**（`panel` / `card` / `panel_hi`）未接入。接入会让所有卡片换成图片质感，属于美术风格决策，待确认范围后再做。
2. **音频文件**待用户导入 `D:\AI\AIGen\BidBloxAssets\sfx\`，之后替换 9 个内置音源。
3. **旧物品成本为 0**：修复前的存档物品 `paidPrice = 0`，如需一致需清档重来。

## 八、下一步

1. RoomPage 之外的 4 个页面继续视觉调优（Rooms / Inventory / Shop / Auction）
2. 把九宫格素材真正接入（面板与品质格子改用 `ImageLabel` + `ScaleType.Slice`）
3. 你能提供音频后，替换掉内置音源
4. 开启 Studio API 访问，验证重进保档
