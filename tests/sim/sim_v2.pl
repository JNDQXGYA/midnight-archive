/*  sim_v2.pl -- v2 规则的胜率模拟。负责人：丁。
 *
 *  跑法（项目根目录）：
 *      swipl -q tests/sim/sim_v2.pl
 *  或指定局数：
 *      swipl -q -g "sim(200), halt" tests/sim/sim_v2.pl
 *
 *  为什么需要它：
 *      transcript 只能证明「一条路线能赢」，不能回答「这套规则公不公平」。
 *      同一套规则下换不同水平的玩家，胜率差多少，才是平衡性的真正指标。
 *
 *  三个策略对应三种玩家：
 *      blind   完全不知道对手在哪：按最短路径闷头走固定路线
 *              （钥匙 → 护符 → 星核 → 闸门）
 *      greedy  知道守夜人位置但不预判：发现守夜人挡在下一格就原地等它走
 *      smart   会预判：任何一步算「这一格会不会撞上守夜人」，
 *              拿核之后每回合都往最安全的相邻房间挪
 *
 *  穿堂风在正式对局里是 20% 概率额外掉 1 点灯火，这里用 draft(false)
 *  先给出「无额外损耗」的基准胜率，再单独用 draft(true) 量穿堂风的代价。
 */

:- module(sim_v2, [run_sim/1, play_once/3, choose_/2]).

:- use_module(library(lists)).
:- use_module(library(random)).
:- use_module('../../midnight_archive.pl').

% ---------------------------------------------------------------------------
% 模拟入口
% ---------------------------------------------------------------------------

:- initialization(main, main).

main :-
    run_sim(200).

run_sim(N) :-
    format("~n=== v2 平衡性模拟：每种策略 ~w 局 ===~n", [N]),
    forall(member(Draft, [false, true]),
           run_block(N, Draft)).

run_block(N, Draft) :-
    (   Draft == true -> Label = '穿堂风 20%'
    ;   Label = '无穿堂风'
    ),
    format("~n--- ~w ---~n", [Label]),
    format("~w~t~20|~w~t~32|~w~t~44|~w~t~56|~w~n",
           ['策略', '胜率', '平均回合', '被盗影得手', '被捕']),
    forall(member(Strategy, [blind, greedy, smart]),
           run_strategy(Strategy, N, Draft)).

run_strategy(Strategy, N, Draft) :-
    findall(Result,
            ( between(1, N, _),
              play_once(Strategy, Draft, Result)
            ),
            Results),
    tally(Results, Wins, Secured, Caught, Lantern, Turns),
    WinRate is 100.0 * Wins / N,
    SecRate is 100.0 * Secured / N,
    CatchRate is 100.0 * Caught / N,
    (   Wins > 0 -> AvgTurns is Turns / Wins ; AvgTurns = 0 ),
    format("~w~t~20|~w~t~32|~w~t~44|~w~t~56|~w~n",
           [ Strategy,
             fmt_pct_(WinRate),
             fmt_num_(AvgTurns),
             fmt_pct_(SecRate),
             fmt_pct_(CatchRate)
           ]),
    (   Lantern > 0
    ->  LanternRate is 100.0 * Lantern / N,
        format("    （其中灯火耗尽 ~w）~n", [fmt_pct_(LanternRate)])
    ;   true
    ).

tally(Results, Wins, Secured, Caught, Lantern, Turns) :-
    include(won_, Results, WinsL),
    length(WinsL, Wins),
    include(secured_, Results, SecL),
    length(SecL, Secured),
    include(caught_, Results, CauL),
    length(CauL, Caught),
    include(lantern_, Results, LanL),
    length(LanL, Lantern),
    findall(T, ( member(r(won, T), Results) ), Ts),
    sum_list(Ts, Turns).

won_(r(won, _)).
secured_(r(core_secured, _)).
caught_(r(captured, _)).
lantern_(r(lantern_empty, _)).

% ---------------------------------------------------------------------------
% 一局
% ---------------------------------------------------------------------------

%% play_once(+Strategy, +DraftMode, -Result) is det.
%  Result = r(Outcome, Turns)，Outcome ∈ {won, core_secured, captured, lantern_empty}。
play_once(Strategy, DraftMode, Result) :-
    reset_game(v2),
    Options = [draft(DraftMode)],
    play_loop_(Strategy, Options, 60),
    game_state:turn(Turns),
    (   game_state:game_status(won)
    ->  Outcome = won
    ;   game_state:loss_reason(Reason)
    ->  Outcome = Reason
    ;   Outcome = aborted
    ),
    Result = r(Outcome, Turns).

