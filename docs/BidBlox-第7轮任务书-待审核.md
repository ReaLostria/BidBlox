# Bid Blox 第 7 轮任务书（待审核）

版本：v0.0.1 Beta ｜ 日期：2026-10-20 ｜ 状态：**等用户确认后开工**

---

## 0. 本轮三条需求（原文摘录）

1. 商城升级物品栏容量慢（升级一次就保存一次），像物品栏售卖那样合并写库。
2. 把所有拍卖物品重构成 Roblox 3D 物品（模型我自己建）；物品图案分**静态图**与**动态图**：平时显示静态图，详情页显示动态图（类似角色模型：自动/拖动旋转）。
3. 统计所有拍卖物品的品质、基础价值等，输出 Excel，方便后续加新物品。

---

## 1. 现状事实（本会话实测，不是引用文档）

| 项 | 实测值 |
|---|---|
| 物品总数 | **30**（`ReplicatedStorage.BidBlox.Modules.Item.Catalog`） |
| 物品字段 | `id / name / quality / capacity / basePrice / description / image` |
| 品质档位 | 7 档：Waste / Common / Uncommon / Rare / Epic / Legendary / Mythic |
| 现有图标 | 30 张 2D PNG，已上传为 `rbxassetid://…`，写在 `ConfigAssets.ITEMS` |
| 3D 资产 | 项目内**只有 2 个角色模型**（BaconHair / Noob），**没有任何物品模型** |
| 升级写库 | `Bootstrap` 的 `BuyUpgrade` 里直接 `GameManager.saveProfile(player, "Upgrade")`（同步写 DataStore） |
| 售卖写库 | 已改为 `GameManager.scheduleSave`（2 秒合并窗口 + 单协程串行队列） |
| 视口渲染 | `UI/CharacterViewport` 已能挂 R6 角色进 ViewportFrame，并已验证「只锚根部件，四肢由 Motor6D 驱动」 |
| 视口光照 | ViewportFrame **不渲染 PointLight/SpotLight/SurfaceLight**，只有 Ambient/LightColor/LightDirection |

---

## 2. 任务包拆分

### T1 · 商店升级合并写库（最小改动，可独立验收）

**目标**：连续升级不再每次都打 DataStore，改走与售卖一致的合并调度。

**改动点**

| 文件 | 改动 |
|---|---|
| `ServerScriptService.BidBlox.Bootstrap` | `BuyUpgrade` 里 `GameManager.saveProfile(player, "Upgrade")` → `GameManager.scheduleSave(player, "Upgrade")` |
| `GameManager` | 无需改（`scheduleSave` 已存在：置 dirty + 2 秒合并 + 串行写） |

**验收**

- 连点升级 8 次，Console 只出现 **1～2 条** `profile saved (Upgrade)`（改前是 8 条）
- 停止 Play 再进入，`slots` 与升级次数一致（不丢档）
- 升级后立即退出游戏，仍能落库（`flushSave` 在 `onPlayerRemoving` 走）

---

### T2 · 物品 3D 化（工作量最大，分 3 小步）

#### T2-a 3D 模型库

- 新建 `ReplicatedStorage.BidBlox.ItemModels`（Folder）
- 每个物品一个 `Model`，名 = item id（如 `ruby_necklace`），`PrimaryPart` 必填
- 模型规范：低多边形、纯基础件（Part/Wedge/Cylinder/Sphere/Ball/MeshPart 可选）、统一朝向（**正面朝 -Z**）、底面在 `y=0`、包围盒归一化到 1 stud 内接
- 30 件按品类分族建模：瓶/刀/盾/布/卷轴/宝石/表/罗盘/灯/杯/罐/勺/箱/椅/靴/冠/锤/羽毛/火/书

#### T2-b 静态图（列表/格子用）

三选一（**见 Q1**）：

| 方案 | 说明 | 代价 |
|---|---|---|
| A | 沿用现有 30 张 2D PNG | 零成本，但和 3D 模型观感可能有出入 |
| B | 把 3D 模型在 Studio 里摆好正面，逐件截图 → 上传为静态图 | 观感统一，30 次截图+上传，成本中等 |
| C | 静态图也用 ViewportFrame（不旋转） | 完全统一，但每个格子一个视口，**性能风险大**（一屏几十个视口） |

> 我的建议：**B**。一次做，永久统一；格子仍用 ImageLabel，性能不变。

#### T2-c 详情页动态图

- 新模块 `ReplicatedStorage.BidBlox.UI.ItemViewport`
- 与 `CharacterViewport` 同构，但：
  - **鼠标左键拖拽**：横向拖动改变水平角，纵向拖动改变俯仰角（夹在 -25°～+35°）
  - **滚轮**：拉近/推远（夹在 0.6×～1.6× 距离）
  - **空闲 3 秒后自动缓慢自转**（可关）
  - 松开鼠标后惯性衰减（可选，**见 Q4**）
- 挂载点：`UIBuilder.createItemPopup` 的 `PopupPreview` 区域（原本就预留了 3D 展示位）
- 打开详情页时才克隆模型（同一时刻最多 1 个视口），关掉即销毁

**验收**

- 30 件物品详情页都能正确显示 3D 模型，可拖拽旋转、滚轮缩放
- 格子/列表仍是静态图，滚动不卡顿
- 关掉弹窗后 `ViewportFrame.WorldModel` 被销毁（无内存泄漏）

---

### T3 · 物品数据表（Excel）

**产出**：`D:\AI\AIGen\BidBloxAssets\BidBlox-物品总表.xlsx`

