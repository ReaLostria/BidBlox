# Bid Blox · 第 7 轮进度与待办

> 更新时间：**2026-10-22 00:45**（Asia/Shanghai）
> 10-22 新增：`BidBlox-回归清单-2026-10-22.md`（回滚丢失项 + GLM 审核结论 + 本批修复记录）
> 上一版（10-20 23:49）已归档为 `BidBlox-第7轮进度与待办-2026-10-20.md`
> 项目：Roblox **Bid Blox**，placeId `137004120772725`，版本号 `0.0.1 Beta`
> 代码只存在于 Studio DataModel，**磁盘没有 .rbxl、没有 Git**

---

## 0. 现在第一件事

**在 Studio 按一次 `Ctrl+S`。**

10-20 晚上发生过一次工程回滚：`ItemViewport` 模块和 `Config.Items` 整块消失，原因就是 Studio 关闭重开时没保存。
10-21 凌晨又改了 Config / ItemViewport / UIBuilder / 60 个模型的材质，**全部只在内存里**。

---

## 1. 一句话现状

第 7 轮三个需求里，**②3D 物品模型**已全线打通（30 件正式 + 30 件破损建模完成、导入、上色、接进详情弹窗、破损自动切换）；
**①商店连升**已完成；**③Excel 总表**已交付。
剩下 **P1 静态图渲染**、**P2 全站 3D 版式**，以及一局真实流程验收。

---

## 2. 第 7 轮需求原文（User, 2026-10-20）

1. 「商城升级物品栏容量慢（升级一次保存一次），要像售卖那样处理」
2. 「把所有拍卖物品重构成 Roblox 3D 物品（模型我自己建），分静态图/动态图，平时静态、详情页动态（类似角色模型，鼠标拖动换方向）」
3. 「统计所有物品品质、基础价值等输出 Excel」

后续补充指令：
- m04652「那就先执行除了模型的其他任务」
- m05751「你先好好检查，我过了一眼preview就发现了很多瑕疵，你检查完再告诉我都有什么问题」
- m05768「你先做出样品我看看」
- m05869「你自己看出来问题那就重新搞吧」
- m05900「先补这几件，然后把v1文件删除，我需要的是统一导入，你把v1放进去只会让我错误导入」
- m05986「我已经全部导入，但是模型没有颜色，需要你来上色，再把Workplace上的重复模型删除」
- m06112「重建吧」（指被回滚掉的 ItemViewport）

---

## 3. 已锁定的决策（不要再问）

| # | 决策 |
|---|---|
| Q1 | 静态图由 **3D 模型渲染**产出（不是手绘、不是 Pillow） |
| Q2 | 每件物品都要有 3D 模型 |
| Q3 | 每件两套外观：正式版 + 破损版；品质越高越精细 |
| Q4 | 详情页：拖拽旋转 + 滚轮缩放 + 空闲自转 |
| Q5 | 全站都要 3D 观感，但只有详情页可交互 |
| Q6 | 模型缺失时用粉黑棋盘格占位 |
| Q7 | Excel 列名英文 + 独立 Update Log 页 |
| Q8 | 本轮**不改任何数值**（价格 / 掉落率 / 占格全部保持） |
| Q9 | 商店加「连升 5 级」按钮 + 音效 |
| Q10 | 每批做完停下来等验收 |

补充（R 系列）：
- **破损阈值 `integrity < 30`**（`Config.Items.BROKEN_THRESHOLD`）
- 破损版 = 同一个 mesh + 缺件 / 裂纹 / 凹陷（不是重新建模）
- 占格与模型尺寸：基准最长边 = 格子 70%；1 格 ×0.90、2–3 格 ×1.00、4+ 格 ×1.15
- 粒子只在 Legendary / Mythic，且只在详情页

---

## 4. 本轮已完成

### 4.1 Excel 总表（需求 ③）

`D:\AI\AIGen\BidBloxAssets\BidBlox-物品总表.xlsx`

