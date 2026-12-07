/*  midnight_archive.pl -- 游戏启动入口与主流程。负责人：甲。
 *
 *  启动（课程评分入口）：
 *      swipl midnight_archive.pl
 *      ?- start.
 *  九房间图 t_v2 + 两个对手各自执行（npc_v2）。start/0、start(Seed)、
 *  start(Commands)、start(Seed,Commands) 全部走这一套，报告与 transcript
 *  描述的就是它。
 *
 *  九房间随机图（展示用，地图与起点由种子抽）：
 *      ?- start_v2r.        或  start_v2r(Seed).
 *
 *  七房间旧玩法（保留给 v1 回归测试，不是评分入口）：
 *      ?- reset_game(random).   /   reset_game(fixed).
 */

:- module(midnight_archive,
          [ start/0
          , start/1
          , start/2
          , start_v2/0
          , start_v2/1
          , start_v2/2
          , start_on/3
          , start_on/1
          , start_v2r/0
          , start_v2r/1
          , start_v2r/2
          , reset_game/0
          , reset_game/1
          , run_commands/1
          ]).

:- use_module(library(lists)).
:- use_module(library(readutil), [read_line_to_string/2]).
:- use_module(library(apply), [maplist/3]).
:- use_module(library(random)).
:- use_module(world).
:- use_module(game_state).
:- use_module(player_actions).
:- use_module(planner_bridge).
:- use_module(npc_v2).
:- use_module(content).
:- use_module(ui).

%% start is det.
%  交互式入口。启动时打印命令，满足课程对 start/0 的要求。
%  每次都换一个随机种子：种子决定穿堂风与对手起点的抖动，但**地图固定**为
%  九房间图 t_v2 —— 这样老师按课程要求跑 start. 时，玩到的是报告描述的那套
%  规则（灯火 12/16、三瓶灯油、缠人不限次数、残响、双对手独立执行），
%  而不是另一套七房间的旧玩法。
start :-
    random_between(1, 999983, Seed),
    start_interactive_(Seed).

%% start_interactive_(+Seed) is det.
%  交互模式的公共部分：设种子 -> 摆九房间固定图 -> 打印横幅与命令 -> 进循环。
start_interactive_(Seed) :-
    set_random(seed(Seed)),
    reset_game(v2),
    print_banner_,
    format("  本局种子 ~w（九房间图；种子决定穿堂风与对手起点抖动）~n", [Seed]),
    format("  要原样复现这一局请输入 start(~w).~n", [Seed]),
    instructions,
    look,
    repl_.

%% start(+Commands) is det.
%  非交互入口，便于录制真实 transcript 与自动回归。
%  与 start/0 走同一条路（九房间固定图），保证通关记录与默认入口是同一种玩法。
start(Commands) :-
    is_list(Commands),
    !,
    reset_game(v2),
    print_banner_,
    instructions,
    look,
    run_commands(Commands).

%% start(+Seed) is det.
%  固定随机种子后进入交互模式。穿堂风由 library(random) 产生，
%  固定种子后同一命令序列得到同一结果，满足「通关记录可复现」的要求。
start(Seed) :-
    integer(Seed),
    !,
    start_interactive_(Seed).

%% start(+Seed, +Commands) is det.
%  固定种子 + 自动执行，用于生成可复现的 transcript。
%  例：?- start(42, [take(brass_key), go(n), ...]).
start(Seed, Commands) :-
    integer(Seed),
    is_list(Commands),
    !,
    set_random(seed(Seed)),
    start(Commands).

%% start_on(+Template, +Seed, +Commands) is det.
%  指定九房间模板 + 固定种子 + 自动执行。演示录屏用：一张地图一条线，
%  每张图都能单独复现，不依赖随机摆位。
%  例：?- start_on(t_v2g, 7, [take(brass_key), go(e), ...]).
start_on(Template, Seed, Commands) :-
    atom(Template),
    integer(Seed),
    is_list(Commands),
    set_random(seed(Seed)),
    reset_game(v2(Template)),
    print_banner_,
    instructions,
    look,
    run_commands(Commands).