| 工作表 | 内容 |
|---|---|
| `Items` | 30 行，列见 Q7；含派生列（价值区间、格数、每格价值） |
| `Quality` | 7 档品质：色值、亮度、掉落权重、出现档位、图标 assetId |
| `AddNewItem` | 空白模板 + 填写说明（新增物品只填这几列） |
| `Notes` | 命名规范、格数规则（w×h=capacity）、描述文案风格 |

**同步产出**：`items.json`（与表同源的机器可读版本），我后续据此在 Studio 里批量写入 `Item.Catalog` + `ConfigAssets.ITEMS`。

---

## 3. 问题清单（**请逐条回答**，可直接回编号）

### Q1 静态图来源
- **A** 沿用现有 30 张 2D PNG（最省）
- **B** 用 3D 模型重新截图生成（观感统一，推荐）
- **C** 静态图也用 ViewportFrame 实时渲染（不推荐：性能）

### Q2 3D 模型怎么建
- **A** 纯基础件程序化拼装（Part/楔形/圆柱/球），可控、稳定、低多边形
- **B** AI 生成 mesh（`generate_mesh`）——之前试过两次，形状和贴图都不理想
- **C** 混合：常规物品用 A，少数"招牌物品"用 B 精修
- 追加：**是否要求贴图**（纯色 vs 简单程序纹理 vs 上传 UV 贴图）

### Q3 精细度与件数上限
- 每件物品允许多少零件？（建议 **≤ 12 个 Part**，30 件共 ~300 零件）
- 是否需要"破损版/完整版"两套外观（对应 integrity 高低）？

### Q4 详情页交互细节
- 拖拽旋转 + 滚轮缩放 + 空闲自动转，这三项是否都要？
- 要不要**惯性**（松手后继续转一点再停）？
- 要不要"双击复位到正面"？
- 自动转的转速与延迟：建议 0.35 rad/s、空闲 3 秒后开始

### Q5 3D 模型用在哪些地方
- 仅详情页（推荐）
- 详情页 + 结算页
- 详情页 + 仓库格子（格子内也换 3D —— 性能与实现成本都会上去）

### Q6 没有 3D 模型的物品怎么办
- 回退到现有 2D 图（推荐，保证以后加新物品不阻塞）
- 显示占位问号并报错

### Q7 Excel 需要哪些列
建议列：`id / 名称 / 品质 / 占格数(w×h) / 基础价值 / 完整度100%价值 / 描述 / 静态图 assetId / 3D 模型名 / 所属档位 / 备注`
- 是否还要：掉落权重、每格价值、是否可堆叠、稀有度色值？（可加，告诉我）
- 是否需要**中文列名**，还是英文保持与代码一致？（建议英文，避免导入时映射出错）

### Q8 数值是否要一起调整
3D 化只改表现层，`basePrice / capacity / quality` 一律不动 —— 确认？

### Q9 商店升级体验
- 合并写库后，是否需要"**连升 5 级**"一键按钮？
- 升级按钮点击后是否要有更明显的即时反馈（当前只有 toast）？

### Q10 交付节奏
- **每批停下验收**（T1 → 停下来给你测 → T2 → 再停 → T3）
- 还是**一次做完再一起验收**（耗时更长，中途不可见）
- 我建议：T1 单独停一次（10 分钟内有结论），T2 分「模型库」「详情页」两次停，T3 最后一次性给文件

---

## 4. 执行批次（按你的回答可能微调）

| 批 | 内容 | 预估 | 验收方式 |
|---|---|---|---|
| 1 | T1 升级合并写库 | 小 | 连升 8 次看写库条数 |
| 2 | T3 物品总表（先出数据，因为它也是 T2 的施工清单） | 中 | 打开 xlsx 核对 30 行 |
| 3 | T2-a 3D 模型库（30 件） | 大 | Studio 里逐个看模型 |
| 4 | T2-b 静态图（若选 B） | 中 | 对比新旧图标 |
| 5 | T2-c 详情页动态图 | 中 | 拖拽/缩放/自动转 |
| 6 | 全量回归（10 个页面 + 一局完整拍卖 + 存档往返） | 小 | 截图 + Console 0 错误 |

---

## 5. 风险与回滚

| 风险 | 应对 |
|---|---|
| 30 个 3D 模型拖慢加载 | 模型放 `ReplicatedStorage` 但不预载；详情页打开时才克隆 |
| ViewportFrame 在移动端性能 | 详情页仅 1 个视口；关闭即销毁；提供 `Config.UI.ITEM_VIEWPORT_ENABLED` 开关 |
| 静态图与 3D 观感不一致 | 若选 Q1=B，静态图直接由 3D 模型生成，天然一致 |
| 存档写库改动引入丢档 | T1 只改一处调用；回滚 = 把 `scheduleSave` 换回 `saveProfile` |
| Excel 与代码不同步 | `items.json` 与 xlsx 同源生成，导入脚本读 json |

---

## 6. 开工前需要你做的事

1. 回答 Q1–Q10
2. Studio 里 `Ctrl+S` 保存一次（上一轮有未保存改动被重启回滚的先例）

---

## 7. 我的默认建议（若你不指定，我按这套做）

- Q1 = **B**（3D 截图做静态图）
- Q2 = **A** 为主 + 少量 C（招牌物品精修），**纯色材质 + 少量程序纹理，不上 UV 贴图**
- Q3 = ≤12 Part / 件，不做破损版
- Q4 = 拖拽 + 滚轮 + 空闲自动转 + 双击复位；惯性做轻量
- Q5 = 仅详情页
- Q6 = 回退 2D 图
- Q7 = 英文列 + 上方 11 列 + 每格价值
- Q8 = 数值不动
- Q9 = 先不加连升按钮，只优化写库
- Q10 = T1 单独停一次，其余按批次表