| 页 | 内容 |
|---|---|
| Items | 30 行 × 14 列（id / 名称 / 品质 / 占格 / 基础价 / 价值 / 描述 / 外观 …） |
| Quality | 7 档，含三档真实掉落率（取 `Config.Quality.DROP_TABLE`） |
| Update Log | 30 条 ADD 记录 |
| AddNewItem | 新增物品的填表模板 |
| Notes | 备注 |

合计：**总占格 72，总价值 401,395**
生成脚本：`tools\build_item_table.py`

> ⚠️ `Quality.WEIGHT`（Waste=1 … Mythic=64）**不是概率**，是稀有度权重。
> 真实掉落率在 `Config.Quality.DROP_TABLE[roomTier]`：Tier1 = Waste 40 / Common 35 / Uncommon 20 / Rare 5。

### 4.2 3D 模型（需求 ②主体）

**两套资产，各 30 件，已导入 Studio**

| 目录 | 内容 | 导入到 |
|---|---|---|
| `D:\AI\AIGen\BidBloxAssets\models\` | 30 个 `<id>.fbx` 正式版 | `ReplicatedStorage.BidBlox.ItemModels` |
| `D:\AI\AIGen\BidBloxAssets\models_worn\` | 30 个 `<id>__worn.fbx` 破损版 | 同上，同名并列 |

- 面数分档：Waste/Common 400–1800、Uncommon/Rare 900–2600、Epic 2000–4600、Legendary 4000–6000、Mythic 8000–12000
- 破损版面数全部在正式版 **±15%** 内，且各自贴住品质区间
- 导出契约：`Blender(x,y,z) → FBX(x,z,−y)`，Y 向上、正面 −Z、底面 y=0、`UpAxis=1`
- 预览图：`preview\model_<id>.png`、`preview\model_<id>__worn.png`（各 512²）
- 总览图：`preview\models_v2_sheet.png`（30 正式）、`preview\worn_30_sheet.png`（30 破损）
- 逐件检查图：`preview\inspect_page1.png` / `inspect_page2.png`

生产记录：`BidBlox-模型返工进度.md`（10 批，含每件面数与手法）

### 4.3 导入后处理（User 要求）

| 事项 | 结果 |
|---|---|
| 去重 | 每个正式版你导了 2 份（`wooden_crate` 3 份）→ **kept=60 removed=31** |
| 归档 | 全部挂 `ReplicatedStorage.BidBlox.ItemModels`，`Workspace` 里物品模型剩 **0** |
| 上色 | **1962 个零件全部上色**，默认灰零件剩 0 |

**FBX 导入后材质全丢**（所有 MeshPart 都是 `(163,162,165)` + Plastic，无贴图、无 SurfaceAppearance），
但**零件名完整保留**，所以按名字精确回填。

颜色总表：`D:\AI\AIGen\BidBloxAssets\model_colors.json`（249 KB / 60 模型 / 1962 零件 / 316 色）

```json
{ "<id 或 id__worn>": { "<零件名>": { "rgb":[r,g,b], "alpha":0.0, "kind":"metal" } } }
```

材质映射：`metal→Metal`、`glass→Ice`、`gem→Glass`、`emissive→Neon`、`wood→Wood`、`cloth/leather→Fabric`、`stone→Slate`、`other→SmoothPlastic`

> 玻璃件为什么是 `Ice` 不是 `Glass`：Roblox 的 Glass 在 ViewportFrame 里发白发雾，Ice 更通透。

### 4.4 3D 详情视口（需求 ②后半）

新建 `ReplicatedStorage.BidBlox.UI.ItemViewport`（6237 B）

- `mount(parent, options)` → `{frame, world, camera, layer, yaw, pitch, zoom, height}`
- `options = { frame, startAngle, startPitch, autospin }`
- `:showModel(modelId)` / `:clear()` / `:destroy()`
- 拖拽 + 滚轮走 `InputLayer`（透明 `TextButton`）——**`ViewportFrame` 不接收鼠标事件**
- 相机距离按视口宽高比自适应：`radius = max(fitV, fitH) * 1.18 * zoom`

`Config.Items = { MODELS_FOLDER = "ItemModels", BROKEN_THRESHOLD = 30 }`

`UIBuilder.createItemPopup` 增强（3208 行）：
- 预览框内新增 `PopupViewport`（ViewportFrame）
- `popup.show()` 自动选模型：`baseId = item.model or item.itemId or item.id`；
  `integrity < 30` → `baseId .. "__worn"`，失败回退正式版，再失败保留 2D 图
- **页面控制器一行没改**，`HaulPage` / `InventoryPage` 打开详情自动就是 3D

已验证：Edit 模式破损王冠、Play 模式破损水晶球，均正常渲染 + 信息面板 + 按钮。

### 4.5 商店连升（需求 ①）

- `Bootstrap.BuyUpgrade` 支持 `payload.count`，逐级 `costForLevel(level)` → `spendCoins` → `upgradeSlots`，失败退款并 break
- 只调一次 `GameManager.scheduleSave(player, "Upgrade")`（不是每级一存）
- `GameClient` 按 `payload.count` 叠 `CoinEarn`（`pitch = 0.94 + step*0.09`），满 5 级补 `LevelUp`
- 实测：Level 8 → 13，金币 10,000,000 → 3,209,832，toast `Upgraded! +25 space`

---

## 5. 代码地图（本轮动过的）

```
ReplicatedStorage.BidBlox
├── Config                      ← 新增 Config.Items；Config.Persistence.SAVE_COALESCE=2；
│                                   Config.Inventory.SELL_BATCH_MAX=50 / UPGRADE_BULK_MAX=5；
│                                   Config.Warehouse / Config.Scenes
├── ItemModels (Folder)         ← 60 个 Model：30 正式 + 30 __worn，1962 个 MeshPart 已上色
├── UI
│   ├── ItemViewport            ← 【新建，6237 B】3D 展示组件
│   ├── UIBuilder               ← 3208 行；createItemPopup 加 PopupViewport / showModel / clearModel
│   ├── WarehouseGrid           ← 仓库格子（setData 签名去重）
│   ├── CharacterViewport       ← 角色视口（只锚根件）
│   └── Pages/（10 个控制器）    ← InventoryPage 412 行（详情弹窗 / 批量售卖 / 一键售卖面板）
├── Util/Loc                    ← 新增 INV_TAP_FOR_DETAILS / INV_BULK_SELL / INV_BULK_TITLE …
└── Util/SoundManager           ← play(name, vol, pitch) / playLayered

