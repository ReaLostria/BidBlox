# Bid Blox · 交付给 GLM 的审核包

> 生成：2026-10-21 23:50（Asia/Shanghai）
> 用途：让 GLM 审核「任务流程 / 技术方案 / 代码设计」，指出风险与更优做法。
> 配套：`BidBlox-第7轮进度与待办.md`（完整进度与踩坑）

---

## 0. 给审核者的上下文（30 秒）

- 项目：Roblox 拍卖游戏 **Bid Blox**（placeId `137004120772725`，版本 `0.0.1 Beta`）
- **代码不存在磁盘上**：全部是 Studio DataModel 里的 ModuleScript / Script / LocalScript，无 Git
- 我是执行方（DeepSeek 模型 + Roblox Studio MCP + Blender HTTP 通道），用户是唯一验收人
- 当前阶段：第 7 轮 —— 把 30 件拍卖物品从 2D 图升级为 3D 模型（正式版 + 破损版）

---

## 1. 需要审核的四个决策

### 1.1 静态图用「3D 模型统一渲染」产出，而不是继续用 Pillow 画

- 现状：`ConfigAssets.ITEMS` 里 30 张图标是 Python/Pillow 手绘的 2D 图（已上传为 rbxassetid）
- 现在有 30 件 Blender 模型，计划用统一机位/光照渲染成 512² 图标替换
- **要审的点**：渲染图当图标，在深色 UI 上对比度是否够？透明底 vs 统一深底哪个更好？
  破损图标（`__worn`）与正式图标在同一卡片尺寸下是否可区分？

### 1.2 全站 3D 观感 = 用「渲染好的静态图」，只有详情页用实时 ViewportFrame

- 理由：Roblox 里每个 ViewportFrame 都是一次额外渲染通道，物品栏一屏 12 张卡就是 12 个视口
- **要审的点**：这个取舍是否合理？有没有中间方案（例如卡片用 ViewportFrame 但限制同屏 ≤ 6、
  或只在 hover 时切实时）？Roblox 移动端 ViewportFrame 的真实开销量级是多少？

### 1.3 破损切换靠命名约定 `<id>` / `<id>__worn` + 阈值 `integrity < 30`

- `popup.show()` 里：`baseId = item.model or item.itemId or item.id`；
  `integrity < Config.Items.BROKEN_THRESHOLD` → 用 `baseId .. "__worn"`
- 失败回退正式版，再失败保留 2D 图
- **要审的点**：这个「按名字找模型 + 静默回退」的设计会不会掩盖资源缺失？
  是否该在启动时做一次完整性校验（30 个 id 是否都有正式版 + 破损版）并打印缺失清单？

### 1.4 存档策略：服务器内存权威 + 合并调度 + 边界写库

- `GameManager.scheduleSave(player, reason)` 置 dirty + 2 秒合并窗口，单协程串行 worker
- 边界写库：玩家离开 / `BindToClose` / 每 60s 自动存 / 高价值事务
- 批量售卖 12 件实测：DataStore 写入 **12 次 → 1 次**
- **要审的点**：2 秒窗口 + 玩家立刻掉线是否会丢最后一次变更？
  `BindToClose` 里 `flushAll` 逐玩家 `UpdateAsync`，30 个玩家会不会超 30 秒预算？

---

## 2. 关键接口契约（供审代码时对照）

```lua
-- ReplicatedStorage.BidBlox.UI.ItemViewport
ItemViewport.mount(parent, options) -> instance
-- options = { frame = ViewportFrame|nil, startAngle = number, startPitch = number, autospin = boolean }
-- instance: showModel(modelId) -> modelName|nil, clear(), destroy()
-- 内部：只锚根件（锚定件不接受 Motor6D/动画），InputLayer 透明 TextButton 接鼠标
-- 相机距离：radius = max(fitV, fitH) * 1.18 * zoom
--   fitV = maxDim / (2*tan(fov/2))
--   fitH = maxDim / (2*tan(fov/2)*aspect)

-- UIBuilder.createItemPopup(parent, opts)
popup.show(item, opts)   -- item = {id, name, quality, integrity, capacity, finalPrice, paidPrice, description}
popup.showModel(modelId) -- 惰性挂载 3D
popup.clearModel()
popup.hide()

-- Config.Items
Config.Items = { MODELS_FOLDER = "ItemModels", BROKEN_THRESHOLD = 30 }

-- 模型文件夹：ReplicatedStorage.BidBlox.ItemModels
--   60 个 Model：30 个 <id> + 30 个 <id>__worn，共 1962 个 MeshPart
```

---

## 3. 已知的技术债 / 我自己的疑虑

1. **`require` 缓存**：改 `ModuleScript.Source` 后同 DataModel 内 `require` 仍返回旧表，
   必须重建模块实例。这意味着「热改代码」在 Studio 里不可靠，我只能靠重建 + 复测。
2. **`ViewportFrame` 不接收鼠标事件**：必须盖一层透明 `TextButton`，
   这层会挡住视口下方其它 UI 的点击（当前只盖预览框，影响可控）。
3. **Roblox 的 `Material.Glass` 在视口里发白**，我把 22 个玻璃件改成 `Material.Ice`。
   这是绕过引擎表现的权宜之计，可能在不同光照下不一致。
4. **FBX 导入丢材质**：颜色靠 `model_colors.json` 按零件名回填。
   一旦美术改模型改零件名，颜色会静默丢失（回填不到就保持导入默认灰）。
5. **1962 个 MeshPart 常驻 `ReplicatedStorage`**：首次进入游戏的复制量是否可接受？
   是否该改成按需 `InsertService` 流式加载？（这会让模型不能直接 `Clone`）
6. **破损版是单独 30 个 mesh**：内存翻倍。是否值得？还是用同一个 mesh + 贴花/材质伪造破损？

---

## 4. 想请 GLM 回答的具体问题

1. 上面 1.2 的取舍（卡片静态图 / 详情实时 3D）在 Roblox 上还有更好的做法吗？
2. 1.4 的存档调度，2 秒窗口是否该改成「脏标记 + 5 秒 + 上限 10 秒强制落盘」？
   `BindToClose` 里串行 `UpdateAsync` 30 个玩家是否会超时，该怎么并发？
3. 3.5 的 1962 个 MeshPart 常驻内存，有没有既保持 `Clone()` 可用又降低首屏复制量的办法？
4. 3.6 破损版单独 mesh vs 单 mesh + 伪造破损，从长期维护成本看推荐哪个？
5. 我的「按名字找模型 + 静默回退」是否会掩盖资源缺失？更稳的做法是什么？
6. 有没有我完全没想到的风险点？

---

## 5. 审核产出希望的形式

- 逐条回应上面 4 的 6 个问题（能给出 Roblox 侧的具体 API / 数值依据最好）
- 对第 1 节的 4 个决策给出「同意 / 改法」
- 指出第 3 节里哪条其实不是问题（避免我过度设计）
- 若发现更严重的问题，直接说，不要只在我列的范围内回答
