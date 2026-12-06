/*  adversary_execution.pl -- 动作校验、一步执行、失效重规划与回退。负责人：丙。
 *
 *  设计上的两个原则：
 *
 *  1. 校验是"纯"的。legal_action/2 只读世界快照，不改任何状态；改状态只发生在
 *     apply_action/3 里。这样"计划里的动作在当前世界是否合法"可以反复问、
 *     可以单独测试，也可以拿来跑回归。
 *
 *  2. 世界以"原子列表"表示。快照由甲提供（见 INTERFACE.md 第 1 节），
 *     这里不直接读甲的知识库，也不直接写：调用方拿 apply_action/3 算出的新
 *     原子列表去更新真实状态。
 *
 *  前置条件表与 PDDL 领域必须一致。乙改了 domain 的某个前置条件，这里要同步改，
 *  这是"运行时校验"的代价，也是报告里要说明的取舍（见 INTERFACE.md 第 2 节）。
 */

:- module(adversary_execution,
          [ legal_action/2
          , missing_preconditions/3
          , apply_action/3
          , simulate_plan/3
          , adversary_turn/4
          , fallback_action/3
          , preconditions/2
          , effect/3
          , distances/3
          , reset_planner_marks/0
          ]).

:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(planner_bridge).

:- dynamic last_planner_error_/1.

% 同一种规划器错误（通常是"找不到 pyperplan"）只播报一次，
% 不然一局会刷十遍。拿到计划后清空，所以"好了又坏"会重新提示。

% ---------------------------------------------------------------------------
% 动作模型（必须与 adversary_domain.pddl 保持一致）
% ---------------------------------------------------------------------------

preconditions(move_thief(From, To),
              [ thief_alive, thief_at(From), link(From, To) ]).

preconditions(move_warden(From, To),
              [ warden_at(From), link(From, To) ]).

preconditions(take_core(Loc),
              [ phase_race, thief_alive, thief_at(Loc), core_at(Loc),
                core_on_floor ]).

preconditions(secure_core(Loc),
              [ phase_race, thief_at(Loc), thief_holds_core, vault_room(Loc) ]).

% 缠人：与 npc_v2:note_player_command/1 的判定一一对应。
% 「这一回合做了不移动的事」是回合内动作，STRIPS 表达不了，所以放在脚本层判；
% domain 里表达的是「同室 + 持核 + 这一局还没缠过」。
preconditions(grapple_player(Loc),
              [ phase_recover, thief_alive, thief_at(Loc),
                player_at(Loc), player_has_core, carrier_free ]).

% 守夜人驻守闸门：星核还在地上（没人拿走）时才成立。
preconditions(guard_gate(Loc),
              [ core_on_floor, warden_at(Loc), exit(Loc) ]).

% 击杀盗影后就地驻守。前置用 warden_not_guarding 而不是 (not ...)：
% pyperplan 不接受前置里的 not，执行层跟着 domain 用成对原子。
preconditions(guard_core,
              [ thief_killed, core_on_floor, warden_not_guarding ]).

% 击杀持核的玩家：同室 + 他拿着核，不需要任何前置标记。
preconditions(kill_carrier(Loc),
              [ phase_recover, warden_at(Loc), player_at(Loc),
                player_has_core ]).

% 击杀持核的盗影：同室 + 它拿着核。
preconditions(kill_thief(Loc),
              [ thief_alive, thief_holds_core, thief_at(Loc), warden_at(Loc) ]).

% effect(Action, Added, Deleted)
% Deleted 的元素是 del(Atom) 或 del_all(Functor)，后者用于"状态机赋值"，
% 例如 carrier_free 被用掉时要删掉、thief_weary 要覆盖旧的虚弱计时。
% 这块必须和 adversary_domain.pddl 逐条对应，改动要同步。
effect(move_thief(From, To),
       [ thief_at(To) ], [ del(thief_at(From)) ]).

effect(move_warden(From, To),
       [ warden_at(To) ], [ del(warden_at(From)) ]).

effect(take_core(Loc),
       [ thief_holds_core ], [ del(core_at(Loc)), del(core_on_floor) ]).

effect(secure_core(_Loc),
       [ core_secured ], [ del(thief_holds_core) ]).