ServerScriptService.BidBlox
├── Bootstrap                   ← SellItems / BuyUpgrade(count) / BindToClose(flushAll)
├── Core/GameManager            ← scheduleSave / flushSave / flushAll + 串行存档队列
├── Core/InventoryService       ← sellItems(批量) / afterChange 改 scheduleSave
└── Core/Persistence            ← MIN_SAVE_INTERVAL=5，UpdateAsync + 会话锁
```

远程事件（客户端→服务端）：`JoinRoom / LeaveRoom / SelectLot / SubmitBid / CommitHaul / SellItem / SellItems / BuyUpgrade / UpdateSettings / RedeemCode / ViewSelf`，另有 RemoteFunction `RequestSnapshot`

---

## 6. 待办

### P0 · 明天第一件事

- [ ] **用户：Studio `Ctrl+S` 保存**
- [ ] 跑一局真实流程验收：
      进房 → 出价 → 拍下 → 清点页点格子（3D 详情 + 破损切换）→ 确认入库 →
      物品栏点物品（3D 详情）→ 全选 → 一键售卖 → 二次确认 → 卖完
- [ ] 验收后清点 `ItemModels` 有无孤儿模型（无引用）

### P1 · 静态图渲染（需求 ②前半，未开工）

用 30 个正式版 + 30 个破损版模型，在 Blender 里用**统一机位、统一光照**渲染成 2D 图标，
替换 `ConfigAssets.ITEMS` 里现有的 Pillow 图。

- 输出建议：`D:\AI\AIGen\BidBloxAssets\items3d\<id>.png` 与 `<id>__worn.png`，512²（透明底或统一深底）
- 破损版图标要跟着 `integrity < 30` 切换（卡片 / 仓库格子 / 详情页三处）
- 替换点：`ConfigAssets.itemImage(id)` 增加 `__worn` 后缀支持
- 注意：`ImageLabel` 走 rbxassetid，需要重新上传一轮（本地 HTTP job + `upload_image`）

### P2 · 全站 3D 版式（需求 ②尾，未开工）

- 现在只有详情弹窗是 3D；菜单 / 房间列表 / 物品栏卡片 / 仓库格子仍是 2D 图
- 按 Q5：**全站 3D 观感，只有详情页可交互** —— 卡片用 P1 渲染出的静态图即可，
  不要求每张卡都挂实时 ViewportFrame（会拖垮性能）
- 若某页确实要实时 3D，先评估同屏 ViewportFrame 数量（建议 ≤ 6）

### P3 · 收尾

- [ ] 清掉 `Workspace.IconTestModels`（早期 AI mesh 测试残留）
- [ ] `rbxasset://sounds/pop_mid.wav: Temp read failed` 仍存在（CoinEarn 指向缺失文件）
- [ ] DataStore 往返验证（需 Studio API Services 开关）

