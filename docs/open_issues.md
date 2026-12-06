# 交付前待改事项（丁的验收反馈）

日期：2026-11-30　提出人：丁（界面 / 内容 / 验收 / 交付）
依据：`acceptance_tests/` 23 项全通过、`tests/` 6 套全通过之后，额外做的三类失败实测与干净环境测试。

> **2026-12-06 更新：本文是 11-30 的历史快照，不要按它的数字引用现状。**
> v3 之后有四处已变：验收 23 → **25** 项、集成 6 → **7** 套（新增 `t_v2`）、
> 领域动作 7 → **6**（删掉 `seal_exit`）、`core_secured` 已从「不可达」变成**可达**
> （喝一瓶灯油即可，见 `acceptance_tests/acceptance_matrix.md` §四 B3）。
> 文中凡出现 `mark → seal → capture` 的链路描述均作废，现在是 `mark → capture`。
> 当前状态以 `README.md` 与 `acceptance_tests/acceptance_matrix.md` 为准。

**结论先说**：代码能跑通、能赢，但有三处会影响评分，按责任分给三位负责人。
每一条都附了复现方式，改与不改请各位自己判断，我只是把测到的现象和推导摆出来。

---

## 一、给丙（规划器集成与执行层）

### 1.1 固定种子下，对手路径仍然不固定 —— ✅ 已解决（e592bb4）

**现象**：同一条命令、同一个种子，跑两次得到不同的对手路线。

```bash
# 连续跑两次，对比输出
swipl -q -g "use_module(midnight_archive), start(42, [take(brass_key), go(n), take(lamp_oil), go(e), take(star_core), go(s), go(e), use(lamp_oil), unlock, escape]), halt."

# 实测差异（第 92 行）
< × 守夜人从大厅走到入口。
> × 守夜人从大厅走到天文室。
```

**原因**：Pyperplan 内部遍历 Python 的 `set`，而 Python 每个进程的字符串哈希种子是随机的，导致等价计划的选择不同。

**临时绕过**：命令前加 `PYTHONHASHSEED=0`，两次运行即逐字节一致（已验证）。

**建议改法**：在 `planner_bridge.pl` / `pyperplan_runner.pl` 调用 `process_create/3` 时传环境变量，
例如 `environment(['PYTHONHASHSEED'='0'])`。Windows 下 `process_create` 的 `environment/1`
选项可用性需要实测确认；不可行的话，退一步在报告里写明"复现需要外部设置该变量"。

**影响**：报告里"固定种子可复现"这句话是否成立；transcript 的权威性。

---

### 1.2 找不到规划器时，每回合都刷一次提示 —— ✅ 已解决（e592bb4）

**现象**：在一台没配 `config.local.pl`、PATH 上也没有 pyperplan 的机器上跑 10 回合，
会打印 10 次同样的提示。

```
planner(not_found,none)

  × 规划不可用，对手改为确定性回退：本机找不到 Pyperplan，对手无法规划
  × 盗影从库房潜行到档案室。
  × 规划不可用，对手改为确定性回退：本机找不到 Pyperplan，对手无法规划
  ...（连续 10 次）
```

**复现**：把 `config.local.pl` 改名后跑任意一局。

**影响**：这是评分老师最可能看到的状态（他们不会预先装 Pyperplan），满屏提示会直接影响
对"对手是否真的在规划"的判断，而 PDDL 部分占 40 分。

**建议改法**：在 `adversary_execution.pl` 里对同一 `Reason` 做去重，一局只报一次；
或者第一次失败后直接静默回退，只在 `status` 里保留一行"规划器不可用"。

---

### 1.3 `planner_error` 的项形状与 INTERFACE.md 不一致 —— ✅ 已澄清（e592bb4）

文档 §3 写的是 `planner_error(no_planner, _)`（两个参数），实际输出是 `planner_error(no_planner)`（一个）。

丙已在 INTERFACE.md 里写清两种形状各自出现在哪一层：
`solve_problem/3` 的 Outcome 是双参数，执行层发给界面的事件是 `fallback(planner_error(Status))` 单参数。
我在 `content.pl` 的 `fallback_text/2` 里兼容了两种，不影响运行。

---

### 1.4 规划器错误标记跨局残留 —— ✅ 已解决（dd770df）

**现象**：同一个 swipl 进程里连跑两局，第一局提示「规划器不可用」，第二局**完全不提示**。

**复现**：

```prolog
?- use_module(midnight_archive).
?- start(42, [take(brass_key), go(n), go(e), take(star_core), go(s), go(e), unlock, escape]),
   start(42, [take(brass_key), go(n), go(e), take(star_core), go(s), go(e), unlock, escape]).
```

实测：两局合计只有 1 行「规划不可用」。