play_loop_(_, _, 0) :-
    !.
play_loop_(Strategy, Options, Budget) :-
    game_state:game_status(running),
    !,
    (   choose_(Strategy, Command)
    ->  true
    ;   default_command_(Command)
    ),
    (   player_actions:perform(Command, Options, Outcome)
    ->  (   Outcome = rejected(_)
        ->  % 策略给出了非法动作：换成保底动作，避免整局卡住
            default_command_(Fallback),
            ( Fallback == Command -> true ; player_actions:perform(Fallback, Options, _) )
        ;   true
        )
    ;   true
    ),
    Budget1 is Budget - 1,
    play_loop_(Strategy, Options, Budget1).
play_loop_(_, _, _).

% ---------------------------------------------------------------------------
% 策略：把局面翻译成一条合法命令
%
%  每个策略只回答一个问题「现在这一步走什么」，且必须总是给出合法命令。
%  动作优先级：脚下的物品 > 已开闸门就逃 > 到闸门就开门 > 用护符 > 移动。
% ---------------------------------------------------------------------------

choose_(blind, Command) :-
    plan_blind_(Command).

choose_(greedy, Command) :-
    plan_safe_(fake, Command).

choose_(smart, Command) :-
    plan_safe_(predict, Command).

%% plan_blind_(-Command) is det.
%  闷头走固定路线，完全不看对手。
plan_blind_(Command) :-
    game_state:i_am_at(_),
    game_state:inventory(Items),
    (   immediate_action_(Items, Command)
    ->  true
    ;   goal_for_blind_(Items, Goal),
        next_step_(Goal, Dir),
        Command = go(Dir)
    ).

%% immediate_action_(+Items, -Command) is semidet.
%  有能力立刻做掉的事先做，避免「站在闸门却不开门」这类死循环。
immediate_action_(Items, take(Item)) :-
    game_state:i_am_at(Here),
    game_state:at(Item, Here),
    Item \== star_core,
    \+ memberchk(Item, Items),
    item_takeable_(Item),
    !.
immediate_action_(Items, take(star_core)) :-
    game_state:i_am_at(Here),
    game_state:at(star_core, Here),
    \+ memberchk(star_core, Items),
    !.
immediate_action_(Items, escape) :-
    game_state:i_am_at(Here),
    world:exit_location(Here),
    memberchk(star_core, Items),
    game_state:gate_state(open),
    !.
immediate_action_(Items, unlock) :-
    game_state:i_am_at(Here),
    world:exit_location(Here),
    memberchk(brass_key, Items),
    \+ game_state:gate_state(open),
    !.
immediate_action_(Items, use(ward_charm)) :-
    memberchk(star_core, Items),
    memberchk(ward_charm, Items),
    \+ npc_v2:ignores_player,
    !.
immediate_action_(Items, use(lamp_oil)) :-
    memberchk(lamp_oil, Items),
    game_state:lantern_energy(E),
    E =< 4,
    !.

goal_for_blind_(Items, Room) :-
    (   \+ memberchk(brass_key, Items)
    ->  item_room_(brass_key, Room)
    ;   \+ memberchk(ward_charm, Items)
    ->  item_room_(ward_charm, Room)
    ;   \+ memberchk(star_core, Items)
    ->  item_room_(star_core, Room)
    ;   world:exit_location(Room)
    ).

item_takeable_(brass_key).
item_takeable_(ward_charm).
item_takeable_(star_core).
item_takeable_(lamp_oil).

item_room_(Item, Room) :-
    game_state:at(Item, Room),
    !.
item_room_(Item, Room) :-
    world:room(Room),
    game_state:at(Item, Room).

%% plan_safe_(+Mode, -Command) is det.
%  Mode = fake（只看守夜人现在在哪）/ predict（还要算它下一回合会走到哪）。
%  拿到星核且护符已用：守夜人不构成威胁，直接冲闸门，不再绕。
plan_safe_(Mode, Command) :-
    game_state:i_am_at(_),
    game_state:inventory(Items),
    (   immediate_action_(Items, Command)
    ->  true
    ;   memberchk(star_core, Items),
        npc_v2:ignores_player,
        world:exit_location(Exit),
        next_step_(Exit, Dir),
        Command = go(Dir)
    ;   goal_for_safe_(Items, Goal),
        (   safe_next_(Mode, Goal, Dir)
        ->  Command = go(Dir)
        ;   Command = wait
        )
    ).

