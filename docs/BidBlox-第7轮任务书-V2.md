# Bid Blox 第 7 轮任务书 V2（已确认版）

版本：v0.0.1 Beta ｜ 更新：2026-10-20 ｜ 状态：**Q1–Q10 已锁定，等 R1–R6 回答后开工**

---

## 1. 已锁定决策

| 编号 | 决策 |
|---|---|
| Q1 | 静态图由 **3D 模型渲染生成**（不再沿用旧 2D 图） |
| Q2 | 3D 模型用 **AI 生成 mesh**，**每件拍卖物品都有模型** |
| Q3 | **品质越高越精细**；**每件物品两套外观**（完好 / 破损） |
| Q4 | 详情页：拖拽旋转 + 滚轮缩放 + 空闲自动转，三项都要 |
| Q5 | **所有页面**都展示 3D 物品；**只有详情页**有动态交互，其余为静态图 |
| Q6 | 新增 **未知模型占位**（粉黑棋盘格，Minecraft missing-texture 风格），模型缺失时优先使用 |
| Q7 | Excel 用**英文列名**，末尾加 **Update Log** 页供后续填新物品 |
| Q8 | **数值完全不变**（basePrice / capacity / quality 一律不动） |
| Q9 | 商店加「连升 5 级」按钮 + 更好的反馈与音效 |
| Q10 | **每批停下验收** |

---

## 2. 性能策略（关键结论，先讲清）

需求 Q5 = 「所有页面都换成 3D」。若字面理解成"每个格子一个 ViewportFrame"，一屏会出现 **20～30 个视口**，移动端必然掉帧。

因此采用**「一次渲染、处处贴图」**：

```
3D 模型（ItemModels）
   │  离线渲染一次（Studio 内摆相机 + 截图）
   ├──→ 静态图 A（完好）  1024×1024 PNG → rbxassetid
   └──→ 静态图 B（破损）  1024×1024 PNG → rbxassetid
                              │
        ┌─────────────────────┴──────────────────────┐
        │  仓库格子 / 物品栏 / 清点页 / 结算页 / 商店  │  ImageLabel（零额外开销）
        └────────────────────────────────────────────┘
                              │
                        详情页弹窗 → 唯一的 ViewportFrame（拖拽/缩放/自转）
```

- 全站**只有详情页那 1 个视口**，打开时克隆、关闭即销毁
- 物品栏/格子的观感与 3D 模型完全一致（因为就是它渲染出来的）
- 若某物品模型暂缺 → 显示粉黑棋盘格静态图 + 占位模型

这同时满足 Q5「所有页面都是 3D 观感」和「不牺牲帧率」。

---

## 3. 3D 模型规范

| 项 | 规范 |
|---|---|
| 位置 | `ReplicatedStorage.BidBlox.ItemModels`（Folder） |
| 命名 | `Model` 名 = item id；破损版 = `id__worn`（如 `ruby_necklace__worn`） |
| 数量 | 30 件 × 2 套 = **60 个模型** |
| 朝向 | 正面朝 **-Z**，底面贴 **y = 0** |
| 尺寸 | 建模时按真实比例，渲染前统一归一化到包围盒最长边 = 1（保证格子内大小一致） |
| 材质 | 以纯色 + 少量程序纹理为主；AI mesh 自带贴图可用 |
| 精细度分档 | Mythic/Legendary：高面数、多零件、带镶边；Epic/Rare：中等；Uncommon/Common/Waste：低面数剪影清晰 |
| 占位模型 | `ItemModels.__missing`（粉黑棋盘格立方体），模型缺失时使用 |

---

## 4. 任务包与批次

### 批 1 · T1 商店升级合并写库（先行，独立验收）

| 文件 | 改动 |
|---|---|
| `ServerScriptService.BidBlox.Bootstrap` | `BuyUpgrade` 的 `GameManager.saveProfile(player,"Upgrade")` → `GameManager.scheduleSave(player,"Upgrade")` |

**验收**：连点升级 8 次 → Console `profile saved (Upgrade)` 由 8 条降为 1～2 条；重启后 `slots` 正确。

---

### 批 2 · T3 物品总表 Excel

产出 `D:\AI\AIGen\BidBloxAssets\BidBlox-物品总表.xlsx`：