effect(grapple_player(_Loc),
       [ thief_weary ], [ del(carrier_free) ]).

% guard_gate 是「原地不动」，世界状态里没有它能改的东西：
% warden_at_gate 由快照按「是否站在闸门」推导，warden_guarding 由脚本层维护。
% 加一个空效果是为了让执行层认这个动作名（否则 apply_action 抛 no_effect_for）。
effect(guard_gate(_Loc), [], []).

effect(guard_core,
       [ warden_guarding ], [ del(warden_not_guarding) ]).

effect(kill_carrier(_Loc),
       [ captured, core_recovered ], [ del(player_has_core) ]).

effect(kill_thief(Loc),
       [ thief_killed, core_at(Loc), core_on_floor ],
       [ del(thief_holds_core), del(thief_alive) ]).

% ---------------------------------------------------------------------------
% 动作归属
%
%  两个对手各自求解，但 domain 是共用的 —— 规划器手里的动作没有「谁来做」
%  的标记。于是守夜人为了达成 thief_killed，会把盗影自己移动过去凑同室
%  （计划里出现一串 move_thief）。语法合法，语义是错的。
%
%  这里给每个动作标上执行者，执行与校验时按 agent 过滤，
%  从根上杜绝「守夜人指挥盗影」这类串角色。
% ---------------------------------------------------------------------------

action_agent(move_thief(_, _), thief).
action_agent(take_core(_), thief).
action_agent(secure_core(_), thief).
action_agent(grapple_player(_), thief).

action_agent(move_warden(_, _), warden).
action_agent(guard_gate(_), warden).
action_agent(guard_core, warden).
action_agent(kill_carrier(_), warden).
action_agent(kill_thief(_), warden).

%% action_owned_by(+Agent,+Action) is semidet.
%  Agent = thief | warden | any（any 时不过滤，v1 的联合计划用）。
action_owned_by(any, _) :- !.
action_owned_by(Agent, Action) :-
    action_agent(Action, Agent).

% ---------------------------------------------------------------------------
% 校验
% ---------------------------------------------------------------------------

%% legal_action(+Atoms,+Agent,+Action) is semidet.
%  带执行者的版本：动作不属于该 Agent 时直接判非法。
legal_action(Atoms, Agent, Action) :-
    action_owned_by(Agent, Action),
    legal_action(Atoms, Action).

%% legal_action(+Atoms,+Action) is semidet.
%  注意：这里不能用 forall/2。forall 内部建立的绑定不会传出来，
%  findall(legal_action(Atoms,A), ...) 就会拿到一堆没实例化的动作项。
legal_action(Atoms, Action) :-
    preconditions(Action, Pre),
    preconditions_hold_(Pre, Atoms).

preconditions_hold_([], _).
preconditions_hold_([P|Ps], Atoms) :-
    member(P, Atoms),
    preconditions_hold_(Ps, Atoms).

%% missing_preconditions_for_(+Atoms,+Agent,+Action,-Missing) is det.
%  带 agent 的诊断：动作不属于该执行者时，直接报 not_owned_by(Agent)，
%  而不是「不缺任何原子」—— 后者会让日志看起来像世界状态出了问题。
missing_preconditions_for_(_Atoms, Agent, Action, [not_owned_by(Agent)]) :-
    \+ action_owned_by(Agent, Action),
    !.
missing_preconditions_for_(Atoms, _, Action, Missing) :-
    missing_preconditions(Atoms, Action, Missing).

%% missing_preconditions(+Atoms,+Action,-Missing) is det.
%  诊断用：告诉调用方到底缺哪个原子。演示出问题时，这条日志能一眼分清
%  是"设计参数不对"还是"桥接写错了"。
missing_preconditions(Atoms, Action, Missing) :-
    (   preconditions(Action, Pre)
    ->  exclude(atom_member_(Atoms), Pre, Missing)
    ;   Missing = [unknown_action(Action)]
    ).

atom_member_(Atoms, A) :- memberchk(A, Atoms).

% ---------------------------------------------------------------------------
% 应用
% ---------------------------------------------------------------------------

