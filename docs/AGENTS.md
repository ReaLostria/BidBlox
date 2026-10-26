# AGENTS.md — Bid Blox

本文件给自动化编码代理（Codex / Claude Code 等）阅读。
**详细交接文档：`BidBlox-CODEX-交接文档.md`（同目录），开始工作前必须完整读一遍。**

**最新进度（第 7 轮）：`BidBlox-第7轮进度与待办.md`（同目录），先读这个再动手。**
更新时间 **2026-10-21 03:05**。其中包含：已完成项、待办 P0–P3、代码地图、10 条新增踩坑、接手步骤。

**当前三个关键事实：**
1. 30 件正式版 + 30 件破损版 3D 模型已导入 `ReplicatedStorage.BidBlox.ItemModels`，1962 个零件已按
   `model_colors.json` 上色（FBX 导入会丢材质，必须按零件名回填）。
2. `UI.ItemViewport`（3D 详情视口）已重建并接进 `createItemPopup`，`integrity < 30` 自动切 `__worn`。
3. **改动只在 Studio 内存里，随时可能因未保存而回滚 —— 每次都提醒用户 `Ctrl+S`。**

---

## 最重要的一件事（2026-10-22 起已变化）

**现在有源码文件，也有 Git 了。**

- 代码真源：`D:\AI\Workspace\Testing Area\src\`（镜像 Studio 树）
- 同步方式：**Rojo**（`rojo serve` + Studio 里 Plugins → Rojo → Connect）
- 版本控制：`git`，每批改动一次提交
- **不要直接在 Studio 里改代码** —— Rojo 会用磁盘版本覆盖回去（历史上「代码丢失」都是这个原因）
- 例外：模型、贴图、Part 这类实例只能存在于 Studio，改完必须 `Ctrl+S`

- Place：`Bid Blox`，placeId `137004120772725`
- 读写 Studio 仍走 **Roblox Studio MCP**（`execute_luau` / `screen_capture` 等）

## 开始工作前的三条命令

1. 读 `BidBlox-CODEX-交接文档.md` 第 3.4 节的检查脚本，在 Studio 里跑一遍，
   拿到真实的模块树 / Config / Remote 列表。
2. 跑第 9.1 节静态检查，确认基线是绿的：
   `重复模块 0 | require 44/44 | Loc 214 条 | 缺键 无`
3. 跑第 9.3 节端到端一局，确认当前行为符合预期。

## 绝对不能破坏的五条

1. **物品占格**：`w × h == capacity` 严格成立，物品不重叠不越界
2. **NPC 上限**：绝不超过 `basePrice * 1.15`
3. **房间生命周期**：已售出 → 销毁并补新房；无人出价 → 原地重开
4. **文案**：所有可见文字走 `Loc.get(key, args)`
5. **数值**：所有数值走 `Config.*`，不在别处硬编码

## 五个最常踩的坑

1. **重建 ModuleScript 必须先 `Destroy` 同名实例**，否则留下副本，
   `FindFirstChild` 随机返回，改了不生效。
2. **局部函数不提升**：先调用后定义 = 调用到 nil。
3. **`UITheme.Colors` 里没有 `Common`/`Rare` 等品质色键**，用 `Quality.color(name)`。
   写 `C.Common` 得到 nil，赋值时抛错并中断渲染。
4. **源码是 CRLF 且有大量双空行**：多行 `gsub` 用 `\n` 匹配不到；
   报错行号约为真实行号 2 倍 —— **按函数名搜索，不要按行号**。
5. **九宫格素材中间区必须是纯色**，否则 `ScaleType.Slice` 拉伸后会出现宽亮带。

## 改动后必须验证

```
Edit 模式：重复模块 0 / require 全通过 / Loc 无缺键 / 装箱校验 重叠=0 越界=0
Play 模式：客户端真实错误数 = 0（过滤 CorePackages 与 UIBlox 噪音）
端到端：  跑完整一局并截图
存档：    停止 Play → 重启 → coins/xp/件数 完全一致
```

## 大改之前

代码有 `git` 兜底；但**模型/贴图没有**，大改模型前仍建议
`Studio → File → Save to File As` 导出 `.rbxlx` 备份。

## 优先级

见交接文档第 8 节。建议顺序：P0 数据迁移 → P1 音效接线 → 其余。

---

## 当前进度（2026-10-23）

**最新一轮的记录在：** [BidBlox-第8轮进度与待办.md](BidBlox-第8轮进度与待办.md)
接手先读它第 0 节（开工前必做）与第 6 节（待办）。

- 工作方式已改为**磁盘 src/ 为真源 + Rojo 同步进 Studio + git 管版本**
  → 不要直接在 Studio 里改代码，会被 Rojo 覆盖回滚
- 语法检查：`py -3 tools/lua_syntax_check.py <文件>`（本机 `python` 是 Store 存根）
- 物品图标为 3D 渲染图（60 张，ConfigAssets.ITEMS），破损版走 `<id>__worn`（integrity < 30）
- 8 个拍卖 NPC 在 `ReplicatedStorage.BidBlox.Characters/npc_*`，动作走 `UI/NpcAnimator`