**原因**：`adversary_execution.pl` 的 `last_planner_error_/1` 是动态谓词，只在"拿到计划"时
`retractall`，而 `midnight_archive:reset_game/0` 没有清它，于是标记跨局存活。

**影响**：老师演示时如果先跑一局发现没装 pyperplan、装好后跑第二局，是正常的（拿到计划会清标）；
但如果两局都没装，第二局就静默了 —— 反而看不出问题出在哪。

**建议**：在 `adversary_execution.pl` 里加一个清理入口

```prolog
reset_planner_marks :-
    retractall(last_planner_error_(_)).
```

导出后由 `midnight_archive:reset_game/0` 调用。后者是甲的文件，需要他点头加一行。

**实际解法（丙，`dd770df`）**：没有动甲的文件，改成 `adversary_execution` 导出 `reset_planner_marks/0`，
由 `adversary_state:adversary_turn/1` 在 `game_state:turn(1)` 时调用 —— 也就是每局第一次对手行动时清一次标记。
这样既保住了模块边界，也达到了「每局报一次」的语义。

**复验（2026-12-01）**：同一进程连跑两局（均无规划器），提示 **正好 2 行**，每局一行；单局仍为 1 行。
`t_execution` 另外加了 3 项检查（首次播报、同局静默、reset 后重新播报）。

---

## 二、给甲（Prolog 核心与状态）

### 2.1 初始灯火 10 导致 `core_secured` 这条失败路线不可达

**现象**：不管怎么玩，都触发不了"盗影把星核送回库房"这个失败条件。

**推导**（这是硬账，不是概率问题）：

| 项 | 数值 |
|---|---|
| 盗影走完 `take_core` → `secure_core` 需要的动作 | 8 个 |
| 两个对手交替行动，实际占用回合 | ≈ 12 |
| 玩家必须先花 2 回合取钥匙和灯油才能撑住 | +2 |
| 合计最少回合 | **14** |
| 灯火总供给 | 10（初始）+ 4（灯油）= **14** |
| 第 14 回合结束时的灯火 | **0** |

而 `player_actions:perform_running_/3` 在 `spend_turn` 之后**先判灯火再判对手结果**，
所以第 14 回合永远先判 `lantern_empty`，`core_secured` 没有机会成立。
即使一次穿堂风都不触发，也恰好卡在 0。

**实测佐证**：`start(42, [wait,wait,wait,wait,wait,wait,wait,wait])`，
第 8 回合盗影才刚在`天文室`拿到星核，玩家灯火只剩 1，送不回去。

**影响**：分两种情况，严重程度不同 ——

- **口头演示不受影响**。课程只要求"demonstrate a winning and losing run"（一次胜利 + 一次失败），
  `lantern_empty` 稳定可演，`captured` 在种子 3 / 7 下稳定可演。两类足够。
- **报告表述受影响**。如果报告写"三类失败都能在正常游戏中触发"，就会与实测不符，答辩时可能被追问。

**甲的表态（2026-12-04）**：

> 当前 `core_secured` 失败在数学上不可达，通常先发生灯火耗尽；协作抓捕则可通过固定种子 3 稳定演示。
> 课程口头展示只要求展示胜利和失败，因此这不碍当前演示。但如果报告声称三种失败都可在正常游戏中触发，
> 就必须调整平衡或修改报告表述。不要未经全组同意直接修改初始灯火或穿堂风概率。

**据此结案：走方案 2 —— 不改参数，报告如实写明。**
交付时的约束：报告里**不得**出现「三类失败均可在正常游戏中触发」这类表述；
应写成「三类失败条件均已实现，其中 `core_secured` 在默认灯火预算下不可达，原因是盗影完成取核与入库
所需回合数超过玩家的灯火总供给，属设计取舍」。

**注意**：按分工方案第七节，平衡参数不允许单人拍板。若日后有人提出改参数，仍需全组确认并重跑全部测试。

---

### 2.2 `start/2` 是我加的，请确认

`midnight_archive.pl` 的文件头原本写着"后续可由丁把输出替换为正式界面"，我按这个授权做了最小改动（提交 `f3a39c0`）：

- 7 个内部谓词（`print_banner_` / `instructions` / `look` / `status` / `print_inventory_` / `print_map_` / `print_final_if_finished_`）改为委托 `ui:show_*`，**谓词名和调用点一个没动**
- 删掉 12 条内联的 `print_player_event_/1`、`print_enemy_event_/1`，现在由 `ui:show_player_events/1` 和 `ui:show_events/1` 统一渲染
- `print_outcome_/1` 的拒绝原因改走 `content:reject_text/2`，不再打印 `capacity_exceeded(3,2,4)` 这类原始项
- **新增两个子句**：`start(42)`（固定种子后进交互）与 `start(42, Commands)`（固定种子后自动跑）

