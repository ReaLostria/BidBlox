# Bid Blox 第 8 轮进度与待办

> 更新时间：**2026-10-23 00:20**
> 版本：`0.0.1 Beta`　Place：`Bid Blox`（placeId `137004120772725`）
> 本轮范围：第 8 轮 8 个批次 + 全量审计 + 用户追加的 4 项修改

---

## 0. 明天开工前必做

1. **Studio 里按 `Ctrl+S`** —— 8 个拍卖 NPC 模型只存在 Studio 内存里，没保存就回滚成旧造型
2. 开 Studio → 打开 place → 确认 **Rojo 已 Connect**（Plugins 页签 → Rojo）：
   - 连上 = 磁盘 `src/` 是真源，代码改动以 `git` 为准
   - 没连 = Studio 里的代码停留在上次同步状态，**我改磁盘不会生效**
3. 让我跑一次「整局 Play 验证」（清单在第 6 节末尾），这次不中途插队

---

## 1. 本轮完成（提交记录，均由 git 可回溯）

| 提交 | 内容 |
|---|---|
| `07d9972` | 审计第一批 10 条（存档会话锁、离开存档、pending 过期、视口泄漏、页面卡死、售卖事件、兑换码 pairs、listed 复位、房间误报、兑换按钮） |
| `57119bc` | 审计第二批 4 条（格子尺寸自适应、清点/出售失败回执、出价冷却回执、补 Toast 文案） |
| `627e35b` | **扣款时序**：中标只校验不扣钱，清点确认时才 `spendCoins`，钱货同一次写盘 |
| `b570b1c` | **批 3 物品栏格子化**：5 列格子 + 排序面板（品质/价值/完整度/占格）+ 锁定 + 批量售卖跳过锁定 + 一批审计修复 |
| `5c83e54` | 格子高度上限 196px（一屏 3 行）+ 剪影节点守卫 |
| `d36221a` | `paper_scroll` 重做后的新图标（2166 tris）+ 配色补丁合并 |
| `bfc3736` | **批 4+5+6+7**：清点页盲盒 / 角色拥有制 / Doge·Guest·Builder 三角色+各自动作 / NPC 出价拟人化 |
| `de1efff` | **批 8**：8 个拍卖 NPC 模型 + `NpcAnimator` + 拍卖页小视口随机显示 |
| `9264d9d` | 图标后面灰圆环/灰菱形修复 |
| `5523ec8` | 加价动作每次重播 + NPC 只举手一次 + 进房重置动作状态 |
| `9d27f7c` | 商店角色页改卡片 + 点击详情弹窗 |
| `cbed6e8` | NPC 外观 v2（分层服装、独立五官、悬空件归零） |

---

## 2. 8 个批次的最终状态

| 批 | 内容 | 状态 |
|---|---|---|
| 1 | 房间卡去起拍价/格数、顶部细条提示、详情锁列表滚动 | ✅ |
| 2 | 60 张 3D 渲染图标（正式 30 + 破损 30）+ 全站接入 | ✅ |
| 3 | 物品栏 5 列格子 + 排序（持久化）+ 锁定 | ✅ |
| 4 | 清点页盲盒（先 `?`，点一下揭开，REVEAL ALL） | ✅ |
| 5 | 角色拥有制（角色页只显示已拥有；商店列出全部，未拥有 COMING SOON） | ✅ |
| 6 | Doge / Guest / Builder 三角色 + 各自拍卖动作 | ✅ 代码完成，**未进 Play 验证** |
| 7 | NPC 出价拟人化（思考/加价幅度/犹豫/三性格，硬顶 1.15 已用 30 万组蒙特卡洛证明） | ✅ |
| 8 | 8 个纯 Part 拍卖 NPC + idle/auction + 拍卖页随机抽取 | ✅ 模型 + 代码完成，**视口实机效果未肉眼验证** |

---

## 3. 数据与资产现状

### 图标
- 管线：`tools/render_icons.py`（Blender Cycles 128spp + OIDN，512²，透明背景，四点光 150/34/95/16）
- 角度：每件渲 `{135,180,225}` 三方位，`tools/pick_and_sheet.py` 按 `0.28×edge + 0.24×sat + 0.48×cov` 自动选面
- 模型正面朝 Blender **+Y** ⇒ 相机 az180 是正面（Roblox 正面 −Z）
- 60 条 ID 在 `D:\AI\AIGen\BidBloxAssets\icons_v2.json`，已写入 `ConfigAssets.ITEMS`
- **破损切换**：`Modules/Item.lua` 的 `toClientSnapshot` 里 `integrity < 30` 走 `<id>__worn`

