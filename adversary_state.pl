/*  adversary_state.pl -- 丙与甲知识库之间的连接层。负责人：丙。
 *
 *  甲已经提供了 legal_state_snapshot/1、current_goal/1、world_version/1 和
 *  一组 set_* 谓词，但还没有 apply_adversary_action/1（分工方案里约定由甲提供）。
 *  这一层先把缺口补上：
 *
 *    - 把快照喂给执行层，拿到"新原子集合"，再把差量同步回甲的知识库；
 *    - 同步过程中**不**递增 world_version。对手自己的动作不该让计划缓存失效，
 *      缓存计划由执行层 advance_plan/2 推进（见 INTERFACE.md 1.4）。
 *
 *  同步完会重新取一次快照做自检（sync_check）。对不上就抛异常——这样甲以后
 *  改了状态表示，会立刻炸在测试里，而不是悄悄让对手行为错乱。
 *
 *  如果甲之后实现了 apply_adversary_action/1，这个模块里
 *  apply_atoms/2 就是他那份实现的等价物，可以直接替换。
 */

:- module(adversary_state,
          [ snapshot_atoms/1
          , current_goal_atoms/1
          , adversary_turn/1
          , turn_for/2
          , turn_for/3
          , apply_adversary_action/1
          , apply_atoms/2
          , world_state/1
          ]).

:- use_module(library(lists)).
:- use_module(game_state).
:- use_module(world).
:- use_module(planner_bridge).
:- use_module(adversary_execution).

% ---------------------------------------------------------------------------
% 顶层：跑一个对手回合
% ---------------------------------------------------------------------------

%% adversary_turn(-Events) is det.
%  从甲的知识库取快照 → 求解/用缓存 → 执行一步 → 把结果写回甲的知识库。
adversary_turn(Events) :-
    % 每局第一次对手行动（turn = 1）时清掉"规划器不可用"的播报标记，
    % 这样同一个 swipl 进程里连开两局，两局各自都会提示一次。
    (   game_state:turn(1)
    ->  adversary_execution:reset_planner_marks
    ;   true
    ),
    game_state:legal_state_snapshot(Atoms0),
    game_state:current_goal(Goal),
    game_state:world_version(Version),
    fallback_target_(Atoms0, Target),
    adversary_execution:adversary_turn(
        Atoms0,
        [ version(Version),
          goal(Goal),
          fallback_target(Target),
          solver(adversary_state:solve_with(Goal))
        ],
        Events, Atoms1),
    apply_atoms(Atoms0, Atoms1).

%% turn_for(+Goal, -Events) is det.
%  v2 用：只给「某一个对手的目标」，让同一套求解器算出只含它自己动作的计划。
%  缓存键里带目标哈希（adversary_execution:goal_key_/2），所以盗影和守夜人
%  各自持有各自的剩余计划，互不覆盖，也不需要再串行。
turn_for(Goal, Events) :-
    turn_for(Goal, [], Events).

%% turn_for(+Goal, +Options, -Events) is det.
%  Options 目前只认 fallback_target(+Room)：v2 里两个对手的回退方向不同
%  （盗影回库房、守夜人回闸门），不能再共用 v1 那个「谁拿到核就追谁」的推断。
turn_for(Goal, Options, Events) :-
    game_state:legal_state_snapshot(Atoms0),
    game_state:world_version(Version),
    (   opt_target_(Options, Given)
    ->  Target = Given
    ;   fallback_target_(Atoms0, Target)
    ),
    (   opt_agent_(Options, A)
    ->  Agent = A
    ;   Agent = any
    ),
    % PDDL 的 :goal 只能写谓词，不能写动作名。盗影/守夜人的目标里有的就是
    % 动作本身（grapple_player / kill_carrier / kill_thief / guard_gate），
    % 直接渲染进去 pyperplan 会报 "unknown predicate grapple_player"。
    % 这里把它们翻译成「执行完那个动作之后世界该出现的事实」再求解 ——
    % 解出的计划末步自然就是那个动作。
    goal_form_(Goal, PlanGoal),
    adversary_execution:adversary_turn(
        Atoms0,
        [ version(Version),
          goal(PlanGoal),
          agent(Agent),
          fallback_target(Target),
          solver(adversary_state:solve_with(PlanGoal))
        ],
        Events, Atoms1),
    apply_atoms(Atoms0, Atoms1).

