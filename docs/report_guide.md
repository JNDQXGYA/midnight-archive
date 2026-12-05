# 文书写作指南（v3 定稿版）

> 面向：甲（Prolog 核心）、乙（PDDL 与规划器）、丙（集成执行）、丁（界面交付）四位成员。
> 依据：`说明文件/JC4002_2026-2027_Assessment.pdf`（占课程总评 25%）。
> 版本：对应提交 `QLxie2` 分支上的 v3 定稿代码。

---

## 0. 先说三条硬结论

1. **现在是「文书决定分数」的阶段，不是「玩法决定分数」的阶段。** 原文：
   *"Your work will be assessed primarily on what you write in your report."*
   代码本身已经够，再调数值的边际收益接近 0。
2. **缺任何一个交付文件 = 0 分。** 原文：*"Missing any of the files will give you 0 mark."*
   五个文件：`report.pdf`、`transcript.txt`、源码、`start/0`、能跨机器运行。
3. **PDDL 那 40 分里有两问是「事实题」**，写不出来就是零 —— 详见 §3.2。
   目前我们对其中一问的答案**只有一半**，且必须在报告里自己主动说明（见 §3.2 末尾）。

---

## 1. 五件交付物与责任人

| # | 交付物 | 分值 | 谁负责 | 现在的状态 |
|---|---|---|---|---|
| 1 | `report.pdf` | 10 + 决定印象分 | **全员分工写，乙统稿** | ❌ 不存在 |
| 2 | `transcript.txt` | 5 | **甲**（重录一局） | ⚠️ 现有的是旧版录的，数值全错 |
| 3 | 源码包（可跨机器运行） | 基础 | **丙** | ⚠️ 能跑，但没有打包脚本 |
| 4 | 口头展示（10 分钟） | 15 | **全员，丁主讲** | ❌ 未准备 |
| 5 | 以上四件的「一致性」 | 隐性 | **丁**（验收） | ⚠️ 见 §5 的坑 |

> 三个技术大项（Prolog & KB 30 / Plan Execution 20 / Plan Dynamics 20）
> 是**按报告里写的算**的，不是按代码算的。代码里有、报告没写 = 没分。

---

## 2. 报告（10 分，但实际影响 40+ 分）

### 2.1 格式硬约束（违反直接扣分，没有商量余地）

| 要求 | 细则 |
|---|---|
| 篇幅 | ≤ 3000 词 |
| 字数统计 | **结尾必须附上**（写明统计口径，例如 `Word count: 2,847 (excluding headings, captions and references)`） |
| 对齐 | 正文**两端对齐（justified）** |
| 摘要 | **不许有 abstract** |
| 章节标题 | 编号可选，但全文**风格一致** |
| 图表 | **至少一张图或一张表** |
| 引用 | **ACM 格式**；借用了别人的东西不引用 = 抄袭 |
| 工具声明 | 用了 Pyperplan **必须**写明：工具名、版本、PDDL 版本、用了哪些能力。原文：*"Missing this information will merit 0 marks for this section."* |

### 2.2 必写的五块内容（按评分项对应，缺一块扣一整块）

| 报告章节 | 对应评分项 | 必须出现的内容 |
|---|---|---|
| §1 Introduction | 印象分 | 游戏名、一句话简介、**怎么运行**（含 `start.` 会打印命令这一条要明说） |
| §2 Prolog techniques | **30 分** | 六个清单项逐条写：动态事实、胜负规则、复杂背包（list）、随机、算术、界面。每项写「是什么 / 在哪实现（文件名 + 谓词名）」 |
| §3 PDDL & planner | **40 分** | 见下面 §3，**这一节是全报告的重心** |
| §4 Evaluation | 印象分 + 图表 | 至少一张表（建议用 §4 的消融表），加一段自测结论 |
| §5 Conclusion & References | 格式分 | ACM 格式引用（Pyperplan、SWI-Prolog、PDDL 规范） |

### 2.3 一句话模板（每项技术点都按这个写）

> **X**（技术名）—— 我们用 `文件:谓词/元数` 实现。它解决的问题是 `Y`；
> 具体做法是 `Z`；如果没有它，会出现 `W`。

