# 验收矩阵 — The Midnight Archive

负责人：丁。覆盖正常胜利、三类失败与课程全部评分点。
本文件记录的是**真实运行结果**，不是设计设想。

---

## 一、怎么跑

```bash
# 环境：SWI-Prolog 11.0.x + Python 3.11 + Pyperplan 2.1
# swipl 未在 PATH 时先设置，例如：
#   export PATH="/d/SWI-Prolog/bin:$PATH"

# 1. 界面与端到端验收（25 项，约 15 秒）
swipl -g "consult('acceptance_tests/ui_acceptance.pl'), run_acceptance, halt."

# 2. 集成测试（7 套，含 v2 玩法的 19 条）
powershell -ExecutionPolicy Bypass -File tests\run_tests.ps1
```

预期：第 1 条输出 `RESULT: 25 passed, 0 failed`；第 2 条输出 `ALL PASS (7 suites)`。

> 2026-12-01 起不再需要手动设置 `PYTHONHASHSEED`：丙在 `pyperplan_runner.pl` 的
> `process_create/3` 里加了 `environment(['PYTHONHASHSEED'='0'])`，
> 同一命令连跑 6 次输出 md5 完全相同（此前 5 次里有 3 次不同）。

---

## 二、当前状态（2026-11-30）

| 模块 | 负责人 | 状态 |
|---|---|---|
| `world.pl` `game_state.pl` `player_actions.pl` `midnight_archive.pl` | 甲 | 已完成 |
| `adversary_domain.pddl` `adversary_problem.pddl` `pddl_cases/` | 乙 | 已完成，6 动作 6/6 |
| `planner_bridge.pl` `adversary_execution.pl` `adversary_state.pl` `config.pl` | 丙 | 已完成 |
| `content.pl` `ui.pl` | 丁 | 已完成 |
| `acceptance_tests/` | 丁 | 25 项，全通过 |
| `transcript.txt` | 丁 | 固定种子真实通关，202 行，可复现 |
| `report.pdf` `docs/assets/` | 丁 | **未完成** |
| 10 分钟展示 | 全员 | **未准备** |

---

## 三、界面层验收（25 项，全通过）

| 组 | 项数 | 关键断言 |
|---|---|---|
| 命令表 | 3 | 17 条命令语法与 5 个分组标题全部出现；消耗/不消耗回合标注正确 |
| 平面图 | 4 | 7 个房间齐备；`@` 标记玩家；11 行框线显示宽度完全一致（65 列）；与 `path/3` 的 7 条边逐一吻合 |
| 房间视图 | 2 | 描述、地上物品、出口、对手四项齐备；跟随移动更新 |
| 重画时机 | 2 | 移动后重画平面图；原地不动的动作不重画（少刷屏） |
| 状态面板 | 3 | 9 个字段齐备；`race→recover` 正确翻译；灯火条恒为 12 格 |
| 物品栏 | 2 | 空栏提示；单件重量与总重正确 |
| 事件翻译 | 3 | 6 类对手事件全部译成叙事文本；未知事件不静默丢弃；玩家事件同样翻译 |
| 命令回显 | 1 | 内部 term 还原成玩家语法（`go(n)` → `archive> go n`） |
| 端到端 | 5 | 固定种子胜利；两次运行逐字节一致；灯火耗尽判负；非法移动不耗回合；未知命令不耗回合 |

---

## 四、通关与失败路线

### A. 胜利路线（已实测，`start(42, Commands)`，灯火初始 12）

| # | 命令 | 结果 | 回合/灯火 |
|---|---|---|---|
| A1 | `take(brass_key)` | 取得钥匙，重量 1/4 | 1 / 11 |
| A2 | `go(n)` entrance→atrium | 途中可拾灯油 | 2 / 10 |
| A3 | `take(lamp_oil)` | 重量 2/4 | 3 / 9 |
| A4 | `go(e)` atrium→observatory | — | 4 / 8 |
| A5 | `take(star_core)` | **阶段 race→recover**，重量 4/4 | 5 / 7 |
| A6 | `go(s)` observatory→gallery | 本回合被穿堂风追加一击（7→6→5） | 6 / 5 |
| A7 | `go(e)` gallery→gatehouse | — | 7 / 4 |
| A8 | `use(lamp_oil)` | 灯火 4→9，扣回合后 8 | 8 / 8 |
| A9 | `unlock` | `gate_state(open)` | 9 / 7 |
| A10 | `escape` | `game_status(won)` | 10 / 6 |

