# content-tools —— 程序化建模生成器（纯 Luau）

这个目录只放**跑在 Roblox Studio 里的纯 Luau 生成器**，和本仓库的游戏源码配套：

| 文件 | 作用 |
|---|---|
| `NpcModels.lua` | 8 个拍卖 NPC 的纯 Part R6 模型生成器（第一版） |
| `NpcModels2.lua` | 同上的第二代：贴面服装片、方块拼脸、焊点审计（`auditAll()`） |
| `_decor_new.lua` | 场景装饰件生成器 |

用法：在 Studio 的命令栏里 `loadstring(readfile(...))()` 或直接粘贴执行，对象建在 `Workspace` 下。

---

## 多 Agent 内容生产流水线已独立成库

原先这里的 `agents/`、`run_content_pipeline.ps1`、`register_schedule.ps1`、`runs/` 已迁出，因为那是**通用工具**、不只服务这一个项目：

**→ [ReaLostria/agent-content-pipeline](https://github.com/ReaLostria/agent-content-pipeline)**

那条流水线的第一个真实案例就是本仓库——它把 `docs/` 里的交接文档当事实源，机器校验出过**文档之间的数值矛盾**（升级费率 `1.6` vs `1.45`）并打回重写。
