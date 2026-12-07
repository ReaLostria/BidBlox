# content-tools —— 内容生产工作流（4 Agent）

> 这个目录负责**对外内容**（社区图文、60 秒竖屏口播、配图提示词、分镜）。
> 它**不碰游戏代码**：`src/` 只读，`docs/` 只读知识库，产物全部落在本目录内。

---

## 1. 这个工作流解决什么问题

写宣发文案最容易出的错不是文笔，是**数字**：升级倍率、竞价时长、每局净收益这类值散落在几十份文档里，
旧文档没删干净，模型就会引到过期值；模型还会顺手把 `UPGRADE_COST_MULTIPLIER` 这种内部标识符写进正文。

所以这里把"写"和"审"拆成两个 Agent，中间用 JSON 交接：

- **Bot 2 只负责把话说好听**，每条数字必须登记成一条 `claim`（带 `fact_id` 与 `asserted_value`）；
- **Bot 3 在独立上下文里**拿 `claim` 回到 `docs/` 原文比对；对不上就打回，对上了才放行 Bot 4。

Bot 3 没有"解释权"——它只能引用 `docs/` 里的 `文件:行号`，所以打回理由是可复核的，不是模型的主观判断。

---

## 2. 目录结构

```
content-tools/
├─ README.md                     ← 本文件（架构与复现）
├─ agents/
│  ├─ bot1_researcher.md         ← 只读 docs，抽事实，产出 01_brief.json
│  ├─ bot2_writer.md             ← 写双端文案，产出 02_draft_vN.json
│  ├─ bot3_reviewer.md           ← 独立审校，产出 03_review_vN.json
│  └─ bot4_producer.md           ← 配图提示词 + 分镜，产出 04_output/production_pack.json
├─ run_content_pipeline.ps1      ← 主调度（PS 5.1 兼容，JSON 接力 + 打回闭环）
├─ register_schedule.ps1         ← 定时 / docs 变更监听 / 单次手动跑
├─ content_sync.workflow.yml     ← （可选）GitHub Actions 模板，需人工复制到 .github/workflows/
├─ pipeline_run.log              ← 每次运行的耗时、分工、状态流转
├─ schedule.log                  ← 定时/监听触发记录
└─ runs/
   └─ demo_run_01/
      ├─ 01_brief.json
      ├─ 02_draft_v1.json
      ├─ 03_review_v1.json       ← 含 5 条拦截（pass=false）
      ├─ 02_draft_v2.json
      ├─ 03_review_v2.json       ← pass=true
      ├─ 04_output/
      │  └─ production_pack.json
      └─ run_manifest.json
```

现有 `NpcModels.lua` / `NpcModels2.lua` / `_decor_new.lua` 是既有的 Luau 建模生成器，与本工作流无关，保留原位。

---

## 3. 4-Agent 协作流程

```
                 ┌──────────────────────────────┐
                 │  docs/*.md（只读知识库，30 份） │
                 └───────────────┬──────────────┘
                                 │ 按 mtime 降序取最新 4 份 + 冲突扫描全部
                                 ▼
   ┌───────────────────────────────────────────────────────────┐
   │ Bot 1  研究      facts[8] + evidence(file:line:quote)      │
   │  产出 01_brief.json   sources / facts / conflicts / missing│
   └───────────────────────────┬───────────────────────────────┘
                               ▼
   ┌───────────────────────────────────────────────────────────┐
   │ Bot 2  写作      community(图文) + video(5 段) + claims[5] │
   │  产出 02_draft_v1.json                                    │
   └───────────────────────────┬───────────────────────────────┘
                               ▼
   ┌───────────────────────────────────────────────────────────┐
   │ Bot 3  审校      逐条 claim 回查 docs 原文                 │
   │  产出 03_review_v1.json   pass / checks[5] / issues[]      │
   └───────┬───────────────────────────────────────┬───────────┘
           │ pass=false（有 blocker）               │ pass=true
           │ issues 回灌                            ▼
           │                            ┌──────────────────────────┐
           │                            │ Bot 4  生产              │
           │                            │ 3 图提示词 + 5 段分镜     │
           │                            │ 04_output/production_pack│
           │                            └──────────────────────────┘
           ▼
   ┌───────────────────────────────────────────────┐
   │ Bot 2 重写（只改被判错的段落）                 │
   │ 重试上限 MaxRetries=2（总尝试 3 次）           │
   │ 3 次仍未过 → 写 STOP 日志并暂停，exit code 2   │
   └───────────────────────────────────────────────┘
```