**为什么这条路线带灯油**：最短路线是 8 回合，初始灯火 12，容错 4 点，
加上一瓶灯油（+4~6）把容错抬到 8 点上下。走 `entrance→atrium→observatory` 与
走 `entrance→gallery→observatory` 都是 2 步，顺路取灯油不增加路程，
所以没有理由不带。

### B. 失败路线（实测，种子 3）

| # | 类型 | 触发方式 | 实测结论 |
|---|---|---|---|
| B1 | `lantern_empty` | 在入口与长廊之间来回 12 次 | **稳定通过**：`loss_reason(lantern_empty)`，界面显示「灯火熄灭，档案馆留下了你」 |
| B2 | `captured` | 取核后停在原地，等盗影贴上 + 守夜人同室抓捕 | **稳定通过**（种子 3 第 7 回合）：`loss_reason(captured)`，「守夜人抓住了你」 |
| B3 | `core_secured` | 喝一瓶灯油续命，全程不动，让盗影取核送回库房 | **可达**（种子 3 第 12 回合）：`loss_reason(core_secured)`，「星核被盗影送回了库房」 |

> B3 原先记为「不可达」，这个结论在 v3 已经**被推翻**：不喝灯油时灯火与盗影入库正好
> 卡在同一回合（第 12 回合灯火归零，判灯火优先），喝一瓶就翻过来了。所以它是一条
> 真实存在的失败分支，报告里应当作为「第三条失败路线」展示，而不是当作不可达。

**B2 可用的演示命令**（种子 3 实测，第 7 回合被抓）：

```prolog
start(3, [take(brass_key), go(n), take(lamp_oil), go(e), take(star_core), wait, wait]).
```

链路实测顺序：盗影 `move_thief` 三步入天文室（回合 1–3）→ 守夜人 `move_warden` 从档案室跟到天文室（回合 4–5）→ 盗影 `mark_carrier`（回合 6，与玩家同室）→ 守夜人 `capture_carrier`（回合 7，已在同室）。**全程没有封门**：闸门一直是 `locked`，抓人只看「已标记 + 同室」。

**B3 可用的演示命令**（种子 3 实测，第 12 回合入库）：

```prolog
start(3, [go(n), take(lamp_oil), use(lamp_oil), wait, wait, wait, wait, wait,
          wait, wait, wait, wait, wait, wait]).
```

**B3 的回合账**

| 项 | 数值 |
|---|---|
| 盗影完成 `take_core` 后返回库房并 `secure_core` 所需动作数 | 8（3 步去 + 1 取 + 3 步回 + 1 入库） |
| v2 双对手各自行动，实际落在第几回合 | 约 10–12（最后一次是「到库房后停一回合再入库」） |
| 不喝灯油 | 12 回合后灯火恰好归零 → 先判 `lantern_empty`，入库来不及 |
| 喝一瓶灯油（+4~6，净 +3~5） | 灯火撑到第 13 回合以后 → `core_secured` 先成立 |

### C. 随机性与可复现

| 项 | 结论 |
|---|---|
| `start(42, Commands)` 两次运行 | 逐字节一致（161 行） |
| 穿堂风概率 | 20%/消耗回合，实测 A5、A10 各触发一次 |
| 规划器稳定性 | **已解决**：`pyperplan_runner.pl` 内置 `PYTHONHASHSEED=0`，同一命令连跑 6 次 md5 全部相同，无需外部设置 |
| 无规划器时的输出 | **已解决**：同一错误一局只播报一次（原先 10 回合刷 10 行，现为 1 行，对手照常走回退） |
| 跨局残留 | **已解决**（`dd770df`）：`adversary_state:adversary_turn/1` 在 `turn(1)` 时调用 `reset_planner_marks/0`；实测同一进程连跑两局，提示正好 2 行，每局一行 |

---

## 五、评分点覆盖