这个模板的价值：评卷人是**按清单打勾**的，看到「文件 + 谓词名」就能去代码里核对，
信任度立刻上一个档。不要写「我们实现了动态事实系统」这种没有落点的句子。

---

## 3. PDDL 这一节（40 分）—— 乙负责起草，其他人补

### 3.1 必须原样写进去的声明段

```
Tools: Pyperplan (version 2.1), invoked as an external planner from SWI-Prolog
       through a subprocess bridge (planner_bridge.pl).
PDDL:  PDDL 1.2, STRIPS subset with :typing only.
       No durative actions, no numeric fluents, no conditional effects.
       Goal conditions are positive conjunctive literals.
```

### 3.2 那三个问号，逐条对照代码

| 评卷问句 | 事实 | 报告怎么写 |
|---|---|---|
| How many PDDL actions have you implemented? | **7 个** | 直接列表 + 一句话各自职责 |
| **Are they all being used in your game?** | **只有 4 个会被规划出来**：`move_thief`、`move_warden`、`take_core`、`secure_core`。`mark_carrier` / `seal_exit` / `capture_carrier` 三个**没有任何目标会召唤它们** | ⚠️ **这是全报告最危险的一句**。不能撒谎，也不能装作没看见 |
| Do you validate actions before executing? | ✅ 有 | `adversary_execution:legal_action/2` + `missing_preconditions/3`：执行前逐条比前置原子，缺哪个就报哪个；规划器给的计划过期了就重规划 |
| Do you handle illegal actions / unsolvable goals? | ✅ 有 | 三级兜底：`fallback_target` 确定性回退 → `catch` 吞异常并记录 → 返回空事件让本回合空过 |

**关于第二问，我建议的写法（诚实且不失分）**：

> Four of the seven actions are reachable in the current build. `mark_carrier`,
> `seal_exit` and `capture_carrier` were designed for a recovery phase in which the
> warden seals the exit and the thief marks the carrier before the warden may
> capture. In the shipped version the capture decision is made in the game loop
> instead (`npc_v2:catch_check/1`), because the player's own movement must be
> resolved before the warden reacts; routing it through the planner introduced a
> one-turn lag that made the warden visibly unresponsive. The three actions remain
> in the domain because the domain is a complete model of the world; the execution
> layer validates all seven.

这段话的效果：**承认事实 + 给出技术理由 + 说明为什么保留**。
评卷人扣的是「你没用上」，但会给「你想清楚了为什么」。

**不要做的事**：不要为了凑「全部用上」把 domain 删到 4 个动作。
评卷是**连着问两遍**的，动作数太少第一问就扣，净收益为负。

### 3.3 计划动态那三个问号

| 评卷问句 | 事实 | 证据在哪 |
|---|---|---|
| Do adversaries evolve? | ✅ 盗影：抢核者 → 追你并缠住你的人；守夜人：驻守 → 追持核者 → 抓人 → 守赃物 → 回岗 | `npc_v2:thief_goal/1`、`warden_goal/1` |
| Multiple unique adversaries? | ✅ 两个，职责完全不同（偷 vs 抓），且**互不阻塞** —— v1 的联合计划每回合只推进一步，v2 两个各自规划各走一步 | `npc_v2:npc_round/1` |
| **Do they work together through the plan?** | ⚠️ **部分**：没有「共享计划」，但存在**可达性依赖** | 见下面 |

**协作这一问，用「可达性依赖」回答，别硬编前置条件**：

> The adversaries never share a plan; each is solved independently by the planner.
> Their cooperation is a *reachability dependency* rather than a precondition
> dependency. The warden moves on alternate turns — half the player's speed — so
> against a target that keeps moving, its `capture_carrier` action is generated but
> can never become applicable. The thief's grapple is the only action in the game
> that stops the player moving for a full turn, and it is what makes the warden's
> goal executable. Remove the thief and the warden's goal remains syntactically
> solvable but practically unreachable.
>
> We verified this by ablation: with the grapple disabled, the warden captured the
> player in 0 of 10 seeded runs; with it enabled, in 7 of 10.

（上面的 0/10 与 7/10 是**要你去跑出来填的实测值**，见 §4，不要凭空写。）

### 3.4 必须配的那张表（报告 §4）

这张表同时满足「至少一张表」的格式要求，也是协作那一问的唯一硬证据：

