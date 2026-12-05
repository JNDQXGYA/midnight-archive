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
    adversary_execution:adversary_turn(
        Atoms0,
        [ version(Version),
          goal(Goal),
          fallback_target(Target),
          solver(adversary_state:solve_with(Goal))
        ],
        Events, Atoms1),
    apply_atoms(Atoms0, Atoms1).

opt_target_([fallback_target(T)|_], T) :- !.
opt_target_([_|Rest], T) :- opt_target_(Rest, T).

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
    sort(Actual, SortedActual),
    sort(New, SortedNew),
    (   SortedActual == SortedNew
    ->  true
    ;   throw(error(world_sync_mismatch(expected(SortedNew),
                                         actual(SortedActual)),
                    apply_atoms/2))
    ).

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
remove_atom_(exit_sealed) :- !.
remove_atom_(carrier_unmarked) :- !.
remove_atom_(carrier_marked) :- !.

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

add_atom_(exit_sealed) :-
    !,
    retractall(game_state:gate_state(_)),
    assertz(game_state:gate_state(sealed)).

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
