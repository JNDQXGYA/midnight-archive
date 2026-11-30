/*  midnight_archive.pl -- 游戏启动入口与主流程。负责人：甲。
 *
 *  启动：
 *      swipl midnight_archive.pl
 *      ?- start.
 *
 *  自动演示/测试：
 *      ?- start([take(brass_key), go(n), go(e), take(star_core),
 *                  go(s), go(e), unlock, escape]).
 *
 *  本文件暂含最小文本输出，保证在丁的 ui.pl/content.pl 完成前即可联调；
 *  后续可由丁把输出替换为正式界面，不改变玩家动作和对手调用协议。
 */

:- module(midnight_archive,
          [ start/0
          , start/1
          , reset_game/0
          , run_commands/1
          ]).

:- use_module(library(lists)).
:- use_module(library(readutil), [read_line_to_string/2]).
:- use_module(library(apply), [maplist/3]).
:- use_module(world).
:- use_module(game_state).
:- use_module(player_actions).
:- use_module(planner_bridge).

%% start is det.
%  交互式入口。启动时打印命令，满足课程对 start/0 的要求。
start :-
    reset_game,
    print_banner_,
    instructions,
    look,
    repl_.

%% start(+Commands) is det.
%  非交互入口，便于录制真实 transcript 与自动回归。
start(Commands) :-
    is_list(Commands),
    reset_game,
    print_banner_,
    instructions,
    look,
    run_commands(Commands).

reset_game :-
    game_state:reset_state,
    planner_bridge:plan_cache_clear.

run_commands([]) :-
    !,
    print_final_if_finished_.
run_commands([quit|_]) :-
    !,
    format("已退出当前游戏。~n").
run_commands([Command|Rest]) :-
    game_status(running),
    !,
    dispatch_(Command),
    run_commands(Rest).
run_commands(_) :-
    print_final_if_finished_.

repl_ :-
    game_status(Status),
    (   Status == running
    ->  prompt_command_(Command),
        (   Command == end_of_file
        ->  format("~n输入结束。~n")
        ;   Command == quit
        ->  format("已退出当前游戏。~n")
        ;   dispatch_(Command),
            repl_
        )
    ;   print_final_if_finished_
    ).

prompt_command_(Command) :-
    format("~narchive> "),
    flush_output,
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  Command = end_of_file
    ;   parse_command_(Line, Command)
    ).

parse_command_(Line, Command) :-
    split_string(Line, " \t", " \t", Parts),
    maplist(atom_string, Words, Parts),
    (   words_command_(Words, Command)
    ->  true
    ;   Command = unknown(Words)
    ).

words_command_([], look).
words_command_([go, Direction], go(Direction)) :- !.
words_command_([Direction], go(Direction)) :-
    memberchk(Direction, [n, s, e, w]),
    !.
words_command_([take, Item], take(Item)) :- !.
words_command_([drop, Item], drop(Item)) :- !.
words_command_([use, Item], use(Item)) :- !.
words_command_([Word], Command) :-
    memberchk(Word-Command,
              [ look-look, status-status, inventory-inventory,
                map-map, unlock-unlock, escape-escape, wait-wait,
                instructions-instructions, help-instructions,
                quit-quit, halt-quit
              ]),
    !.

% ---------------------------------------------------------------------------
% 命令分派：查询命令不消耗回合，行动命令统一经过 player_actions
% ---------------------------------------------------------------------------

dispatch_(look) :- !, look.
dispatch_(status) :- !, status.
dispatch_(inventory) :- !, print_inventory_.
dispatch_(map) :- !, print_map_.
dispatch_(instructions) :- !, instructions.
dispatch_(unknown(Words)) :-
    !,
    format("无法识别命令：~w。输入 instructions 查看帮助。~n", [Words]).
dispatch_(Command) :-
    (   memberchk(Command, [go(_), take(_), drop(_), use(_), unlock,
                            escape, wait])
    ->  perform(Command, Outcome),
        print_outcome_(Outcome),
        (   game_status(running) -> look ; true )
    ;   format("无法识别命令：~q。~n", [Command])
    ).

print_outcome_(rejected(Reason)) :-
    !,
    format("动作未执行（不消耗回合）：~w。~n", [Reason]).
print_outcome_(completed(PlayerEvents, EnemyEvents)) :-
    forall(member(Event, PlayerEvents), print_player_event_(Event)),
    forall(member(Event, EnemyEvents), print_enemy_event_(Event)),
    turn(Turn),
    lantern_energy(Energy),
    format("[回合 ~w；灯火 ~w]~n", [Turn, Energy]).