一条重要约束：**Bot 3 不读 Bot 2 的对话历史，也不读 `01_brief.json`**。
它只拿 `02_draft_vN.json`，自己去 `docs/` 找依据——否则 Bot 2 写错的值会被 Bot 3 直接继承。

---

## 4. JSON 交接契约

每一层都带 `schema` 字段，便于将来换实现时做版本判断。

### 4.1 `01_brief.json`（Bot 1 → Bot 2）

| 字段 | 类型 | 说明 |
|---|---|---|
| `schema` | string | 固定 `content.brief/1` |
| `run_id` / `generated_at` / `mode` | string | 追溯用；`mode` 为 `local-simulate` 或 `external-agent` |
| `sources[]` | array | `{file, mtime, bytes, headings[5]}`，按 mtime 降序 |
| `facts[]` | array | **唯一事实来源**：`{id, key, label, unit, value, raw, evidence{file,line,quote}, conflicts[]}` |
| `missing[]` | array | 文档里找不到的探针 key（非空时说明知识库缺内容） |
| `mechanism_notes[]` | array | 机制要点，同样带 `file` / `line` |
| `constraints` | object | 语气、禁用词、标题字数上限、视频时长 |
| `stats` | object | `{facts, conflicts, missing}` |

`value` 的形状由探针 `kind` 决定：

- `int` / `float` → 标量（`1.45`、`25`）
- `range` → `{min, max}`（`+400~+650`）
- `triple` → `{items, angles, shots}`（`60 件 × 3 方位 = 180 张`）

### 4.2 `02_draft_vN.json`（Bot 2 → Bot 3）

| 字段 | 说明 |
|---|---|
| `attempt` | 第几次尝试（1 起） |
| `claims[]` | `{claim_id, fact_id, asserted_value, asserted_text, location}` —— **每个数字一条**，`location` 精确到段落或 `video.segments[i].vo` |
| `community` | `{title, body, hashtags[], cover_hint}`，`body` 为纯文本、段落用 `\r\n\r\n` 分隔 |
| `video` | `{aspect, duration_s, segments[]}`，每段 `{t_start, t_end, vo, caption, beat}`，时间轴必须首尾相接 |
| `style` | 语气与命中词记录 |

### 4.3 `03_review_vN.json`（Bot 3 → 调度器）

| 字段 | 说明 |
|---|---|
| `pass` | `blockers == 0 且 unverifiable == 0` 时为 `true` |
| `checks[]` | 每条 claim 的裁决：`{claim_id, fact_id, asserted, expected, verdict, evidence}`，`verdict ∈ match / mismatch / unverifiable` |
| `issues[]` | `{issue_id, severity, code, where, message, expected, fix_hint}` |
| `stats` | `{claims, matched, mismatched, unverifiable, blockers}` |

`severity=blocker` 的 code 目前有四种：

| code | 含义 | 触发条件 |
|---|---|---|
| `FACT_MISMATCH` | 数字与文档最新值不一致 | `asserted_value != expected`（区间事实允许标量落在区间内） |
| `STYLE_LEAK` | 正文出现内部标识符 | 正则 `[A-Z][A-Z0-9_]{6,}`，如 `UPGRADE_COST_MULTIPLIER` |
| `TONE_RISK` | 虚假承诺词 | 稳赚 / 必赚 / 最赚 / 躺赢 |
| `DURATION_OVERFLOW` | 时长超界或时间轴断裂 | 总时长不在 58–62s 或 `t_start != 上一段 t_end` |

另有 `TITLE_TOO_LONG`（minor），不阻断发布。

### 4.4 `04_output/production_pack.json`（Bot 4 出品）

`publish`（标题/描述/标签/封面帧）、`image_prompts[3]`（英文提示词 + negative + 中文释义 + 对应机制）、
`storyboard[5]`（与 `video.segments` 逐段对齐的 `visual / caption / on_screen_text / transition`）、
`asset_checklist[]`、`facts_used[]`（便于回溯这条内容用了哪几条事实）。

---

## 5. 打回与止损

状态机只有三种结局：

