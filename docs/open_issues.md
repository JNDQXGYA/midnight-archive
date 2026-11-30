# 交付前待改事项（丁的验收反馈）

日期：2026-11-30　提出人：丁（界面 / 内容 / 验收 / 交付）
依据：`acceptance_tests/` 23 项全通过、`tests/` 6 套全通过之后，额外做的三类失败实测与干净环境测试。

**结论先说**：代码能跑通、能赢，但有三处会影响评分，按责任分给三位负责人。
每一条都附了复现方式，改与不改请各位自己判断，我只是把测到的现象和推导摆出来。

---

## 一、给丙（规划器集成与执行层）

### 1.1 固定种子下，对手路径仍然不固定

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

### 1.2 找不到规划器时，每回合都刷一次提示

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

### 1.3 `planner_error` 的项形状与 INTERFACE.md 不一致

文档 §3 写的是 `planner_error(no_planner, _)`（两个参数），实际输出是 `planner_error(no_planner)`（一个）。

我已在 `content.pl` 的 `fallback_text/2` 里兼容了两种形状，不影响运行。
只是提醒一句：如果后续要按文档写测试，会对不上。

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

**影响**：分工方案第七节要求"覆盖正常胜利、三类失败"，现在只能覆盖两类；
展示时"标记＋封锁＋抓捕"还要挑种子（见 2.2）。

**建议改法**（一行）：`world.pl` 的 `initial_lantern(10).` 改为 `12`。
或者把 `player_actions.pl` 的穿堂风概率 `R < 0.20` 改为 `R < 0.10`。

**注意**：按分工方案第七节，平衡参数不允许单人拍板，需要全组确认。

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

**2026-12-01 乙处理结果与实测证据**：保持已冻结的 `mark_carrier/1` 同房间前置条件，不扩展为相邻投射，避免改变七动作签名及执行层契约。运行时与 PDDL 都拒绝相邻房间标记。用 `PYTHONHASHSEED=0`、种子 3 运行验收矩阵 B2 的命令序列，真实 Prolog/Pyperplan 运行在回合 8 输出标记、回合 9 输出封锁、回合 12 输出抓捕，并以 `loss_reason(captured)` 结束；关键事件摘录见 `pddl_cases/capture_runtime_trace.txt`。

现在的前置是 `thief_at(?loc)` 且 `player_at(?loc)`，要求盗影和玩家**同一房间**。

**边界与取舍**：同房间不是“玩家必须静止”的限制：移动玩家可以走入盗影所在房间，
而 `wait`、开锁或用物品也会保持位置并给对手一次响应。它确实缩窄了可标记窗口；
种子 3 的真实 B2 路线中，玩家在天文室等待，盗影于回合 8 标记。

**影响**：抓捕演示仍对路线、灯火和调度敏感。此前七个种子的测量记录为仅 3 和 7
走完完整链路；本次仅为种子 3 补充了可重放的关键事件证据，不应从中推出所有种子或移动策略都可抓捕。

**已定结论**：不改相邻投射。报告应将同房间前置写为冻结的设计取舍，并说明上述可标记窗口与已验证路线的边界。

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

| 优先级 | 事项 | 责任 | 不改的后果 |
|---|---|---|---|
| P0 | 交付包安装指引（4.1） | 全组 | PDDL 40 分无法体现 |
| P0 | 打包排除 `config.local.pl`（4.2） | 丁 | 老师机器上配置加载失败 |
| P1 | 初始灯火 10→12（2.1） | 甲 + 全组 | 三类失败只能演两类 |
| P1 | 规划器确定性（1.1） | 丙 | 报告"可复现"站不住 |
| P2 | 降级提示去重（1.2） | 丙 | 演示观感差 |
| P2 | `mark_carrier` 前置（3.1） | 乙 | 协作演示靠挑种子 |
| P3 | 版本统一（4.3） | 全组 | 潜在环境问题 |