%% start_on(+Template) is det.
%  指定模板后进入交互模式（演示现场手打命令用）。
start_on(Template) :-
    atom(Template),
    !,
    random_between(1, 999983, Seed),
    set_random(seed(Seed)),
    reset_game(v2(Template)),
    print_banner_,
    format("  地图 ~w（九房间固定图）  种子 ~w~n", [Template, Seed]),
    instructions,
    look,
    repl_.

%% start_v2 is det.
%  v2 玩法：九房间固定图 + 每个对手各自执行（见 npc_v2.pl）。
%  地图固定，种子只决定穿堂风；按需求只用单一种子、单一地图测试。
start_v2 :-
    random_between(1, 999983, Seed),
    start_v2_interactive_(Seed).

%% start_v2(+Seed) is det.
start_v2(Seed) :-
    integer(Seed),
    !,
    start_v2_interactive_(Seed).

%% start_v2(+Seed, +Commands) is det.
%  固定种子 + 自动执行，用于 v2 的可复现 transcript 与回归。
start_v2(Seed, Commands) :-
    integer(Seed),
    is_list(Commands),
    !,
    set_random(seed(Seed)),
    reset_game(v2),
    print_banner_,
    instructions,
    look,
    run_commands(Commands).

%% start_v2_interactive_(+Seed) is det.
start_v2_interactive_(Seed) :-
    set_random(seed(Seed)),
    reset_game(v2),
    print_banner_,
    format("  本局种子 ~w（v2 固定图 t_v2，种子只决定穿堂风）~n", [Seed]),
    instructions,
    look,
    repl_.

%% start_v2r is det.
%  v2 随机图玩法：四张九房间模板里按种子抽一张，房间与起点也由种子决定。
%  固定图的那套入口（start_v2/0,1,2）刻意保留，测试与可复现 transcript 还靠它。
start_v2r :-
    random_between(1, 999983, Seed),
    start_v2r_interactive_(Seed).

%% start_v2r(+Seed) is det.
start_v2r(Seed) :-
    integer(Seed),
    !,
    start_v2r_interactive_(Seed).

%% start_v2r(+Seed, +Commands) is det.
start_v2r(Seed, Commands) :-
    integer(Seed),
    is_list(Commands),
    !,
    set_random(seed(Seed)),
    reset_game(v2_random),
    print_banner_,
    instructions,
    look,
    run_commands(Commands).

%% start_v2r_interactive_(+Seed) is det.
start_v2r_interactive_(Seed) :-
    set_random(seed(Seed)),
    reset_game(v2_random),
    print_banner_,
    world:current_template(Template),
    format("  本局种子 ~w（v2 随机图 ~w：地图、房间分配、对手起点都由它决定；~n", [Seed, Template]),
    format("  要复现这一局就执行 start_v2r(~w)。）~n", [Seed]),
    instructions,
    look,
    repl_.

%% reset_game is det.
%  固定布局重开一局。测试与 transcript 依赖固定的房间与起点。
reset_game :-
    reset_game(fixed).

%% reset_game(+Layout) is det.
%  Layout = fixed | random | v2 | v2_random。random / v2_random 时房间换位、
%  起点与物品重新散落，具体摆法由调用前已设好的随机种子决定。
%  对手层跟着布局走：v2 系列（v2 与 v2_random）用 npc_v2（两个对手各自执行），
%  其余一律关掉它回到 v1 联合计划，免得上一局开着 v2 忘了关。
%
%  这里曾经写成 `Layout == v2`，于是 v2_random 落到 else 分支把 npc_v2 关了 ——
%  随机图下的对手行为退回 v1 的「一回合只让一个对手动作」，表现为
%  「盗影动的时候守夜人不动，守夜人动的时候盗影不动」。加新模式时务必同步这里。
reset_game(Layout) :-
    (   v2_layout_(Layout)
    ->  npc_v2:enable
    ;   npc_v2:disable
    ),
    game_state:reset_state(Layout),
    npc_v2:reset_npc,
    player_actions:reset_draft,
    planner_bridge:plan_cache_clear.

%% v2_layout_(+Layout) is semidet.
%  哪些布局属于九房间玩法（要用 npc_v2 的两个对手各自执行）。
%  v2(Template) 也是九房间固定图，别漏 —— 漏了就会退回 v1「一回合只让
%  一个对手动作」，表现成「盗影动的时候守夜人不动」。
v2_layout_(v2).
v2_layout_(v2(_)).
v2_layout_(v2_random).