%% goal_form_(+Goal,-PlanGoal) is det.
%  动作目标 -> 效果事实。已经是事实的（thief_at/warden_at/core_secured）原样保留。
goal_form_([], []) :- !.
goal_form_([G|Rest], [P|RestP]) :-
    goal_form_atom_(G, P),
    goal_form_(Rest, RestP).

% ---------------------------------------------------------------------------
% 动作名 -> 该动作执行后世界中成立的事实
%
% PDDL 的 :goal 只能写谓词，写动作名 pyperplan 会当场抛
%   SemanticError: unknown predicate <name> in goal definition
% 而这里一旦抛出去，整条链路（turn_for → adversary_turn）就被上层
% catch 成"这回合对手不动"，日志里只剩一行 enemy_wait。所以这张表
% 必须覆盖 npc_v2 能产出的**全部**动作目标，不能有漏网。
%
% 映射规则：取 adversary_domain.pddl 里该动作 :effect 中"玩家/对手可观察"
% 的那一个原子。效果为空的动作（guard_gate）不能用效果映射，见下面那条。
% ---------------------------------------------------------------------------

% 盗影缠人：效果是 (not carrier_free) 与 thief_weary。选 thief_weary ——
% 它是加性事实，能作为搜索目标；而 carrier_free 的"消失"在 STRIPS 里
% 没法写成目标（前置不收 not，目标下标量原子只能用正的）。
goal_form_atom_(grapple_player(_), thief_weary).

% 守夜人抓玩家：效果落 captured（同时 core_recovered）。
goal_form_atom_(kill_carrier(_), captured).

% 守夜人抓盗影：效果落 thief_killed（盗影出局），星核掉回地上。
goal_form_atom_(kill_thief(_), thief_killed).

% 守夜人驻守闸门：**效果是空的**（原地不动就是它的全部含义），所以
% 不能像上面那样映射到效果原子 —— 拿一个没有动作能制造的事实当目标，
% 规划器只会报无解。这里改成「站到闸门」，由 move_warden 制造。
% 这与 npc_v2:warden_goal/1 第 4 条自己就在做的事完全一致（那里也
% 明确写了"不能用动作名当目标"），只是从 npc_v2 走进来的路径漏了这一层。
goal_form_atom_(guard_gate(_), warden_at(Exit)) :-
    world:exit_location(Exit),
    !.
goal_form_atom_(guard_gate(_), exit_unsealed).

% 盗影就地守住赃物：同样是"原地不动"，映射为「留在它此刻站的房间」，
% 规划器给出空计划，值守时长由脚本层计数器负责。
goal_form_atom_(guard_core, warden_at(Room)) :-
    game_state:adversary_at(warden, Room),
    !.
goal_form_atom_(guard_core, warden_guarding).

% 其余（已经是事实的谓词）原样透传。
goal_form_atom_(G, G).

opt_target_([fallback_target(T)|_], T) :- !.
opt_target_([_|Rest], T) :- opt_target_(Rest, T).

opt_agent_([agent(A)|_], A) :- !.
opt_agent_([_|Rest], A) :- opt_agent_(Rest, A).

%% snapshot_atoms(-Atoms) is det.
snapshot_atoms(Atoms) :-
    game_state:legal_state_snapshot(Atoms).

%% current_goal_atoms(-Goal) is det.
current_goal_atoms(Goal) :-
    game_state:current_goal(Goal).

%% world_state(-Atoms) is det.
%  调试用：一次拿到快照、目标、版本。
world_state(state(Atoms, Goal, Version)) :-
    game_state:legal_state_snapshot(Atoms),
    game_state:current_goal(Goal),
    game_state:world_version(Version).

% ---------------------------------------------------------------------------
% 求解
% ---------------------------------------------------------------------------