| 评分项 | 分值 | 验收方式 | 状态 |
|---|---|---|---|
| 动态事实与正确管理 | 30 | `tests/unit/t_state.pl` 全通过；快照不变量 `exactly_one_` 强制唯一性 | 通过 |
| 胜负规则 | 同上 | A10 胜利 + B1 失败实测 | 通过 |
| 复杂物品栏（列表） | 同上 | 容量 4 上限、星核不可丢弃、总重求和 | 通过 |
| 随机性 | 同上 | 穿堂风 20%，固定种子可复现 | 通过 |
| 算术 | 同上 | 灯火增减/上限、重量求和、回合计数 | 通过 |
| 界面表示 | 同上 | 第三节 25 项 | 通过 |
| PDDL 动作数量与使用 | 20 | `t_domain` 6/6 签名一致；`pddl_cases/` 3 套计划实测 | 通过 |
| 动作合法性校验 | 同上 | `t_execution` 非法动作被拒且不部分生效 | 通过 |
| 无解处理与回退 | 同上 | `fallback(no_solution)`、`planner_error(no_planner)` 均走确定性回退 | 通过 |
| 目标变化 | 20 | A5 之后 `current_goal/1` 由 `[core_secured, warden_at(gatehouse)]` 变为 `[captured, core_recovered]` | 通过 |
| 多对手 | 同上 | 盗影与守夜人动作集合不同，同局各自行动 | 通过 |
| 协作 | 同上 | `t_game`：`capture_carrier` 需 mark + 同室（两个对手各出一手，缺一不可） | 通过 |
| Transcript | 5 | 161 行真实运行，含 10 条命令回显，可复现 | 通过 |
| Report | 10 | ≤3000 词、两端对齐、无摘要、有章节标题、至少 1 图 1 表、ACM 引用、附词数 | **未完成** |
| Oral | 15 | 10 分钟，胜利与失败各一次演示 | **未准备** |

---

## 六、跨平台检查记录

| 环境 | 版本 | 日期 | 结果 | 记录人 |
|---|---|---|---|---|
| Windows 10.0.26200 | SWI-Prolog 11.0.1 / Python 3.11.5 / Pyperplan 2.1 | 2026-12-06 | 25 项 + 7 套 + PDDL 8 条全通过 | 丁 |
| 非 Windows（macOS / Linux / 教学机） | 待定 | — | 未测 | — |

**本机注意事项**

- `swipl` 安装在 `D:\SWI-Prolog\bin\swipl.exe`，未加入 PATH。
- Pyperplan 脚本位于 `C:\Users\23518\AppData\Roaming\Python\Python311\Scripts\`，
  已通过 `config.local.pl` 的 `local_override/2` 指定，该文件被 `.gitignore` 忽略。
- 版本为 SWI-Prolog **11.0.1**，比 README 规定的 11.0.0 高一个 patch，需组内确认。

---

## 七、待组内处理

状态更新于 2026-12-01：丙的 `e592bb4` 已合并进 `QLxie`，第 2、3 项关闭。

| # | 内容 | 责任 | 状态 | 说明 |
|---|---|---|---|---|
| 1 | 初始灯火偏低 | 甲（需全组同意） | **待定** | B3 数学上不可达；B2 七个种子里只有两个能走完；最短通关路线也有一半概率失败。建议 `initial_lantern` 10→12，或穿堂风 0.20→0.10 |
| 2 | 规划器不确定性 | 丙 | **已解决**（`e592bb4`） | `pyperplan_runner.pl` 的 `process_create/3` 已加 `environment(['PYTHONHASHSEED'='0'])`；实测不设任何环境变量连跑 6 次，md5 全部相同 |
| 3 | 无规划器时每回合刷提示 | 丙 | **已解决**（`e592bb4`） | `adversary_execution.pl` 加 `last_planner_error_/1` 去重；实测 10 回合从 10 行降到 1 行，对手照常走回退（17 次动作） |
| 4 | 规划器错误标记跨局残留 | 丙 | **已解决**（`dd770df`） | 未改甲的文件：`adversary_execution` 导出 `reset_planner_marks/0`，由 `adversary_state:adversary_turn/1` 在 `turn(1)` 时调用。实测同进程两局共 2 行提示，`t_execution` 另补 3 项检查 |
| 5 | `mark_carrier` 前置条件 | 乙 | **待定** | INTERFACE.md §2.2 遗留：要求盗影与玩家同房间，实际只在玩家停下时可能触发。可改相邻投射，或在报告「局限」里说明 |
| 6 | 交付包缺安装指引 | 丁 | **待办** | 评分者机器无 pyperplan 时，40 分的 PDDL 部分无法体现 |
| 7 | 报告与展示 | 丁 | **待办** | 两张图已就绪；报告整合与 10 分钟彩排待做 |