goal_for_safe_(Items, Room) :-
    (   \+ memberchk(star_core, Items)
    ->  % 还没拿核：先把钥匙和护符收齐，再去星核
        (   \+ memberchk(brass_key, Items)
        ->  item_room_(brass_key, Room)
        ;   \+ memberchk(ward_charm, Items)
        ->  item_room_(ward_charm, Room)
        ;   item_room_(star_core, Room)
        )
    ;   world:exit_location(Room)
    ).

%% safe_next_(+Mode, +Goal, -Dir) is semidet.
%  优先走「更接近目标且守夜人不会在那」的相邻房间。
safe_next_(Mode, Goal, Dir) :-
    game_state:i_am_at(Here),
    world:path(Here, Dir, Next),
    dist_(Next, Goal, DN),
    dist_(Here, Goal, DH),
    DN < DH,
    \+ occupied_now_(Next),
    \+ will_be_occupied_(Mode, Next),
    !.
safe_next_(Mode, Goal, Dir) :-
    % 所有前进方向都不安全：横向平移一格，把身位错开
    game_state:i_am_at(Here),
    world:path(Here, Dir, Next),
    \+ occupied_now_(Next),
    \+ will_be_occupied_(Mode, Next),
    !.
safe_next_(_, Goal, Dir) :-
    % 连平移都不行：往远离守夜人的方向退一步
    game_state:i_am_at(Here),
    world:path(Here, Dir, Next),
    \+ occupied_now_(Next),
    dist_(Here, Goal, DH),
    dist_(Next, Goal, DN),
    DN >= DH,
    !.

occupied_now_(Room) :-
    game_state:adversary_at(warden, Room).

will_be_occupied_(fake, _) :-
    !,
    fail.
will_be_occupied_(predict, Room) :-
    % 守夜人这一回合会走到哪：朝玩家走的相邻房间。
    % 偶数回合它歇着（方案 C），所以那一回合它哪儿也不去。
    game_state:turn(Turn),
    Turn mod 2 =:= 1,
    game_state:adversary_at(warden, WRoom),
    game_state:i_am_at(Me),
    world:path(WRoom, _, Room),
    dist_(Room, Me, D1),
    dist_(WRoom, Me, D0),
    D1 < D0.

dist_(A, B, D) :-
    (   A == B
    ->  D = 0
    ;   bfs_([A], B, [], 0, D)
    ).
bfs_(Frontier, Target, Seen0, D0, D) :-
    (   memberchk(Target, Frontier)
    ->  D = D0
    ;   findall(N,
                ( member(X, Frontier),
                  world:path(X, _, N),
                  \+ memberchk(N, Seen0),
                  \+ memberchk(N, Frontier)
                ),
                Next0),
        sort(Next0, Next),
        Next \== [],
        D1 is D0 + 1,
        append([Seen0, Frontier], Seen1),
        bfs_(Next, Target, Seen1, D1, D)
    ).

%% next_step_(+Goal, -Dir) is semidet.
%  无对手意识时：纯最短路径的第一步。
next_step_(Goal, Dir) :-
    game_state:i_am_at(Here),
    world:path(Here, Dir, Next),
    dist_(Next, Goal, DN),
    dist_(Here, Goal, DH),
    DN < DH,
    !.

%% default_command_(-Command) is det.
%  策略想不出招时的保底动作：先试能用能拿的，再原地等。
default_command_(Command) :-
    game_state:inventory(Items),
    (   immediate_action_(Items, Command)
    ->  true
    ;   Command = wait
    ).

% ---------------------------------------------------------------------------
% 输出格式
% ---------------------------------------------------------------------------

fmt_pct_(X) :-
    number_string(Y, string(X)),
    number_string_(Y, A0),
    string_concat(A0, "%", A).

fmt_num_(X) :-
    number_string(Y, string(X)),
    number_string_(Y, A).

%% number_string_(+N, -String) is det.
%  保留一位小数；SWI 的 format ~1f 要求浮点，整数会直接失败，所以先统一转浮点。
number_string_(N, S) :-
    F is float(N),
    format(string(S), "~1f", [F]).