| 结局 | 条件 | 表现 |
|---|---|---|
| 一次通过 | `03_review_v1.pass = true` | 直接进 Bot 4，`attempts=1` |
| 打回后通过 | v1 有 blocker，重写后 `pass=true` | `02_draft_v2` / `03_review_v2` 落盘，`attempts=2` |
| 止损暂停 | 用尽 `MaxRetries` 仍 `pass=false` | 日志写 `[STOP] stop-loss…`，不执行 Bot 4，进程 `exit 2` |

`pipeline_run.log` 里可以按关键字过滤：

```
[BOT1] done elapsed_ms=165 facts=8 conflicts=1 missing=0
[BOT3] done attempt=1 elapsed_ms=34 pass=False blockers=5 issues=5
[ISSUE] attempt=1 blocker FACT_MISMATCH @claim:C1 / community.body.p2 :: 升级倍率 写的是 1.6，文档最新值是 1.45
[LOOP] retry 1/2 (issues=5)
[BOT3] done attempt=2 elapsed_ms=7 pass=True blockers=0 issues=0
[RUN] finished approved=True attempts=2 total_ms=363
```

---

## 6. 运行方式

### 6.1 演示运行（带故障注入，用于证明打回闭环有效）

```powershell
powershell -ExecutionPolicy Bypass -File content-tools\run_content_pipeline.ps1 `
  -RunId demo_run_01 -InjectFaults
```

`-InjectFaults` 会让 Bot 2 的第一稿故意写错 4 个数字并泄漏 1 处内部标识符，用来验证 Bot 3 确实拦得住。

### 6.2 正常生产运行

```powershell
powershell -ExecutionPolicy Bypass -File content-tools\run_content_pipeline.ps1 -RunId prod_20261207
```

退出码：`0` = 通过并已生成生产包；`2` = 触发止损，需要人工介入。

### 6.3 定时 / 变更触发

```powershell
# 看当前状态（默认动作，无副作用）
powershell -ExecutionPolicy Bypass -File content-tools\register_schedule.ps1 -Action Status

# 每天 03:30 跑一次（Windows 计划任务，当前用户，无需管理员）
powershell -ExecutionPolicy Bypass -File content-tools\register_schedule.ps1 -Action Register -Time 03:30

# 监听 docs/*.md 变更，静止 30 秒后自动触发（前台，Ctrl+C 退出）
powershell -ExecutionPolicy Bypass -File content-tools\register_schedule.ps1 -Action Watch -WatchDebounceSeconds 30

