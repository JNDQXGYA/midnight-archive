# 星烛档案馆：午夜失窃

JC4002 Knowledge Representation 四人小组项目。项目目标是使用 SWI-Prolog 开发文字冒险游戏，并通过 PDDL 与 Pyperplan 驱动两名具有不同职责、能够动态改变目标并协作的对手。

> **仓库必须保持私有。** 本仓库用于课程小组内部协作，不得向其他小组或课程外人员分享代码、报告、运行记录或作业材料。正式代码、形式化内容与报告由小组成员共同实现、验证和解释。

## 当前状态

四条线已完成并联调：Prolog 游戏核心与动态知识库、PDDL 领域与三套规划测试、Pyperplan 运行时集成与容错、文字界面与验收测试。

- `start.` 可从头玩到通关，`start(Seed, Commands)` 用于生成可复现的运行记录；
- `transcript.txt` 是九房间图下的真实通关记录（9 回合，盗影与守夜人全程按 PDDL 计划行动，
  剩余灯火 3）；报告描述的就是这套规则；
- `acceptance_tests/` 的 25 项界面与端到端验收、`tests/` 的七套集成测试（含 v2 玩法 19 条）、
  `tests/pddl/` 的 8 条 PDDL 参考模型用例均通过。

仍需完成：`report.pdf`、10 分钟展示材料、非 Windows 环境测试与最终 ZIP 打包。

## 成员与职责

| 成员 | 主责 | 主要文件所有权 |
|---|---|---|
| 甲 | Prolog 核心、动态知识库、玩家规则与胜负条件 | `midnight_archive.pl`、`world.pl`、`game_state.pl`、`player_actions.pl` |
| 乙 | PDDL 领域、默认与演化目标、对手协作及规划测试 | `adversary_domain.pddl`、`adversary_problem.pddl`、`pddl_cases/` |
| 丙 | Pyperplan 集成、动作校验、计划失效、重规划与容错 | `planner_bridge.pl`、`adversary_execution.pl`、`pyperplan_runner.pl`、`config.pl` |
| 丁 | 文字界面、剧情内容、验收测试、通关记录、报告与展示 | `ui.pl`、`content.pl`、`acceptance_tests/`、`docs/`、`transcript.txt` |

所有成员都需要为自己的模块添加测试、提供报告技术说明、参与联调并准备口头问答。个人不得直接覆盖他人拥有的文件；跨模块修改必须通过 Pull Request 与文件负责人协商。

## 技术环境

全组统一使用：

- SWI-Prolog **11.0.0 stable**；
- Python **3.11.x**；
- Pyperplan **2.1**；
- PDDL 1.2 的 STRIPS＋typing 子集；
- UTF-8 编码与 LF 换行；
- Pyperplan 默认搜索配置。

不使用数值流、条件效果、否定前置条件、动作代价或时间动作。若教学机器无法支持统一版本，必须由全组共同决定调整，并在调整之后重新执行全部测试。

## PDDL 模型与测试

乙负责的领域模型位于 `adversary_domain.pddl`，默认开局问题位于 `adversary_problem.pddl`。从仓库根目录执行以下命令可验证默认、目标变化与协作场景：

```powershell
python -m unittest discover -s tests/pddl -v
python pddl_cases/tools/verify_reference.py
```

具体动作语义、样例计划、连续回合演示与甲、丙联调接口见 [pddl_cases/README.md](pddl_cases/README.md)。

## 项目结构

```text
midnight-archive/
├── .gitattributes
├── .gitignore
├── README.md
├── requirements.txt
├── midnight_archive.pl          # start/0、start/1 与主流程
├── world.pl                     # 静态地图、物品属性与初始世界
├── game_state.pl                # 动态知识库与状态修改 API
├── player_actions.pl            # 玩家命令、回合、算术、随机性与胜负
├── adversary_domain.pddl        # 对手领域模型
├── adversary_problem.pddl       # 游戏开始时的默认问题
├── planner_bridge.pl            # Prolog 状态转 PDDL、规划调用与计划缓存
├── adversary_execution.pl       # 动作校验、执行、失效检测、重规划与回退
├── pyperplan_runner.pl          # 课程提供的规划器调用起始代码
├── config.pl                    # 可提交的公共配置
├── ui.pl                        # 地图、状态与事件输出
├── content.pl                   # 房间、物品与剧情文本
├── pddl_cases/                  # 乙的规划测试、样例计划与说明
│   ├── tools/                   # 独立验证与连续回合演示脚本
│   └── README.md                # PDDL 模型、复现与联调说明
├── tests/
│   ├── unit/                    # Prolog 单元测试
│   ├── integration/             # 规划器与游戏集成测试
│   ├── fixtures/                # 固定状态、输入与预期输出
│   └── pddl/                    # 乙的 PDDL 模型测试
├── docs/
│   └── assets/                  # 报告地图、流程图与展示材料
├── runtime/                     # 本地动态问题与计划文件，不提交生成物
├── transcript.txt               # 最终成功通关记录
└── report.pdf                   # 最终报告
```

## 环境安装

### 1. 安装 SWI-Prolog

安装 SWI-Prolog 11.0.0，并确保命令行可以执行：

```bash
swipl --version
```

官方下载页面：<https://www.swi-prolog.org/download/stable>

### 2. 创建 Python 环境

Windows PowerShell：

```powershell
py -3.11 -m venv .venv
.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
pyperplan --help
```

macOS／Linux：

```bash
python3.11 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
pyperplan --help
```