solve_with(Goal, Atoms, Outcome) :-
    spec_from_atoms(Atoms, Goal, Spec),
    game_state:world_version(Version),
    planner_bridge:solve_problem(Spec, [version(Version)], Outcome).

spec_from_atoms(Atoms, Goal, Spec) :-
    world:all_locations(Locations),
    game_state:world_version(Version),
    atomic_list_concat(['adversary_', Version], Name),
    Spec = spec(Name, midnight_archive_adversaries,
                [ location-Locations ],
                Atoms,
                Goal).

% ---------------------------------------------------------------------------
% 写回：只同步差量，不动 world_version
% ---------------------------------------------------------------------------

%% apply_adversary_action(+Action) is det.
%  给甲用的接口：把一个对手动作应用到真实状态上（会先校验合法性）。
apply_adversary_action(Action) :-
    game_state:legal_state_snapshot(Atoms0),
    (   adversary_execution:legal_action(Atoms0, Action)
    ->  true
    ;   throw(error(illegal_action(Action), apply_adversary_action/1))
    ),
    adversary_execution:apply_action(Atoms0, Action, Atoms1),
    apply_atoms(Atoms0, Atoms1).

%% apply_atoms(+Old,+New) is det.
apply_atoms(Old, New) :-
    subtract(New, Old, Added),
    subtract(Old, New, Removed),
    forall(member(A, Removed), remove_atom_(A)),
    forall(member(A, Added), add_atom_(A)),
    game_state:legal_state_snapshot(Actual),
    % 自检只比"写回驱动"的原子。derived_atom_/1 列出的那些是快照每次
    % 按真实状态重新推导出来的（warden_at_gate 看守夜人在不在闸门），
    % 根本不由 apply_action 的效果产生 —— 拿它们参与等值比较必然对不上：
    % 守夜人一走进闸门，Actual 里凭空多出 warden_at_gate，New 里没有，
    % 于是抛 world_sync_mismatch，上层把它当成"对手这回合不动"。
    % adversary_domain.pddl 里那句注释（"warden_at_gate 由脚本层每次推导，
    % 不进效果"）就是这个道理，只是自检这一层漏了。
    exclude(derived_atom_, Actual, ActualDriven),
    exclude(derived_atom_, New, NewDriven),
    sort(ActualDriven, SortedActual),
    sort(NewDriven, SortedNew),
    (   SortedActual == SortedNew
    ->  true
    ;   throw(error(world_sync_mismatch(expected(SortedNew),
                                         actual(SortedActual)),
                    apply_atoms/2))
    ).

%% derived_atom_(-Atom) is semidet.
%  由快照推导、不由动作效果产生的原子。修改 game_state 的快照推导时，
%  这里要同步加。
derived_atom_(warden_at_gate).
% --- 删除 ---------------------------------------------------------------

% 位置类原子成对出现，删旧的由加新的（set_adversary_location）覆盖，这里跳过。
remove_atom_(thief_at(_)) :- !.
remove_atom_(warden_at(_)) :- !.

remove_atom_(core_at(Room)) :-
    !,
    retract(game_state:at(star_core, Room)).

remove_atom_(thief_holds_core) :-
    !,
    retractall(game_state:enemy_holding(thief, star_core)).

remove_atom_(player_has_core) :-
    !,
    game_state:inventory(Items0),
    delete(Items0, star_core, Items),
    retractall(game_state:inventory(_)),
    assertz(game_state:inventory(Items)).

% 闸门与标记是"状态机赋值"，由对应的新增原子覆盖。
remove_atom_(exit_unsealed) :- !.
remove_atom_(carrier_unmarked) :- !.
remove_atom_(carrier_marked) :- !.