# 立即跑一次
powershell -ExecutionPolicy Bypass -File content-tools\register_schedule.ps1 -Action RunOnce
```

GitHub Actions 版本见 `content_sync.workflow.yml`：因为工作流文件必须放在仓库根 `.github/workflows/`，
而本目录承诺"不写到 content-tools 之外"，所以这里只保存模板，需要维护者手动复制。

### 6.4 接真实模型（把 local-simulate 换成真 Agent）

`-ExternalAgent` 走一个极简进程契约，任何语言都能实现：

```
<你的命令> <stage> <infile> <outfile>
# stage ∈ bot1 | bot2 | bot3 | bot4
# 例：python D:\agents\bidblox_agent.py bot2 runs\x\_agent_bot2_in.json runs\x\_agent_bot2_out.json
```

脚本会把该 stage 的输入写成 `_agent_<stage>_in.json`，读回 `_agent_<stage>_out.json`；
进程非 0 退出或没有产出文件都会中止并报错。`agents/*.md` 里的规格可以直接当 system prompt。

```powershell
powershell -ExecutionPolicy Bypass -File content-tools\run_content_pipeline.ps1 `
  -RunId prod_real01 -ExternalAgent "python D:\agents\bidblox_agent.py"
```

---

## 7. demo_run_01 证据包

| 文件 | 大小 | 说明 |
|---|---|---|
| `01_brief.json` | 6.5 KB | 8 条事实 + 1 条冲突（`CODEX` 旧文档的 `1.6` vs 最新 `1.45`） |
| `02_draft_v1.json` | 3.3 KB | 含 4 处错误数字 + 1 处标识符泄漏 |
| `03_review_v1.json` | 3.7 KB | **5 条 blocker，pass=false**，每条带 `file:line` 证据 |
| `02_draft_v2.json` | 3.2 KB | 按 issues 重写 |
| `03_review_v2.json` | 2.3 KB | **pass=true**，5 条 claim 全部 match |
| `04_output/production_pack.json` | 5.1 KB | 3 条配图提示词 + 5 段分镜 + 素材清单 |
| `run_manifest.json` | 0.5 KB | 本次运行的耗时、尝试次数、产物清单 |

### 7.1 Bot 3 拦到的 5 条（v1）

| # | code | 位置 | 拦截内容 |
|---|---|---|---|
| I1 | `FACT_MISMATCH` | `community.body.p2` | 升级倍率写 1.6，文档最新值 1.45 |
| I2 | `FACT_MISMATCH` | `community.body.p2` | 等级上限写 25，文档最新值 20 |
| I3 | `FACT_MISMATCH` | `video.segments[1].vo` | 竞价时长写 30，文档最新值 25 |
| I4 | `FACT_MISMATCH` | `community.body.p3` | 每局净收益写 2200，文档最新值 +400~+650 |
| I5 | `STYLE_LEAK` | `community.body` | 正文出现 `UPGRADE_COST_MULTIPLIER` |

对应证据行（自动写入 `checks[].evidence`）：
`docs/BidBlox-最终交接文档.md:442`（倍率与等级上限）、`:444`（竞价/清点时长）、`:794`（每局净收益）。

### 7.2 运行截图占位

> 截图请由维护者跑完后补充到 `runs/demo_run_01/screenshots/`，文件名保持下列约定即可自动被引用。

| 截图 | 建议内容 | 文件 |
|---|---|---|
| ① 终端全程 | 从 `[BOT1] start` 到 `[RUN] finished approved=True` | `screenshots/01_terminal.png` |
| ② 打回瞬间 | `[ISSUE] ... FACT_MISMATCH` 五行 + `[LOOP] retry 1/2` | `screenshots/02_reject.png` |
| ③ 审校通过 | `pass=True blockers=0` | `screenshots/03_pass.png` |
| ④ 生产包 | `04_output/production_pack.json` 打开的样子 | `screenshots/04_pack.png` |

<!-- 截图补齐后取消下面注释即可内联展示：
![终端全程](runs/demo_run_01/screenshots/01_terminal.png)
![打回瞬间](runs/demo_run_01/screenshots/02_reject.png)
-->

### 7.3 复现命令

```powershell
cd content-tools
powershell -ExecutionPolicy Bypass -File .\run_content_pipeline.ps1 -RunId demo_run_01 -InjectFaults
# 期望：exit code 0，runs/demo_run_01 下 7 个文件，pipeline_run.log 出现 5 条 [ISSUE] 与 1 条 [LOOP]
```

---

## 8. 验收清单

- [ ] `run_content_pipeline.ps1` / `register_schedule.ps1` 用 PS 5.1 的 `Parser::ParseFile` 解析 0 错误
- [ ] `demo_run_01` 里 `03_review_v1.pass = false` 且 `issues.Count >= 1`
- [ ] `03_review_v2.pass = true`
- [ ] `04_output/production_pack.json` 的 `storyboard` 段数与 `02_draft_v2.video.segments` 一致（都是 5）
- [ ] `pipeline_run.log` 每个 Bot 都有 `start` / `done` 与 `elapsed_ms`
- [ ] `src/`、`docs/`、根目录 `README.md`、`sync_review_export.ps1` 的 `git status` 无改动

---

## 9. 扩展时改哪里

| 想做的事 | 改哪里 |
|---|---|
| 多抽 / 少抽几条事实 | `run_content_pipeline.ps1` 的 `$script:Probes` 表，加一条 `{key,label,unit,kind,pattern}` |
| 改禁用词 | 同文件的 `TONE_RISK` 词表，以及 `agents/bot2_writer.md` 的约束段 |
| 换文案平台（小红书 / B 站） | `agents/bot2_writer.md` 的输出结构与 `New-Draft` 里的 `community` / `video` 模板 |
| 换审校规则 | `agents/bot3_reviewer.md` + `New-Review` 里的四类 check |
| 接真实模型 | 见 6.4，只需实现 `<stage> <in> <out>` 契约，不用改脚本主干 |
| 加第五个 Bot（比如配音） | 在 `agents/` 加规格，在 `Invoke-Stage` 的 `switch` 加一个分支，主流程串在 Bot 4 之后 |