run_commands([]) :-
    !,
    print_final_if_finished_.
run_commands([quit|_]) :-
    !,
    format("已退出当前游戏。~n").
run_commands([Command|Rest]) :-
    game_status(running),
    !,
    ui:show_command_echo(Command),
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
                rules-rules,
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
dispatch_(rules) :- !, rules.
dispatch_(unknown(Words)) :-
    !,
    msg_(unknown_cmd, Pattern),
    format(Pattern, [Words]).
dispatch_(Command) :-
    (   memberchk(Command, [go(_), take(_), drop(_), use(_), unlock,
                            escape, wait])
    ->  perform(Command, Outcome),
        print_outcome_(Outcome),
        (   game_status(running)
        ->  % 移动后连地图一起刷新（丁的 ui:show_move/0），原地动作只报房间
            (   Command = go(_) -> ui:show_move ; look )
        ;   true
        )
    ;   msg_(unknown_command, Pattern),
        format(Pattern, [Command])
    ).

%% msg_(+Key, -Pattern) is det.
%  界面外壳的几句话。剧情文本在 content / content_en，这里只管
%  「命令没执行」「这一回合的结算行」这类排版提示 —— 它们不属于故事。
%  分派规则与 content.pl 一致：英文子句在前并 cut，lang 不是 en 就落回中文。
msg_(Key, Pattern) :- content:lang(en), !, msg_en_(Key, Pattern).
msg_(Key, Pattern) :- msg_zh_(Key, Pattern).

msg_zh_(unknown_cmd,      '无法识别命令：~w。输入 instructions 查看帮助。~n').
msg_zh_(unknown_command,  '无法识别命令：~q。~n').
msg_zh_(rejected_prefix,  '  动作未执行（不消耗回合）：~w。~n').
msg_zh_(turn_line,        '~n  [回合 ~w · 灯火 ~w]~n').

msg_en_(unknown_cmd,      'Unrecognised command: ~w. Type instructions for the command list.~n').
msg_en_(unknown_command,  'Unrecognised command: ~q.~n').
% 英文这句末尾不补句号：reject_text_en 自己已经带了句号，
% 两边都加会打出「here..」这种双句号。
msg_en_(rejected_prefix,  '  Action not taken (no round spent): ~w~n').
msg_en_(turn_line,        '~n  [round ~w · lantern ~w]~n').

print_outcome_(rejected(Reason)) :-
    !,
    (   catch(reject_text(Reason, Text), _, fail)
    ->  true
    ;   format(atom(Text), '~w', [Reason])
    ),
    msg_(rejected_prefix, Pattern),
    format(Pattern, [Text]).
print_outcome_(completed(PlayerEvents, EnemyEvents)) :-
    ui:show_player_events(PlayerEvents),
    ui:show_events(EnemyEvents),
    turn(Turn),
    lantern_energy(Energy),
    msg_(turn_line, Pattern),
    format(Pattern, [Turn, Energy]).

% ---------------------------------------------------------------------------
% 文本界面：实现全部委托给 ui.pl（负责人：丁）
%
%   原 v1 在甲侧直接打印中文，用于丁的界面完成前联调；现改为委托调用，
%   谓词名与调用点保持不变，行为完全由 ui.pl 决定。
%   ui.pl 的五个规定谓词之外，另加 show_banner/show_room/show_player_events/
%   show_final 四个，覆盖甲侧原有的输出点。
% ---------------------------------------------------------------------------

print_banner_ :- ui:show_banner.

instructions :- ui:show_instructions.

%% rules is det.
%  玩法规则：玩家的目标 + 两个对手的详细行为 + 道具。
%  数据只有一份（content:rule_section/4），网页右上角的「查看规则」走的是
%  同一批事实，所以两个界面不会各说各话。
rules :- ui:show_rules.

look :- ui:show_room.

status :- ui:show_state.

print_inventory_ :- ui:show_inventory.

print_map_ :- ui:show_map.

print_final_if_finished_ :-
    game_status(Status),
    (   Status == running
    ->  true
    ;   ui:show_final
    ).
