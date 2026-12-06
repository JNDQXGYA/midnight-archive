# 乙部分 PDDL 模型与测试

本目录包含乙负责的 PDDL 模型测试、可重放计划与连续回合演示。PDDL 文件是本分支的实现基础，Prolog 状态序列化、计划缓存和运行时执行仍需由甲、丙在联调中完成。

本分支中的辅助脚本和追踪用于学习、测试和联调，不替代小组成员对正式提交内容的自行理解、重写与验证。正式代码、报告与展示材料须由小组共同完成并按课程要求提交。

## 文件与独立场景

| 文件 | 起始快照 | 目标 |
| --- | --- | --- |
| `../adversary_problem.pddl` | 开局，盗影在库房、守夜人在档案室、玩家在入口、星核在天文室 | `core_secured` |
| `default_race_problem.pddl` | 默认问题的回归副本 | 同默认问题 |
| `recover_goal_problem.pddl` | 玩家和盗影同在天文室，玩家已持星核，守夜人在闸门 | `captured` |
| `cooperation_problem.pddl` | 盗影在长廊、守夜人在库房、玩家在天文室并已持星核 | `thief_weary` 与 `captured`（缠人 + 击杀） |

这三个 `.pddl` 文件是彼此独立的静态规划基线，并不表示同一局游戏的连续时刻。连续三角色演示由 `tools/timeline_runner.py` 生成。

## 动作覆盖

| 动作 | 前置条件摘要 | 效果摘要 | 测试场景 |
| --- | --- | --- | --- |
| `move_thief(From, To)` | 盗影在 From 且有地图连接 | 盗影到 To | 默认、协作 |
| `move_warden(From, To)` | 守夜人在 From 且有地图连接 | 守夜人到 To | 三个场景 |
| `take_core(Loc)` | `race`，盗影与星核同处 | 盗影持有星核 | 默认 |
| `secure_core(Loc)` | `race`，盗影持有星核且 Loc 是库房 | `core_secured` | 默认 |
| `grapple_player(Loc)` | `recover`，盗影与持核玩家同处且本局还没缠过 | 玩家下一回合定身；盗影虚弱两回合 |
| `guard_gate(Loc)` | `core_on_floor`，守夜人在闸门 | 原地驻守（无状态变化） |
| `guard_core` | 盗影已出局，星核在地上 | 就地驻守三回合（无状态变化） |
| `kill_carrier(Loc)` | `recover`，守夜人与持核玩家同处 | `captured` 和 `core_recovered` |
| `kill_thief(Loc)` | 守夜人与持核盗影同处 | 盗影出局，星核掉在原地 |

**九个动作，没有 `seal_exit`。** 闸门开局就是 `locked`，开锁是玩家侧（Prolog）的动作，
守夜人全程不碰那扇门 —— 它的职责只有「抓到拿核的人」。因此 `kill_carrier` 的前提
只到「同室 + 他拿着核」为止，与闸门状态无关。

旧版的 `mark_carrier` / `capture_carrier`（盗影先标记、守夜人再抓捕）已删除：
规则原文是「守夜人不区分身份，抓到拿核的人就结束」，不需要任何人给它授权。

星核状态 `core_at`、`thief_holds_core`、`player_has_core`、`core_secured`、`core_recovered` 互斥。每次所有权转移都删除前一事实并加入后一事实。

## Prolog 接口与运行时失效

`locked` 和 `open` 都序列化为 `exit_unsealed`（恒真：对手动作里已经没有封门，这个原子不参与任何前提或效果，只作为世界状态描述）。`unmarked` 与 `marked` 分别对应 `carrier_unmarked` 与 `carrier_marked`。这些正事实满足 STRIPS 的限制，同时让「每局只能标记一次」由 domain 自己表达 —— `mark_carrier` 删掉 `carrier_unmarked`，第二次就再也接不上地。