---

## 7. 本轮新增踩坑（重要，别再踩）

1. **`require` 缓存**：改了 ModuleScript 的 `Source` 后，同一 DataModel 里 `require` 仍返回旧表。
   必须 `Destroy` 并**重建该 ModuleScript**；若别的模块 `require` 过它，那个模块也要重建。
   本轮就因此出现「相机距离公式明明改了，`dist` 还是 1.93」。
2. **`PivotTo` 不动 Anchored 部件**：全锚定模型 `PivotTo` 无效（bbox 仍在原坐标），
   要逐件 `d.CFrame = d.CFrame + offset`。
3. **FBX 导入丢材质**：颜色必须另存表（`model_colors.json`）+ 按零件名回填；
   零件名是 FBX 里唯一可靠的标识。
4. **`HttpService` 只能服务端用**：客户端 datamodel 调 `GetAsync` 报
   `Http requests can only be executed by game server`；且要在 Experience Settings 勾 Allow HTTP Requests。
5. **本地静态服务要用后台 job 起**：`Start-Process` 起的进程会随 pwsh 调用结束被杀（ConnectFail）。
   当前用 `python -m http.server 8124 --bind 127.0.0.1 --directory "D:\AI\AIGen\BidBloxAssets"`。
6. **写 `D:\AI\AIGen` 需要 `danger-full-access`**：普通 pwsh 报 `Access to the path ... is denied`；
   Blender 进程自己写不受限。
7. **`/act` 的代码不在 `__main__` 命名空间**：脚本末尾 `if __name__ == "__main__":` 不会执行，
   必须改成函数并直接调用。
8. **`bb_lib` 的坑**：`bump` 是 `(scale, strength[, detail])` 元组不是字符串；`tor()` 没有 `scale` 参数；
   `L._MATS` 跨 `/act` 持久（脚本开头必须 `flush_mats(prefix)`）；`L.lathe` 末点 r 仍大时会封平盖；
   `bb_kit.surf(thick>0)` 在近平开放曲面上会炸出乱顶点（薄片用 `thick=0`）；
   `sag` 的 amount 就是最大位移（误传 1.0 会把整片几何甩飞）。
9. **Blender 5.2 没有 SPHERE 灯**（只有 POINT/SUN/SPOT/AREA）；
   `bpy.data.objects.get(...)` 拿不到已删对象会报 `StructRNA of type Object has been removed`。