| 工作表 | 内容 |
|---|---|
| `Items` | 30 行：`id / name / quality / cells (w×h) / capacity / base_price / value_at_100 / value_per_cell / description / static_icon_id / static_icon_worn_id / model_name / model_worn_name / tier_availability / notes` |
| `Quality` | 7 档：颜色 hex、亮度、掉落权重、所属档位、图标 assetId |
| `Update Log` | **空表 + 表头**（日期 / 动作 / id / 字段 / 旧值 / 新值 / 备注），你填我读 |
| `AddNewItem` | 一行示例 + 填写规则（格数必须 w×h=capacity） |
| `Notes` | 命名规范、描述文案风格、渲染参数记录 |

同步产出 `items.json`（机器可读，我据此批量写入 `Item.Catalog` 与 `ConfigAssets`）。

---

### 批 3 · T2-a 3D 模型库（60 个）

1. 先用 AI mesh 生成 **10 件代表物品**，给你看一版模型对照图，确认风格后再批量
2. 批量生成剩余 20 件 + 全部破损版
3. 归一化尺寸/朝向，统一放入 `ItemModels`
4. 缺失模型一律指向 `__missing`

**验收**：Studio 里逐个看模型 + 一张 60 模型对照图。

---

### 批 4 · T2-b 静态图渲染

- 每件模型摆固定相机（正面 -Z，俯角 12°），Studio 内截图 → 裁剪 → 上传
- 尺寸 1024×1024，透明背景（PNG alpha）
- 产出写回 `ConfigAssets.ITEMS[id].image` 与 `.imageWorn`

**验收**：物品栏/仓库格子/清点页/结算页全部换成新图，旧图保留在 `D:\AI\AIGen\BidBloxAssets\items-old\` 备查。

---

### 批 5 · T2-c 详情页动态图

新模块 `ReplicatedStorage.BidBlox.UI.ItemViewport`：

```lua
ItemViewport.mount(container, {
    itemId = "ruby_necklace",
    worn = false,          -- 破损版
    autoRotate = true,     -- 空闲 3 秒后自转
    zoom = 2.4,
})
-- 返回 { frame, model, destroy(), setWorn(bool), resetCamera() }
```

- 拖拽：`InputBegan/MouseMoved` → 水平角/俯仰角（俯仰夹 -25°～35°）
- 滚轮：距离 0.6×～1.6×
- 自转：0.35 rad/s，拖拽时暂停，松手 3 秒后恢复
- 双击：复位正面
- 接入 `UIBuilder.createItemPopup` 的 `PopupPreview` 区域（原 3D 展示位）

**验收**：拖拽/缩放/自转/复位全部可用；关闭弹窗后 `WorldModel` 销毁（无泄漏）。

---

### 批 6 · T2-d 全站接入 + 破损外观切换

- `WarehouseGrid`、`createItemCard`、`HaulPage` 列表、`ResultPage` 统一走「按 integrity 选完好/破损静态图」
- 阈值 `Config.Items.WORN_THRESHOLD = 50`（integrity < 50% 显示破损图）
- `Item.toClientSnapshot` 增加 `imageWorn`

---

### 批 7 · Q9 商店升级体验

- 新增 `BuyUpgradeMany`（一次买 5 级，价格按等比累加，不足则买能买的最大级数）
- 按钮反馈：金币数字滚动、按钮按下缩放、成功 toast
- 音效：复用现有 `Purchase` / `CoinEarn`；如需新音效我再给你一条 Studio AI 提示词
- 同样走 `scheduleSave`（整批只写一次库）

---

### 批 8 · 全量回归

10 个页面截图 + 完整一局 + 存档往返 + Console 0 错误 + 移动端分辨率检查。

---

## 5. 待确认（R1–R6）

见聊天正文。

---

## 6. 风险

| 风险 | 应对 |
|---|---|
| AI mesh 质量不稳定（历史上出现过"罐子状""压扁球"） | 批 3 先做 10 件给你验收风格；不达标就换提示词重生成，仍不行则退化为基础件拼装（保留 AI 生成的外观特征） |
| 60 个 mesh 增加包体与加载时间 | 模型放 ReplicatedStorage 不预载；静态图方案让运行时零额外开销 |
| 破损版工作量大 | 破损版可用"同一 mesh + 裂缝贴图/缺角零件"生成，不必重新生成 mesh |
| 静态图渲染需人工摆相机 | 我写一个批量脚本：遍历模型 → 自动摆位 → 截图 → 上传，你只需最后审图 |
| 存档写库回归 | 只改一处调用，回滚成本一行 |