%% apply_action(+Atoms,+Action,-Atoms2) is det.
apply_action(Atoms0, Action, Atoms) :-
    (   effect(Action, Adds, Dels)
    ->  foldl(apply_del_, Dels, Atoms0, Atoms1),
        append(Adds, Atoms1, Atoms2),
        sort(Atoms2, Atoms)
    ;   throw(error(no_effect_for(Action), apply_action/3))
    ).

apply_del_(del(A), Atoms0, Atoms) :-
    delete(Atoms0, A, Atoms).
apply_del_(del_all(F), Atoms0, Atoms) :-
    exclude(has_functor_(F), Atoms0, Atoms).

has_functor_(F, Term) :-
    compound(Term),
    functor(Term, F1, 1),
    F1 == F.

%% simulate_plan(+Atoms,+Plan,-Atoms2) is det.
%  整条计划能不能在给定世界里走完；走不完就抛出带缺失原子的错误。
simulate_plan(Atoms0, Plan, Atoms) :-
    foldl(simulate_step_, Plan, Atoms0, Atoms).

simulate_step_(Action, Atoms0, Atoms) :-
    (   legal_action(Atoms0, Action)
    ->  apply_action(Atoms0, Action, Atoms)
    ;   missing_preconditions(Atoms0, Action, Missing),
        throw(error(illegal_action(Action, missing(Missing)),
                    context(simulate_plan/3, _)))
    ).

% ---------------------------------------------------------------------------
% 一回合的执行
% ---------------------------------------------------------------------------

%% adversary_turn(+Atoms,+Options,-Events,-Atoms2) is det.
%  Options:
%    version(+Int)            规划相关状态版本，默认 0
%    goal(+Atoms)             当前阶段的目标原子，用于缓存键
%    outcome(+Outcome)        直接给定求解结果（测试用）
%    solver(:Goal)            自定义求解器，按 call(Goal, Atoms, Outcome)
%    fallback_target(+Loc)    回退时朝哪个房间走
adversary_turn(Atoms0, Options, Events, Atoms) :-
    opt_(version, Options, 0, Version),
    opt_(goal, Options, [], Goal),
    opt_(agent, Options, any, Agent),
    goal_key_(Goal, Key),
    (   plan_cache_lookup(Version, Key, [Head|Tail]),
        legal_action(Atoms0, Agent, Head)
    ->  apply_action(Atoms0, Head, Atoms),
        plan_cache_store(Version, Key, Tail),
        Events = [enemy_action(Head)]
    ;   (   plan_cache_lookup(Version, Key, [StaleHead|_]),
            \+ legal_action(Atoms0, Agent, StaleHead)
        ->  plan_cache_clear,
            Prefix = [invalid_action(StaleHead), replan(stale_plan)]
        ;   Prefix = []
        ),
        replan_turn_(Atoms0, Options, Version, Key, Prefix, Events, Atoms)
    ).

replan_turn_(Atoms0, Options, Version, Key, Prefix, Events, Atoms) :-
    opt_(agent, Options, any, Agent),
    solve_(Atoms0, Options, Outcome),
    (   Outcome = plan([Head|Tail])
    ->  (   retractall(last_planner_error_(_)),
            legal_action(Atoms0, Agent, Head)
        ->  apply_action(Atoms0, Head, Atoms),
            plan_cache_store(Version, Key, Tail),
            append(Prefix, [enemy_action(Head)], Events)
        ;   missing_preconditions(Atoms0, Head, Missing),
            append(Prefix, [invalid_action(Head),
                            fallback(inconsistent_plan(Missing))], P1),
            fallback_turn_(Atoms0, Options, P1, Events, Atoms)
        )
    ;   Outcome = plan([])
    ->  Atoms = Atoms0,
        append(Prefix, [enemy_wait(goal_reached)], Events)
    ;   Outcome = no_solution
    ->  append(Prefix, [fallback(no_solution)], P1),
        fallback_turn_(Atoms0, Options, P1, Events, Atoms)
    ;   Outcome = planner_error(Status, _)
    ->  planner_error_events_(Status, Prefix, P1),
        fallback_turn_(Atoms0, Options, P1, Events, Atoms)
    ;   Atoms = Atoms0,
        append(Prefix, [enemy_wait(unknown_outcome)], Events)
    ).