10. **`screen_capture` 会返回上一帧缓存**（同一 sha256 重复）：判断状态要以 `execute_luau` 读属性为准。

---

## 8. 素材与工具索引

```
D:\AI\AIGen\BidBloxAssets\
├── models\              30 个 <id>.fbx              正式版
├── models_worn\         30 个 <id>__worn.fbx        破损版
├── model_colors.json    60 模型 / 1962 零件颜色表
├── BidBlox-物品总表.xlsx
├── manifest.json        54 张 Pillow 图的 rbxassetid
├── items\ menu\ quality\ nine-slice\   Pillow 图（P1 会被 3D 渲染图替换）
├── preview\             所有预览图 / 总览图 / 检查图
└── sfx\                 AI-AUDIO-PROMPTS.md（14 必做 + 8 可选音效提示词）

D:\AI\Workspace\Testing Area\tools\
├── bb_lib.py            建模底层（mat/metal/glass/bx/cyl/sph/tor/lathe/loft/grid/dent/make_item）
├── bb_kit.py            通用件（wood3/surf/sq_ring/jag/break_end/splinters/stud/band_ring/arc_tube/flush_mats）
├── bb_fix1..8.py        26 件返工
├── bb_fix9.py           第 9 批 5 件
├── bb_worn.py           破损版生成器（build_norm + 破损算子 + finish）
├── worn_1..7.py         破损版各批
├── sample_fix.py        4 件样板
├── build_item_table.py  Excel 总表
└── inspect_pages.py     逐件检查图
```

Blender 通道（工具列表里没有 `blender_*` 时走 HTTP）：
- exe：`D:\Blender\blender-5.2.3-candidate+...\blender.exe`
- `GET /doctor` → `kind=ok` 才算通
- `POST /lease {holder:"dsh-main"}` 拿写租约
- `POST /act {code, timeoutMs, holder}` 执行 Python
- 后端 `127.0.0.1:9877`，addon socket `127.0.0.1:9876`

---

## 9. 明天接手步骤

1. `list_roblox_studios` 拿 Studio 实例 id（每次会话都变）
2. 跑静态检查：
   ```
   Edit 模式：重复模块 0 / require 全通过 / Loc 无缺键 / 装箱校验 重叠=0 越界=0
   Play 模式：客户端真实错误数 = 0（过滤 CorePackages 与 UIBlox 噪音）
   ```
3. 确认 `ReplicatedStorage.BidBlox.ItemModels` 有 **60 个 Model**、1962 个 MeshPart，且都不是灰 `(163,162,165)`
4. 按 P0 → P1 → P2 顺序推进

**恢复用提示词**：
> 读 `BidBlox-第7轮进度与待办.md` 和 `AGENTS.md`，重新 `list_roblox_studios` 拿实例 id，
> 跑静态检查，然后从 P0 那局真实流程验收开始。

---

## 10. 历史文档

| 文件 | 内容 |
|---|---|
| `AGENTS.md` | 代理入口（约 60 行，Codex 自动读） |
| `BidBlox-CODEX-交接文档.md` | 13 节完整架构 / 领域规则 / 陷阱 / 验收 / 常量（最全，但早于第 6–7 轮） |
| `BidBlox-第6轮任务书-V2.md` | 第 6 轮 18 项决策（售卖 / 动效 / 拍成页 / 角色 / 商店标签页） |
| `BidBlox-第7轮任务书-V2.md` | 第 7 轮 10 项决策 + 6 条补充 |
| `BidBlox-模型返工进度.md` | 模型 10 批返工记录，每件面数与手法 |
| `BidBlox-模型批量生产报告.md` | 第一版 30 件（已被返工取代，留作对照） |
| `BidBlox-第7轮进度与待办-2026-10-20.md` | 本文件上一版（重启前存档） |
| `BidBlox-优化交接文档-2026-10.md` | 早期优化轮次 |