Pyperplan 的项目页面：<https://pypi.org/project/pyperplan/2.1/>

### 3. 配置规划器

公共配置放入 `config.pl`，本机路径放入 `config.local.pl`。不得把个人用户名、绝对路径或账号信息写进公共文件。

规划器位置优先从本机环境变量 `PYPERPLAN_EXE` 或 `config.local.pl` 获取；具体实现由丙负责。所有代码中的项目路径使用相对路径，不得依赖某一台电脑的目录结构。

### 4. 运行游戏

统一从项目根目录启动：

```bash
swipl
```

```prolog
?- [midnight_archive].
?- start.
```

也可用命令列表运行非交互路线（穿堂风仍按正常规则随机发生）：

```prolog
?- start(2, [take(brass_key), go(e), go(e), take(star_core),
             go(s), go(s), unlock, escape, escape]).
```

`transcript.txt` 就是这条命令的输出：九回合通关，剩余灯火 3。

**四个入口走的是同一套玩法**（九房间图 `t_v2` + 两个对手各自执行）：

| 入口 | 用途 |
|---|---|
| `start.` / `start(Seed).` | 交互玩，打印命令表；种子决定穿堂风与对手起点抖动 |
| `start(Commands).` / `start(Seed, Commands).` | 非交互，录通关记录与回归 |
| `start_on(Template).` / `start_on(Template, Seed, Commands).` | 指定九房间模板（`t_v2` / `t_v2b` / `t_v2e` / `t_v2f` / `t_v2g` / `t_v2h`），演示「一图一条线」时用 |
| `start_web.` | 浏览器界面，九房间随机图（每局不同，作为扩展展示） |

`start_v2r.` 是九房间随机图的终端入口；`reset_game(fixed)` / `reset_game(random)`
保留给七房间旧玩法的回归测试，**不是评分入口**。

确定性胜负回归使用 `tests/integration/t_playthrough.pl`；该测试仅关闭随机穿堂风，
规划器、对手执行和真实知识库写回均使用正式实现。

## 已冻结的首版游戏约定

- 每局按种子从七套布局模板里随机选一套（规则排 / 阶梯 / L 形 / 回字 / 塔形 / 十字 / 之字），再把七个房间名随机映射到坐标点上。
- `entrance` 固定在地图左上角的边缘位置，玩家固定从 `entrance` 出发；星核固定生成在 `observatory`。
- 盗影、守夜人以及钥匙、灯油、护符的起点每局随机，互不重叠。
- 玩家取得 `observatory` 中的 `star_core`，再从 `gatehouse` 撤离。
- 盗影的目标是抢先取得星核并送回库房；守夜人的目标是前往 `gatehouse` 驻守。
- 玩家取得星核后，阶段由 `race` 改为 `recover`，对手目标改为封锁出口、标记携带者并协作抓捕。
- 玩家可使用 `ward_charm` 清除标记，使用 `brass_key` 打开或解除闸门封锁。
- 初始灯火为 12、上限为 12，物品栏容量为 4；`lamp_oil` 恢复 4 点灯火。
- 每个有效消耗回合有 20% 概率出现穿堂风，额外消耗 1 点灯火。
- 上述平衡数值只能通过全组联调共同修改。

详细接口以全组确认的设计规约为准。任何状态谓词、PDDL 动作名、目标或文件职责变更，都必须同步修改相关模块和测试。

## 分支与协作流程

默认分支为 `main`，四名成员分别使用：

- 甲：`feature/core-kb`
- 乙：`feature/pddl-adversaries`
- 丙：`feature/planner-integration`
- 丁：`feature/ui-docs`

工作流程：

1. 开始工作前执行 `git switch main && git pull`。
2. 从最新 `main` 创建或更新自己的功能分支。
3. 小步提交，提交信息使用 `feat:`、`fix:`、`test:`、`docs:` 或 `refactor:` 前缀。
4. 推送功能分支并创建 Pull Request，不自审后直接合并。
5. 至少一名组员审查；涉及共享接口时，所有受影响模块负责人都要确认。
6. 合并后删除已经完成的远端功能分支，并同步本地 `main`。
7. 禁止向 `main` 强制推送，禁止提交本机环境、账号信息或生成中的临时计划文件。

建议 Issue 标签：`core`、`pddl`、`planner`、`ui`、`testing`、`docs`、`integration`。

## 联调节点

1. **M0：环境一致**——四人都能运行 SWI-Prolog 与 Pyperplan，并加载项目骨架。
2. **M1：独立模块**——玩家核心、PDDL 测试、模拟状态集成和模拟界面分别可演示。
3. **M2：完整闭环**——从 `start.` 开始，能够实际产生一次胜利和一次失败。
4. **M3：评分功能**——目标变化、对手协作、非法动作拒绝、无解回退和动态重规划全部通过测试。
5. **M4：交付冻结**——停止新增功能，完成跨平台测试、通关记录、报告、展示与 ZIP 检查。

## 最终提交检查

最终课程提交与 GitHub 开发仓库分开处理。提交前共同检查：

- ZIP 文件名符合 `JC4002-[PROGRAMME]-Group-[GROUP NO].zip`；
- 包含游戏代码、领域文件、默认问题文件、`transcript.txt` 和 `report.pdf`；
- `start.` 能启动游戏并打印命令；
- 成功通关记录来自真实运行；
- 口头展示准备胜利与失败两条路线；
- 报告不超过 3000 词，并符合课程排版与引用要求；
- 不提交 `.venv`、本机配置、缓存、陈旧 `.soln` 或其他临时文件。