% 同一个原因只报一次：第一回合说清楚，之后安静地走回退动作。
planner_error_events_(Status, Prefix, Events) :-
    (   last_planner_error_(Status)
    ->  Events = Prefix
    ;   assertz(last_planner_error_(Status)),
        append(Prefix, [fallback(planner_error(Status))], Events)
    ).

%% reset_planner_marks is det.
%  让"规划器不可用"这类提示重新播报一次。甲在 reset_game/0 里、或者
%  adversary_state 在每局第一次对手行动时调用它，语义就是"每局报一次"，
% 而不是"每个 swipl 进程只报一次"。
reset_planner_marks :-
    retractall(last_planner_error_(_)).

fallback_turn_(Atoms0, Options, Prefix, Events, Atoms) :-
    (   fallback_action(Atoms0, Options, Action),
        legal_action(Atoms0, Action)
    ->  apply_action(Atoms0, Action, Atoms),
        append(Prefix, [enemy_action(Action)], Events)
    ;   Atoms = Atoms0,
        append(Prefix, [enemy_wait(no_legal_action)], Events)
    ).

%% solve_(+Atoms,+Options,-Outcome) is det.
solve_(Atoms, Options, Outcome) :-
    (   opt_(outcome, Options, none, Outcome0),
        Outcome0 \== none
    ->  Outcome = Outcome0
    ;   opt_(solver, Options, none, Solver),
        Solver \== none
    ->  call(Solver, Atoms, Outcome)
    ;   Outcome = planner_error(no_solver, 'no solver configured')
    ).

% ---------------------------------------------------------------------------
% 确定性回退
% ---------------------------------------------------------------------------

%% fallback_action(+Atoms,+Options,-Action) is semidet.
%  规划器无解或给出的计划不可用时使用：优先选朝 fallback_target 靠近的合法
%  移动，否则随便挑一个合法动作，一个都没有就失败（调用方输出 enemy_wait）。
fallback_action(Atoms, Options, Action) :-
    opt_(fallback_target, Options, none, Target),
    findall(A, legal_action(Atoms, A), Legal),
    Legal \== [],
    (   Target \== none,
        distances(Atoms, Target, Dist),
        member(A, Legal),
        moves_closer_(A, Dist)
    ->  Action = A
    ;   member(Action, Legal)
    ).

moves_closer_(Action, Dist) :-
    (   Action = move_thief(From, To)
    ;   Action = move_warden(From, To)
    ),
    dist_of_(Dist, From, DFrom),
    dist_of_(Dist, To, DTo),
    DTo < DFrom.

dist_of_(Dist, Loc, D) :- memberchk(Loc-D, Dist).

%% distances(+Atoms,+Origin,-Pairs) is det.
%  按 link/2 做广度优先，得到 Origin 到各房间的最短步数，元素为 Loc-Steps。
distances(Atoms, Origin, Pairs) :-
    findall(link(F, T), member(link(F, T), Atoms), Forward),
    findall(link(T, F), member(link(F, T), Atoms), Backward),
    append(Forward, Backward, Edges),
    bfs_([Origin-0], Edges, [], Pairs).

bfs_([], _, Seen, Seen).
bfs_([L-D|Queue], Edges, Seen0, Seen) :-
    (   memberchk(L-_, Seen0)
    ->  bfs_(Queue, Edges, Seen0, Seen)
    ;   D1 is D + 1,
        findall(N-D1, member(link(L, N), Edges), Next),
        append(Queue, Next, Queue1),
        bfs_(Queue1, Edges, [L-D|Seen0], Seen)
    ).

% ---------------------------------------------------------------------------
% 工具
% ---------------------------------------------------------------------------

goal_key_(Goal, Key) :-
    (   Goal == []
    ->  Key = none
    ;   term_hash(Goal, Hash),
        atomic_list_concat(['g', Hash], Key)
    ).

opt_(Key, Options, Default, Value) :-
    (   opt_in_(Key, Options, V)
    ->  Value = V
    ;   Value = Default
    ).

opt_in_(Key, [Opt|_], Value) :-
    compound(Opt),
    Opt =.. [Key|Args],
    Args = [Value].
opt_in_(Key, [_|Rest], Value) :-
    opt_in_(Key, Rest, Value).