`path/3` 是地图来源，状态序列化将每条双向路径写成 `link/2`。`i_am_at/1` 对应 `player_at/1`，`adversary_at(thief|warden, Room)` 分别对应 `thief_at/1` 和 `warden_at/1`。星核只能从 `at(star_core, Room)`、玩家物品栏、`enemy_holding(thief, star_core)`、`core_secured`、`core_recovered` 其中一个 Prolog 表示转换为一个对应的 PDDL 事实。

玩家在天文室取得星核时，Prolog 将 `phase_race` 改为 `phase_recover`，把地面星核替换为 `player_has_core`，并废弃旧计划。每回合只执行一个重新校验过的对手动作。位置、星核状态、阶段或标记的规划相关变化应增加世界版本。缓存版本不同、阶段导出的目标不同，或首个动作不再合法时，运行时废弃缓存并重新规划。灯火和回合数的独立变化不增加规划版本，也不触发重规划。

| 状态变化 | 将被拒绝的缓存动作 | 后续处理 |
| --- | --- | --- |
| 玩家取得星核 | `take_core` | 切换目标并重规划 |
| `ward_charm` 清除标记 | `capture_carrier` | 拒绝并重规划 |
| 人物位置变化 | 移动、标记或抓捕 | 重新校验前置条件 |

闸门状态（`locked → open`）仍会递增世界版本 —— 这是保守做法，代价只是玩家开锁那一步多一次重规划；但重规划的结果与之前相同，因为对手动作里没有任何一条读闸门。铜钥匙**不会**让 `capture_carrier` 失效：抓捕只看「已标记 + 同室」。

重量、灯火、随机事件、回合和终局判断都留在 Prolog。领域只使用 `:strips` 与 `:typing`。

## 复现

在 Python 3.11 环境中安装 `pyperplan==2.1` 后，从仓库根目录运行：

```powershell
python -m pip install pyperplan==2.1
python -m unittest discover -s tests/pddl -v
python pddl_cases/tools/verify_reference.py
python pddl_cases/tools/timeline_runner.py
```

`tools/verify_reference.py` 用 Pyperplan 的 BFS 为三个独立问题求解并逐步重放。它检查动作的每一步前置条件、目标、六动作覆盖、两个对手参与，以及玩家抢先取得星核、使用 `ward_charm` 后缓存动作会失效。它还反向锁死一条不变量：把快照里的闸门改成未封锁，`capture_carrier` 仍然可执行（抓捕与闸门无关）。已验证的样例计划保存在本目录的 `*.plan.txt`，分别有 12、4 和 6 个动作。该验证脚本不生成 `.soln` 文件。存在多条合法的最短移动路线，因此 Pyperplan 可能输出不同的动作交错顺序。样例按对应问题重放后达到目标。

## 连续三角色回合演示

执行 `python pddl_cases/tools/timeline_runner.py` 会从唯一的开局状态分别产生三条连续追踪。每个有效玩家命令耗费一回合和一点灯火，演示关闭 20% 穿堂风以保持可复现。`lamp_oil` 在扣除行动灯火后恢复 4 点，最高 12。`look`、`map`、`status`、`inventory`、`instructions` 和非法命令都不推进对手。已运行的完整输出见 [timeline_trace.txt](./timeline_trace.txt)。

两个快速路线使用完全相同的玩家序列。玩家依次在入口拿钥匙、到中庭拿灯油、到天文室拿星核、经长廊到闸门、用钥匙开门并 `escape`。物品重量为钥匙 1、灯油 1、星核 2，恰好达到容量 4。`escape` 在这份学习演示中先于对手响应检查，符合“满足条件即可逃离”的明确时序假设。