| Run | 盗影缠人 | 守夜人抓到你（回合中位数） | 结局 |
|---|---|---|---|
| 1–10（对照组：关掉缠人） | off | — | 待填 |
| 11–20（实验组：正常） | on | — | 待填 |

**怎么跑**：`tests/integration/t_v2.pl` 里已经有固定种子的用例骨架，复制一份改 20 个种子即可。
这项工作交给**乙**，半天能出数。

---

## 4. 我已经写好的部分（可以直接抄）

| 内容 | 位置 | 状态 |
|---|---|---|
| **PDDL domain 全文**（7 动作 + 17 谓词 + 类型声明） | `adversary_domain.pddl` | ✅ 已写好，可直接作为报告附录的代码块 |
| **执行层动作模型**（前置 / 效果，与 domain 逐条对应） | `adversary_execution.pl:43-95` | ✅ 已写好 |
| **domain 与执行层一致性测试** | `tests/integration/t_domain.pl` | ✅ 已写好，作为「动作校验」那问的代码证据 |
| **三条目标的规格说明**（玩家 / 盗影 / 守夜人，含结算定义） | `docs/v2_rules.md` | ⚠️ 需要按 v3 小改（见 §5） |
| **规则面板文案**（32 条，玩家可直接读） | `content.pl:rule_section/4` | ✅ 已写好，写报告时可逐条对照确认没有夸大 |
| **端到端回归测试**（v2 13 条 + 通关 5 条 + 五套集成） | `tests/integration/` | ✅ 全绿，作为 Evaluation 一节的证据 |

---

## 5. 五个已经踩过的坑，写文书前必须先对一遍

| # | 坑 | 具体是什么 | 谁负责修 |
|---|---|---|---|
| 1 | **`docs/v2_rules.md` 已过期** | 里面还写着「7 个动作全部使用」「v1 联合计划」「连续两回合同室眩晕」等旧口径，与 v3 代码不符 | 乙 |
| 2 | **`transcript.txt` 是旧版录的** | 里写「恢复 4 点灯火（上限 12）」，现在是 4–6 / 16。交付包带着它会直接暴露不一致 | 甲 |
| 3 | **两个入口规则不同** | `start.` → `reset_game(random)` → 走 v1 联合计划；网页 / `start_v2r.` → v3 规则。老师用 `start.` | 甲（必须统一） |
| 4 | **启动横幅文案** | 「NPC 模式：v2（…守夜人隔一回合行动，对夺核再慢一回合反应）」只提守夜人，没提盗影缠人 | 丙 |
| 5 | **打包** | 无 `install.ps1`；`config.local.pl` 含本机绝对路径；`runtime/` 里有 `.pddl/.soln` 缓存 | 丙 |

---

## 6. 分工与时间线

| 阶段 | 谁 | 做什么 | 产出 |
|---|---|---|---|
| 第一步 | **乙** | 写 §3（PDDL 全节）+ §3.4 那张消融表（跑 20 局） | 报告 §3 草稿 + 一组数 |
| 第一步 | **甲** | 统一 `start.` 的规则 + 用 v3 代码重录 `transcript.txt`（写清种子） | 新 transcript |
| 第一步 | **丙** | 打包脚本 + 安装说明 + 改启动横幅 | `install.ps1`、README 补丁 |
| 第二步 | **丙** | 写 §2（Prolog 六项清单） | 报告 §2 草稿 |
| 第二步 | **丁** | 写 §1、§4 结论、§5、字数统计、统一排版（两端对齐 / 无 abstract / ACM 引用） | `report.pdf` |
| 第三步 | **全员** | 口头彩排：10 分钟，**赢一局 + 输一局各演示一次** | 演示脚本 |

**语气提醒**：报告是给评卷人看的，不是给组员看的。少用「我们觉得」「非常有趣」，
多写「实现了什么 / 在哪 / 为什么这样设计 / 不用会怎样」。

---

## 7. 一句话总结

**代码这版已经够了，剩下 30 分全在「能不能把已做的事讲清楚」；
最危险的一句是「7 个 PDDL 动作是不是都用上了」—— 诚实承认 4/7 并给出设计理由，
比把动作删到 4 个去凑满分更划算。**