这两个 `start/1`、`start/2` 是 transcript 可复现的前提。如果你不接受改主入口，
请告诉我，我改成在 `ui.pl` 里提供等价的包装，不动你的文件。

---

## 三、给乙（PDDL 领域）

### 3.1 `mark_carrier` 的前置条件过严（INTERFACE.md §2.2 你自己留的问题）

现在的前置是 `thief_at(?loc)` 且 `player_at(?loc)`，要求盗影和玩家**同一房间**。

**实测**：玩家每回合都在移动，盗影只有在玩家主动停下（`wait` / 开锁 / 用道具）时
才可能同房间。种子 42 的抓捕局里，盗影第 8 回合才成功标记，此时玩家已经等了 4 回合。

**影响**：`mark → seal → capture` 这条协作链需要 12 回合以上，叠加灯火限制后，
七个种子里只有两个能走完（3 和 7）。分工方案要求展示的"协作失败"因此变成赌博。

**可选改法**：
- 改相邻投射：前置用 `link(?loc, ?playerloc)`，盗影在隔壁房间也能标记。
  注意要同步改 `adversary_execution.pl` 的 `preconditions/2`，否则规划器认为合法、执行层认为非法。
- 或者维持现状，在报告"局限与取舍"里写明：该动作只在玩家停留时可用，
  因此协作抓捕需要玩家配合（这本身也是一种设计取舍，写得清楚就不扣分）。

---

## 四、给全组

### 4.1 交付包缺安装指引（影响最大的一条）

Pyperplan 不是 Prolog 依赖，需要单独 `pip install pyperplan==2.1`。
老师拿到 ZIP 时机器上大概率没有，而**没有它，对手完全不调用规划器，40 分的 PDDL 部分无从体现**。

建议：
- ZIP 里放一个一键脚本 `install.ps1`（Windows）/ `install.sh`（类 Unix）
- 报告里"how to run your game including parameters that need to be set-up"这一段写死安装步骤
- `README.md` 顶部放一个「Quick start」，三步装完

### 4.2 打包时的三个坑

| 坑 | 说明 |
|---|---|
| `config.local.pl` 会被带上 | 它含本机绝对路径，用 `cp *.pl` 打包必然带上；必须排除 |
| `runtime/` 生成物 | `problem_*.pddl`、`.soln` 不要进 ZIP |
| ZIP 命名 | `JC4002-[PROGRAMME]-Group-[NO].zip`，PROGRAMME 取 CS / AI / BMIS |

### 4.3 SWI-Prolog 版本

README 规定 11.0.0，本机实测为 **11.0.1**。
按 README 的规矩，"若教学机器无法支持统一版本，必须由全组共同决定调整，并在调整之后重新执行全部测试"。
建议在群里确认一下大家的实际版本。

---

## 五、优先级

| 优先级 | 事项 | 责任 | 状态 | 不改的后果 |
|---|---|---|---|---|
| P0 | 交付包安装指引（4.1） | 全组 | 待办 | PDDL 40 分无法体现 |
| P0 | 打包排除 `config.local.pl`（4.2） | 丁 | 待办 | 老师机器上配置加载失败 |
| P3 | 灯火参数或报告表述（2.1） | 甲 + 全组 | **已结案** | 不改参数，报告如实写明限制；报告不得声称三类失败均可触发 |
| P1 | 规划器确定性（1.1） | 丙 | **已完成** | — |
| P2 | 降级提示去重（1.2） | 丙 | **已完成** | — |
| P2 | 错误标记跨局清理（1.4） | 丙 | **已完成** | — |
| P2 | `mark_carrier` 前置（3.1） | 乙 | 待定 | 协作演示靠挑种子 |
| P3 | 版本统一（4.3） | 全组 | 待确认 | 潜在环境问题 |

---

## 六、验证记录（2026-12-01）

丙的 `e592bb4` 合并进 `QLxie` 后，逐条复验：

| 项 | 方法 | 结果 |
|---|---|---|
| 1.1 确定性 | **不设任何环境变量**，同一命令连跑 6 次，比较 md5 | 6 个输出 md5 完全相同（`3d20b55d…`），通过 |
| 1.2 去重 | 移走 `config.local.pl` 模拟无规划器，跑一局 8 回合 | 「规划不可用」从 10 行降到 **1 行**，对手仍执行 17 次动作，通过 |
| 1.4 跨局 | 同一进程连跑两局（均无规划器） | `e592bb4` 时只有 1 行（未通过）；`dd770df` 后**正好 2 行**，每局一行，通过 |
| 回归 | 验收 23 项 + 集成 6 套 | 23 / 23、94 项全通过（`t_execution` 由 23 增至 26），无回归 |