| 追踪 | race 共享回合策略 | 取得星核前的实际位置 | 结果 |
| --- | --- | --- | --- |
| `guard_first_fast` | 守夜人先沿最短路到闸门，随后盗影推进 | 盗影在库房，守夜人在闸门 | 守夜人第 4 回合就占住闸门，玩家第 7 回合才进来，盗影来不及贴上；玩家开锁后逃离（`won`）。 |
| `race_balanced_fast` | 两个盗影推进槽位后给守夜人一个槽位，再循环 | 盗影在天文室，守夜人在中庭 | 盗影当场标记，守夜人从天文室一路追到闸门，正好与玩家同时抵达；`escape` 不消耗回合，玩家先走掉（`won`）。 |
| `guard_first_slow` | 与第一条相同 | 玩家在中庭使用灯油并额外绕行两步，使取得星核晚三回合 | 盗影标记，守夜人早已守在闸门；玩家进门即被抓（`lost_captured`）。 |
| `charm_warded` | 与第一条相同 | 入口取钥匙后直接东进长廊取护符并用掉，随后北上取核、直线冲闸门；**不捡灯油** | 玩家在闸门与守夜人同处一室仍安然开锁撤离（`won`，余 1 灯火）。 |

**护符这一条是对照组，不是凑数。** 前三条追踪里两条 `lost_captured` 都是空手硬闯闸门得的：
玩家只有在闸门停一回合开锁，而守夜人守在闸门时「同室 + 持核」即击杀，这两条如实记录了
不备护符的代价。`charm_warded` 用同样的 guard-first 调度、同样不带任何妥协，只因为在
长廊用掉了护符，就在守夜人眼皮底下开锁走人。

护符在 PDDL 里**没有对应谓词**，这是刻意的：它改变的是「守夜人是否把这个人当目标」，
而不是世界状态。模拟器里的做法是在规则层短路 `kill_carrier`（`charm_active` 时根本不
查询它是否可执行），同时把守夜人 recover 阶段的目标从 `captured` 撤成 `warden_at_gate`。
给 domain 加一个 `charmed` 谓词会让动作表凭空多出一条没有意义的动作 —— 正是这一轮
刚删掉 `mark_carrier` 时想要避免的那类东西。

容量上值得注意：背包 4，钥匙 1 + 护符 1 + 星核 2 刚好满，而星核拿起后不能放下，
所以这条路线无法携带灯油。护符换掉的正是「为了省灯火而绕路捡油」那一圈。

三条追踪合起来说明一件事：**守夜人不需要封门也能赢**。`guard_first_fast` 里它占了门却抓不到人（标记没成立），`guard_first_slow` 里它同样占着门却抓到了人（标记成立）—— 决定胜负的是「有没有被贴上」，不是「门有没有被锁」。

对手选择不读取后续脚本。每个响应先把当前玩家、盗影、守夜人、阶段、星核、闸门和标记状态序列化为新的 PDDL 问题，并保留当前阶段的 PDDL 目标，再使用实际领域模型将候选动作接地并验证。PDDL 动作的效果也由该接地动作应用。调度的优先级是示范层逻辑，与 Pyperplan 对独立问题执行的 BFS 搜索分开。恢复阶段的优先级是抓捕、同处时立即标记、守夜人朝出口移动、盗影根据当前地图到闸门的下一跳预测拦截。标记已成立时，守夜人会向预测拦截点移动或在该点等待。守夜人移动时会说明它和玩家到出口的当前距离，供判断是否赶得上。

因为没有封门动作，玩家用 `brass_key` 开锁只影响自己能不能走，不会引出任何对手响应 —— 这份演示里不存在「开锁后被重新封锁」的情况。

## 边界

参考没有把“守夜人先到闸门”添加成 `secure_core` 的人为顺序条件。默认目标同时要求 `core_secured` 和守夜人在闸门，不过若游戏终局在 `core_secured` 时立即结束，守夜人可能还未到达。该时序和玩家逃离路线需要由甲、丙联调确认。

`exit` 静态事实指定 `gatehouse`，`vault_room` 指定 `vault`。接口更改时，团队需要同步更新领域、问题、状态序列化、动作校验和测试。