### 模型
| 目录 | 内容 | 状态 |
|---|---|---|
| `models\` | 30 个正式版 FBX | 已导入 `ItemModels` |
| `models_worn\` | 30 个破损版 FBX | 已导入 |
| `models_fix\` | 24 个加厚版（12 正式 + 12 破损） | 已导入并替换 |
| `models_fix2\` | `paper_scroll` + `__worn` | 已导入并替换 |

- 配色表 `D:\AI\AIGen\BidBloxAssets\model_colors.json`（1962 件零件 → sRGB + kind）
- 上色方式：Studio 里 `HttpService:GetAsync("http://127.0.0.1:8127/model_colors.json")` 后逐个零件设色
- **FBX 导入会丢材质**，只能靠配色表回填；木纹/纹理在游戏内本来就没有，图标平涂与之保持一致

### NPC
- 8 个模型在 `ReplicatedStorage.BidBlox.Characters/`：`npc_rich / npc_dealer / npc_granny / npc_nerd / npc_brawler / npc_butler / npc_kid / npc_ghost`
- 生成器 `tools/npc_models/NpcModels2.lua`（903 行，`M.buildAll()` / `M.build(id)` / `M.auditAll()`）
- 部件数 30–42、高度 5.04–5.77、6 个 Motor6D、`NpcRig=true`、每装饰件 `NpcOwner`
- 审计：`floaters=0 ownerErr=0 weldErr=0`

---

## 4. 关键架构事实（别忘）

### 工作方式
- **磁盘 `src/` 是真源**，Rojo 同步进 Studio。改代码一律改磁盘，`git` 管版本
- 语法检查：`py -3 tools/lua_syntax_check.py <文件>`（本机 `python` 是 Store 存根，必须 `py -3`）
- 导出全量源码：`tools/export_server.py`（8126 端口，POST `/write`）—— 注意它 **GET 只返回 "ok"**，别用它读文件
- 静态服务：8127 配色 JSON、8128 `src/`、8129 图标 PNG

### 存档策略
- **服务器内存权威**，只在边界写库：玩家离开 / `BindToClose` / 每 60s / 高价值事务
- `GameManager.scheduleSave` 2 秒合并窗口 + 串行 worker + 失败退避重试
- `Persistence` 的 `sessionId` 复用存档里的值（否则 5 分钟内重登会被判「被别的服务器锁住」）

### 经济不变式
- `finalPrice = basePrice × integrity / 100`
- NPC 硬顶 `floor(basePrice × 1.15)`，`NpcBidder` 双重夹取 + `AuctionRoom` 入口再拦一道
- 中标 **不立刻扣钱**，`commitHaul` 发货前才 `spendCoins`
- 一键售卖：`SellItems` 批量、上限 50、只写一次库

### 动画
- R6 关节 `C0` 旋转：**局部 X 轴、负角才是向外抬**（`−90` 侧平举、`−140` 手举过头）
- `KeyframeSequence` 的 Pose 名用**部件名**不是关节名；`RegisterKeyframeSequence` 可用但 `Animator:LoadAnimation` 播放无效 → 走程序化
- 视口动画：`CharacterViewport.mount(parent, {frame, model, action, rotate, spin, zoom})`，`zoom` 越大相机越远（反直觉）

---

## 5. 本轮踩过的坑（下次别再踩）

1. **Rojo 连上后，Studio 内存改动会被磁盘旧版本覆盖**。我两次「工程丢失」都是这个原因，不是代码没了
2. **`ConfigAssets` 的 ID 必须带 `rbxassetid://` 前缀**。我生成 Lua 时用 `.replace` 把前缀去掉，全站图标集体消失
3. **灰圆环/灰菱形的真因**是 `buildItemGlyph` 画的剪影节点，不是透明材质也不是 `ImageContent`。`Content.none` 赋值会被引擎忽略，只能换新 label
4. **`screen_capture` 会返回缓存帧**（同一 sha256 重复），判断状态必须读实例属性
5. **Play 截图与 Edit 模式互斥**：并行 subagent 在 Edit 模式跑 Luau 会把 Play 挤掉，看到空白画面时先查 `get_studio_state`
6. **`UIBuilder` 里有十几处 `local elements = {`**，改字符串必须带函数名做锚点，否则插进别的函数
7. **局部函数不提升**、**`UITheme.*` 不设 `parent`**、**`scrollList` 默认 anchor 居中**、**`TextScaled` 必须在其它文本属性之后赋值**
8. **加厚模型（Solidify）修的是「单面壳看起来空心」**，不是透明问题；`object_apply_modifiers` 不是合法 FBX 导出参数，要写 `use_mesh_modifiers=True`

---

## 6. 待办

### P0（明天第一件事）
- **整局 Play 验证**：大厅 → 进房 → 出价（看玩家与 NPC 动作）→ 清点盲盒（点开、REVEAL ALL）→ 确认入库（此时才扣钱）→ 物品栏（格子/排序/锁定/批量售卖跳过锁定）→ 商店角色卡片（点开详情/关闭）→ **停掉 Play 再进，验证存档与金币一致**