print_player_event_(moved(From, To)) :-
    format("你从 ~w 走到 ~w。~n", [From, To]).
print_player_event_(took(Item)) :- format("取得 ~w。~n", [Item]).
print_player_event_(dropped(Item)) :- format("放下 ~w。~n", [Item]).
print_player_event_(unlocked) :- format("黄铜钥匙打开了撤离闸门。~n").
print_player_event_(used_oil(Old, New)) :-
    format("灯油让灯火从 ~w 恢复到 ~w。~n", [Old, New]).
print_player_event_(used_charm) :- format("护符清除了你身上的追踪标记。~n").
print_player_event_(escaped) :- format("你带着星核跨出档案馆。~n").
print_player_event_(waited) :- format("你屏息等待了一回合。~n").
print_player_event_(draft(Old, New)) :-
    format("穿堂风骤然吹过，灯火从 ~w 降到 ~w！~n", [Old, New]).

print_enemy_event_(enemy_action(Action)) :-
    format("对手行动：~q。~n", [Action]).
print_enemy_event_(invalid_action(Action)) :-
    format("旧计划中的 ~q 已不合法，准备重规划。~n", [Action]).
print_enemy_event_(replan(Reason)) :-
    format("对手因 ~w 重新规划。~n", [Reason]).
print_enemy_event_(fallback(Reason)) :-
    format("规划不可用（~w），对手使用确定性回退。~n", [Reason]).
print_enemy_event_(enemy_wait(Reason)) :-
    format("对手本回合等待：~w。~n", [Reason]).
print_enemy_event_(game_message(Message)) :-
    format("~w~n", [Message]).
print_enemy_event_(Event) :-
    format("对手事件：~q。~n", [Event]).

% ---------------------------------------------------------------------------
% 最小文本界面
% ---------------------------------------------------------------------------

print_banner_ :-
    format("~n========================================~n"),
    format("星烛档案馆：午夜失窃~n"),
    format("取回天文台的星核，打开撤离闸门并逃出去。~n"),
    format("========================================~n").

instructions :-
    format("~n命令（look/status/inventory/map 不消耗回合）：~n"),
    format("  go n|s|e|w   或 n/s/e/w    移动~n"),
    format("  take ITEM / drop ITEM       拾取 / 放下~n"),
    format("  use lamp_oil                恢复 4 点灯火（上限 12）~n"),
    format("  use ward_charm              清除追踪标记~n"),
    format("  unlock                      在 gatehouse 用黄铜钥匙开门~n"),
    format("  escape                      持星核、开门后在 gatehouse 撤离~n"),
    format("  wait                        等待一回合~n"),
    format("  look / status / inventory / map~n"),
    format("  instructions / quit~n").

look :-
    i_am_at(Room),
    format("~n当前位置：~w。~n", [Room]),
    findall(Item, at(Item, Room), Items),
    (   Items == [] -> format("这里没有可拾取的物品。~n")
    ;   format("地上的物品：~w。~n", [Items])
    ),
    findall(Direction-To, path(Room, Direction, To), Exits),
    format("出口：~w。~n", [Exits]),
    adversary_at(thief, Thief),
    adversary_at(warden, Warden),
    format("窃贼：~w；典狱长：~w。~n", [Thief, Warden]).

status :-
    turn(Turn),
    lantern_energy(Energy),
    phase(Phase),
    gate_state(Gate),
    carrier_status(Carrier),
    game_status(Status),
    format("~n回合=~w，灯火=~w，阶段=~w，闸门=~w，标记=~w，状态=~w。~n",
           [Turn, Energy, Phase, Gate, Carrier, Status]).

print_inventory_ :-
    inventory(Items),
    inventory_weight(Weight),
    inventory_capacity(Capacity),
    format("背包：~w；重量 ~w/~w。~n", [Items, Weight, Capacity]).

print_map_ :-
    format("~nvault — archive — atrium — observatory~n"),
    format("                    |             |~n"),
    format("                entrance — gallery — gatehouse~n").

print_final_if_finished_ :-
    game_status(Status),
    (   Status == won
    ->  turn(Turn),
        lantern_energy(Energy),
        format("~n胜利：星核已安全带回！共用 ~w 回合，剩余灯火 ~w。~n",
               [Turn, Energy])
    ;   Status == lost
    ->  loss_reason(Reason),
        format("~n失败：~w。~n", [Reason])
    ;   true
    ).