% 对手自身的状态原子：由 npc_v2 的脚本层标记决定，不是 game_state 的事实。
% 效果里删掉它们只是为了让「下一步的前置」失效，真实状态由脚本层维护，
% 这里什么都不用做 —— 但**必须**有子句，否则 apply_atoms 会抛
% unhandled_removed_atom，异常又被 turn_for 的 catch 吞掉，
% 症状是「盗影整回合不动」，极难定位。
remove_atom_(carrier_free) :- !.
remove_atom_(thief_alive) :- !.
remove_atom_(thief_weary) :- !.
remove_atom_(thief_killed) :- !.
remove_atom_(warden_at_gate) :- !.
remove_atom_(warden_guarding) :- !.
remove_atom_(warden_not_guarding) :- !.
remove_atom_(core_on_floor) :- !.

% 阶段由甲在玩家动作里切换，对手不碰。
remove_atom_(phase_race) :- !.
remove_atom_(phase_recover) :- !.

remove_atom_(Atom) :-
    throw(error(unhandled_removed_atom(Atom), apply_atoms/2)).

% --- 新增 ---------------------------------------------------------------

add_atom_(thief_at(Room)) :-
    !,
    game_state:set_adversary_location(thief, Room).

add_atom_(warden_at(Room)) :-
    !,
    game_state:set_adversary_location(warden, Room).

add_atom_(thief_holds_core) :-
    !,
    assertz(game_state:enemy_holding(thief, star_core)).

add_atom_(core_secured) :-
    !,
    assertz(game_state:core_secured).

add_atom_(core_recovered) :-
    !,
    assertz(game_state:core_recovered).

add_atom_(captured) :-
    !,
    assertz(game_state:captured).

% 对手的领域里没有"解除封锁"的动作，正常不会出现；万一出现，按 open 处理，
% 因为快照里 open 与 locked 都映射成 exit_unsealed，自洽。
add_atom_(exit_unsealed) :-
    !,
    retractall(game_state:gate_state(_)),
    assertz(game_state:gate_state(open)).

add_atom_(carrier_marked) :-
    !,
    retractall(game_state:carrier_status(_)),
    assertz(game_state:carrier_status(marked)).

add_atom_(carrier_unmarked) :-
    !,
    retractall(game_state:carrier_status(_)),
    assertz(game_state:carrier_status(unmarked)).

% 缠住玩家：这是 PDDL 动作真正要落地的效果部分。
% 玩家下一回合被定身 1 回合、盗影自己虚弱 2 回合，都由 npc_v2 的计数器承担
% （与脚本层 maybe_grapple_/1 走同一套计数），这里只负责把「本局这一手用掉了」
% 这件事记下来：使 carrier_free 在下一回合的快照里消失。
add_atom_(thief_weary) :-
    !,
    catch(npc_v2:grapple_effect, _, true).

% 击杀盗影：出局 + 星核掉在原地。npc_v2:kill_thief/1 已经封装了这两件事。
add_atom_(thief_killed) :-
    !,
    catch(npc_v2:kill_thief_by_warden, _, true).

add_atom_(core_on_floor) :- !.

% carrier_free_used 是 carrier_free 的「已用掉」对应物：真实状态里由
% npc_v2:grappled_once_/0 承载，快照每次重新推导，这里不需要写回。
% 但必须给一个子句，否则 apply_atoms 抛 unhandled_added_atom。
add_atom_(carrier_free_used) :- !.

% 守夜人站在闸门 / 正在驻守：这两种是它自己的状态，由 npc_v2 记录，
% 世界快照每次重新算，这里不需要写回。
add_atom_(warden_at_gate) :- !.
add_atom_(warden_guarding) :- !.
add_atom_(warden_not_guarding) :- !.
add_atom_(thief_alive) :- !.

add_atom_(Atom) :-
    throw(error(unhandled_added_atom(Atom), apply_atoms/2)).

% ---------------------------------------------------------------------------
% 工具
% ---------------------------------------------------------------------------

% 回退时朝哪走：recover 追玩家，race 去星核所在房间，都没有就回库房。
fallback_target_(Atoms, Target) :-
    (   memberchk(phase_recover, Atoms),
        memberchk(player_at(Target), Atoms)
    ->  true
    ;   memberchk(core_at(Target), Atoms)
    ->  true
    ;   world:vault_location(Target)
    ->  true
    ;   Target = none
    ).