### P1（已知未验证 / 未完成）
| 项 | 说明 |
|---|---|
| 三套新角色动作 | Doge/Guest/Builder 的程序化动作只做了静态检查，未在 Play 观察。R6 无肘关节，"拍腿/扛工具"是上臂近似；`Neck` 转向可能变歪头 |
| 角色动作入口 | 三个新角色仍 `locked=true`，角色页只渲染已拥有角色 → 游戏内没有任何入口能看到它们的动作 |
| NPC 小视口 | 拍卖页 146×104 视口只做了对象/尺寸断言，没肉眼看过；8 视口同跑的实际帧率未测 |
| `BidFeed` | 服务端已在发（NPC 名字+性格+金额），客户端只存 8 条**没有 UI 消费** → 玩家看不到"谁在抬价" |
| 商店角色副标题 | `SHOP_TAB_CHARACTERS_DESC = "Premium characters, bought with Robux."` 与满屏 COMING SOON 冲突，建议改成 "Unlock with coins or Robux — coming soon." |
| 角色属性瓦片 | 显示的是玩家自己的 Level/Luck/Slots，因为 `Config.Characters` 里角色没有属性字段 |
| 详情弹窗拖拽旋转 | 未实现（`CharacterViewport` 没有拖拽 API，需另加输入处理） |
| 交易系统 | 审计第 12 条「`buyListing` 会给买家发新物品但不删卖家原物品、不给卖家打钱」未修，因 `MarketplaceService.ENABLED=false` 暂不可达 |

### P2（美术再推一版，按需）
- `npc_granny`：头巾/披肩是方块堆，围裙像白板
- `npc_dealer`：格子衫只有 4 条白线像木框；挎包压在肚子上
- `npc_butler`：燕尾下摆在背后，正面看不见
- `npc_ghost`：头顶 Neon 框比头大一圈（圆角 mesh 贴不上方框）
- 五官仍是小方块拼的（`|x| > 0.45` 会戳出 Head 圆角轮廓，硬限制）
- 四肢仍是标准方块，只靠配色区分

### P3（清理）
- 启动时 3 行 `ContentId: rbxassetid://203785492 failed ...` —— 该 ID 全树搜不到，来源未明，不影响运行
- `Config.Economy.NPC_RAISE_RATIO`、`Config.Npc.MIN/MAX_BID_INTERVAL`、`GIVE_UP_CHANCE` 已无引用（未删）
- `Loc` 里 `CHAR_PREVIEW_ONLY` / `CHAR_BUY_SOON` 已不再使用
- `CharacterViewport` 里 `procedureLose` 之外的旧动作分支可清理
- Studio 里 `HttpService.HttpEnabled` 被临时打开过（拉生成器源码用），如无必要可关

---

## 7. 文件地图

### 磁盘（`D:\AI\Workspace\Testing Area`）
```
src\                          镜像 Studio 树的源码（真源）
  ReplicatedStorage\BidBlox\
    Config.lua ConfigAssets.lua
    Util\  Loc Net UITheme Util SoundManager
    Modules\ PlayerData PlayerInventory PlayerState LevelManager Quality Item NpcBidder Bid PlayerCharacter Skill TestData
    UI\    UIBuilder UIManager CharacterViewport ItemViewport WarehouseGrid NpcAnimator Pages\*
    Characters\ BaconHair Noob Doge Guest Builder npc_*×8
    ItemModels\ 60 个物品模型
  ServerScriptService\BidBlox\ Bootstrap + Core\* + Security\*
  StarterPlayerScripts\BidBloxClient\
tools\                        构建与生成脚本
  lua_syntax_check.py         Luau 语法检查（用 py -3 跑）
  render_icons.py icon_sheet.py pick_and_sheet.py   图标管线
  export_server.py serve_*.py                        HTTP 通道
  nbpc_models\NpcModels2.lua sheet.py                 NPC 生成器
  bb_*.py solidify_items.py                          Blender 建模脚本
code-export\                  截图与导出物
```

### 外部资产（`D:\AI\AIGen\BidBloxAssets`）
```
models\ models_worn\ models_fix\ models_fix2\   FBX
preview\                                        模型预览图
icon-render\{final,ps_new}\                     图标渲染输出
model_colors.json                               配色表
icons_v2.json                                   图标 ID 清单
```

### 文档（同目录）
| 文件 | 内容 |
|---|---|
| `AGENTS.md` | 给自动化代理的入口 |
| `BidBlox-CODEX-交接文档.md` | 架构全貌（较早，部分数据已过时） |
| `BidBlox-第7轮进度与待办.md` | 上一轮记录 |
| `BidBlox-第8轮工作流与问题.md` | 本轮 8 批的计划与 Q1–Q20 |
| `BidBlox-全量审计报告-2026-10-22.md` | 20 条缺陷与修复状态 |
| `BidBlox-角色技能与定价设计.md` | 角色定价与技能池（未落地） |
| **`BidBlox-第8轮进度与待办.md`** | **本文件** |

---

## 8. 明天怎么接手（三句话）

1. 读本文件第 0、6 节
2. 让我跑第 6 节的**整局 Play 验证**，按结果决定先修 P1 还是先推 P2 美术
3. 所有改动走磁盘 `src/` + `git`，别再直接在 Studio 里改代码（会被 Rojo 覆盖）
