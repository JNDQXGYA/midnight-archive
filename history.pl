/*  history.pl -- 单步回退。负责人：丁。
 *
 *  演示用：按一次「回退」退回上一回合。
 *
 *  为什么单独开一个模块，而不是塞进 game_state：
 *  需要快照的东西横跨三个模块 —— 甲的状态（game_state）、对手层的私有状态
 *  （npc_v2：定身计数、标记、驻守窗口……）、以及待吹的穿堂风
 *  （player_actions）。任何一处漏掉，回退之后就会出现「界面倒了但对手还记着
 *  上一回合的事」这种鬼状态，比不能回退更糟。
 *
 *  每个模块自己提供 all_*_facts / clear_* / restore_* 三个谓词，本模块只负责
 *  压栈与调度。这样「有哪些动态事实」的知识留在各自的文件里，加字段时不必
 *  跑到这里改第二遍。
 *
 *  已知取舍：规划器缓存（planner_bridge:plan_cache_/3）不进快照。它是可重建
 *  的派生数据，回退时直接清空，下回合对手会重新求解，结果一致。
 */

:- module(history,
          [ snapshot/0
          , undo/0
          , can_undo/0
          , clear_history/0
          , history_depth/1
          ]).

:- use_module(library(lists)).
:- use_module(game_state).
:- use_module(npc_v2).
:- use_module(player_actions).
:- use_module(planner_bridge).

% 快照栈：栈顶是最新的一步。
:- dynamic stack_/1.

depth_limit(50).

%% clear_history is det.
%  每局重开时调用 —— 不清的话上一局的快照会被回退出来。
clear_history :-
    retractall(stack_(_)).

%% can_undo is semidet.
can_undo :-
    stack_([_|_]).

%% history_depth(-N) is det.
history_depth(N) :-
    (   stack_(S)
    ->  length(S, N)
    ;   N = 0
    ).

%% snapshot is det.
%  在「一回合完全结算完」之后调用，把当前全部动态事实压栈。
snapshot :-
    game_state:all_state_facts(StateFacts),
    npc_v2:all_npc_facts(NpcFacts),
    player_actions:all_draft_facts(DraftFacts),
    Frame = frame(StateFacts, NpcFacts, DraftFacts),
    (   stack_(Prev) -> true ; Prev = [] ),
    New = [Frame|Prev],
    depth_limit(Limit),
    trim_(New, Limit, Keep),
    retractall(stack_(_)),
    assertz(stack_(Keep)).

% 超出深度就丢掉最老的那些（列表尾部）。
trim_(L, Limit, Keep) :-
    length(L, Len),
    (   Len =< Limit
    ->  Keep = L
    ;   Skip is Len - Limit,
        drop_(Skip, L, Keep)
    ).

drop_(0, L, L) :- !.
drop_(N, [_|T], R) :-
    N1 is N - 1,
    drop_(N1, T, R).

%% undo is det.
%  还原到上一个快照。栈为空时什么也不做（按钮应当被禁用，这里是二道保险）。
undo :-
    (   stack_([Frame|Rest])
    ->  restore_(Frame),
        retractall(stack_(_)),
        (   Rest == [] -> true ; assertz(stack_(Rest)) )
    ;   true
    ).

restore_(frame(StateFacts, NpcFacts, DraftFacts)) :-
    game_state:restore_state(StateFacts),
    npc_v2:restore_npc_state(NpcFacts),
    player_actions:restore_draft_state(DraftFacts),
    % 缓存的计划属于「未来的那一步」，回退后一律作废。
    planner_bridge:plan_cache_clear.
