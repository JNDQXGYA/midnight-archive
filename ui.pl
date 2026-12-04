/*  ui.pl -- 地图、状态、命令帮助与事件输出。负责人：丁。
 *
 *  分工边界：本模块只读状态、绝不修改状态，也不 assert 任何事实。
 *  midnight_archive.pl 负责"读命令"，本模块负责"说话"。
 *
 *  对外谓词（midnight_archive.pl 用它们替换临时输出）：
 *      show_banner/0          开场标题
 *      show_instructions/0    命令表（不耗回合）
 *      show_room/0            当前房间：描述、地上物品、出口、对手（不耗回合）
 *      show_map/0             档案馆平面图（不耗回合）
 *      show_state/0           完整状态面板（不耗回合）
 *      show_inventory/0       背包明细（不耗回合）
 *      show_player_events/1   玩家动作产生的事件
 *      show_events/1          对手回合产生的六类事件
 *      show_final/0           胜负结算
 *
 *  依赖甲侧接口（均已实现）：world:room/1、path/3、item_weight/2、
 *  inventory_capacity/1、lantern_capacity/1；game_state 的十一个状态谓词
 *  与 inventory_weight/1。
 *
 *  【中文对齐】一个汉字在终端占两列，而 format/2 的 ~t 按字符数填充，
 *  直接用会把方框撑歪。本文件所有排版都走 display_width/2 计算显示宽度，
 *  再由 pad/3、center/3 手工补空格。
 */

:- module(ui,
          [ show_banner/0
          , show_instructions/0
          , show_room/0
          , show_map/0
          , show_state/0
          , show_inventory/0
          , show_player_events/1
          , show_events/1
          , show_command_echo/1
          , show_move/0
          , show_final/0
          ]).

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(world).
:- use_module(game_state).
:- use_module(content).

% ===========================================================================
% 0. 排版基础
% ===========================================================================

%% display_width(+Atom, -Cols) is det.
%  终端显示宽度：ASCII 记 1 列，其余（汉字、全角标点）记 2 列。
display_width(Atom, Cols) :-
    atom_codes(Atom, Codes),
    foldl(char_cols_, Codes, 0, Cols).

char_cols_(Code, Acc0, Acc) :-
    (   Code > 127 -> Acc is Acc0 + 2
    ;   Acc is Acc0 + 1
    ).

%% pad(+Atom, +TargetCols, -Padded) is det.
%  右侧补空格到目标显示宽度；已超宽则原样返回。
pad(Atom, Target, Padded) :-
    display_width(Atom, Width),
    (   Width >= Target
    ->  Padded = Atom
    ;   Fill is Target - Width,
        format(atom(Spaces), '~*c', [Fill, 32]),
        atom_concat(Atom, Spaces, Padded)
    ).

%% center(+Atom, +TargetCols, -Padded) is det.
center(Atom, Target, Padded) :-
    display_width(Atom, Width),
    (   Width >= Target
    ->  Padded = Atom
    ;   Fill is Target - Width,
        Left is Fill // 2,
        Right is Fill - Left,
        format(atom(Padded0), '~*c', [Left, 32]),
        format(atom(Padded1), '~*c', [Right, 32]),
        atomic_list_concat([Padded0, Atom, Padded1], Padded)
    ).

rule(Eq) :-
    length(Codes, 60),
    maplist(=(Eq), Codes),
    atom_codes(Line, Codes),
    format("  ~w~n", [Line]).

rule :- rule(0'-).
rule2 :- rule(0'=).

line(Label, Value) :-
    pad(Label, 11, LPadded),
    format("  ~w ~w~n", [LPadded, Value]).

% ===========================================================================
% 1. show_banner/0
% ===========================================================================

show_banner :-
    nl,
    rule2,
    game_title(Title),
    game_subtitle(Subtitle),
    format("  ~w~n", [Title]),
    format("  ~w~n", [Subtitle]),
    rule2.

% ===========================================================================
% 2. show_instructions/0
%     课程明确要求 start. 必须先打印可用命令，缺这一项直接罚分。
% ===========================================================================

show_instructions :-
    nl,
    format("  命令（未标注者消耗 1 回合与 1 点灯火）：~n", []),
    forall(command_group(Group, Title), show_command_group_(Group, Title)),
    nl.

show_command_group_(Group, Title) :-
    format("~n  ~w~n", [Title]),
    forall(command(Group, Syntax, Help, Cost),
           show_command_(Syntax, Help, Cost)).

show_command_(Syntax, Help, Cost) :-
    pad(Syntax, 22, SyntaxPadded),
    (   Cost == yes -> Note = '  [耗 1 回合]'
    ;   Note = ''
    ),
    format("    ~w~w~w~n", [SyntaxPadded, Help, Note]).

% ===========================================================================
% 3. show_room/0 -- 当前房间
% ===========================================================================

show_room :-
    nl,
    i_am_at(Room),
    room_title(Room, Title),
    room_desc(Room, Desc),
    format("【~w】~n", [Title]),
    format("  ~w~n", [Desc]),
    here_items_,
    exits_(Room),
    adversaries_.

here_items_ :-
    i_am_at(Room),
    findall(Item, at(Item, Room), Items),
    (   Items == []
    ->  format("  地上：空。~n", [])
    ;   findall(Name, (member(I, Items), item_title(I, Name)), Names),
        atomic_list_concat(Names, '、', Joined),
        format("  地上：~w。~n", [Joined])
    ).

exits_(Room) :-
    findall(Text, (path(Room, Dir, To),
                   direction_title(Dir, DirName),
                   room_title(To, ToName),
                   format(atom(Text), '~w→~w', [DirName, ToName])), Parts),
    (   Parts == []
    ->  format("  出口：无。~n", [])
    ;   atomic_list_concat(Parts, '  ', Joined),
        format("  出口：~w~n", [Joined])
    ).

adversaries_ :-
    findall(Text, (adversary_at(Who, Room),
                   adversary_title(Who, WhoName),
                   room_title(Room, RoomName),
                   format(atom(Text), '~w在~w', [WhoName, RoomName])), Parts),
    (   Parts == []
    ->  format("  对手：无。~n", [])
    ;   atomic_list_concat(Parts, '，', Joined),
        format("  对手：~w。~n", [Joined])
    ).

%% show_move is det.
%  移动之后的完整视图：平面图在上，房间详情在下。
%  只在玩家真的换了房间时由 midnight_archive:dispatch_/1 调用；
%  拿取、使用、开锁等原地动作仍然只显示房间，避免输出被地图灌满。
show_move :-
    show_map,
    show_room.

% ===========================================================================
% 4. show_map/0 -- ASCII 平面图
%
%       +----------+   +----------+   +-----+----+   +-----+----+
%       |   库房   |---|  档案室  |---|   大厅   @|---|  天文室  |
%       +----------+   +----------+   +-----+----+   +-----+----+
%                                            |             |
%                                       +----+-----+  +----+-----+
%                                       |   入口   |--|   长廊   |
%                                       +----------+  +----+-----+
%                                                          |
%                                                     +----+-----+
%                                                     |   闸门   |
%                                                     +----------+
%
%  方框固定 12 显示列宽、3 行高；垂直连接点固定在框内第 6 列（0 基）。
%  所有行由代码按坐标拼装，不手打空格 —— 改房间名不会破坏对齐。
% ===========================================================================

show_map :-
    nl,
    i_am_at(Player),
    map_row_1(R1), draw_row_(R1, Player),
    draw_links_([42, 57]),
    map_row_2(R2), draw_row_(R2, Player),
    draw_links_([57]),
    map_row_3(R3), draw_row_(R3, Player),
    format("~n  @ = 你~n", []).

map_row_1([vault-       (6,  none, none),
           archive-     (21, none, none),
           atrium-      (36, none, down),
           observatory- (51, none, down)]).

map_row_2([entrance- (36, up, none),
           gallery-  (51, up, down)]).

map_row_3([gatehouse- (51, up, none)]).

draw_row_(RowSpec, Player) :-
    row_edges_(RowSpec, top),
    row_middle_(RowSpec, Player),
    row_edges_(RowSpec, bot).

row_edges_(RowSpec, Which) :-
    findall(X-Atom, (member(_-(X, TopLink, BotLink), RowSpec),
                     edge_link_(Which, TopLink, BotLink, Link),
                     edge_atom_(Link, Atom)), Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

edge_link_(top, TopLink, _, TopLink).
edge_link_(bot, _, BotLink, BotLink).

edge_atom_(none, '+----------+').
edge_atom_(up,   '+-----+----+').
edge_atom_(down, '+-----+----+').

row_middle_(RowSpec, Player) :-
    findall(X-Atom, (member(Room-(X, _, _), RowSpec),
                     box_middle_(Room, Player, Atom)), Boxes),
    findall(LinkX-'---', (nth0(I, RowSpec, _-(X1, _, _)),
                          I2 is I + 1,
                          nth0(I2, RowSpec, _-(X2, _, _)),
                          X2 =:= X1 + 15,
                          LinkX is X1 + 12), Links),
    append(Boxes, Links, Unsorted),
    keysort(Unsorted, Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

box_middle_(Room, Player, Atom) :-
    room_title(Room, Name),
    center(Name, 9, Padded),
    (   Room == Player -> Mark = '@' ; Mark = ' ' ),
    atomic_list_concat(['|', Padded, Mark, '|'], Atom).

draw_links_(Cols) :-
    findall(Col-'|', member(Col, Cols), Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

%% render_line_(+Items, -Line) is det.
%  Items 是 X-Atom 对（按 X 升序），按显示列拼接，空隙补空格。
render_line_(Items, Line) :-
    render_line_loop_(Items, 0, [], Parts),
    atomic_list_concat(Parts, Line).

render_line_loop_([], _, Acc, Acc).
render_line_loop_([X-Atom|Rest], Cursor, Acc, Out) :-
    Gap is X - Cursor,
    (   Gap > 0 -> format(atom(Padding), '~*c', [Gap, 32]) ; Padding = '' ),
    display_width(Atom, Width),
    Next is Cursor + Gap + Width,
    append(Acc, [Padding, Atom], Acc1),
    render_line_loop_(Rest, Next, Acc1, Out).

% ===========================================================================
% 5. show_state/0 -- 状态面板
% ===========================================================================

show_state :-
    nl,
    rule2,
    format("  状态~n", []),
    rule,
    i_am_at(Room), room_title(Room, RoomName),
    line('位置', RoomName),
    phase(Phase), phase_title(Phase, PhaseText),
    line('阶段', PhaseText),
    lantern_,
    turn(Turn),
    line('回合', Turn),
    gate_state(Gate), gate_title(Gate, GateText),
    line('闸门', GateText),
    carrier_status(Carrier), carrier_title(Carrier, CarrierText),
    line('标记', CarrierText),
    inventory_line_,
    here_items_line_,
    adversary_line_,
    game_line_,
    rule2.

lantern_ :-
    lantern_energy(Energy),
    lantern_capacity(Capacity),
    lantern_bar_(Energy, Capacity, Bar),
    format(atom(Value), '~w  ~w / ~w', [Bar, Energy, Capacity]),
    line('灯火', Value).

lantern_bar_(Energy, Capacity, Bar) :-
    Filled is max(0, min(Energy, Capacity)),
    Empty is Capacity - Filled,
    length(FilledCodes, Filled), maplist(=(0'#), FilledCodes),
    length(EmptyCodes, Empty),   maplist(=(0'-), EmptyCodes),
    append(FilledCodes, EmptyCodes, Codes),
    atom_codes(Bar, Codes).

inventory_line_ :-
    inventory(Items),
    length(Items, Count),
    inventory_weight(Weight),
    inventory_capacity(Capacity),
    (   Count =:= 0
    ->  format(atom(Value), '空 · ~w / ~w', [Weight, Capacity])
    ;   count_label_(Count, CountText),
        format(atom(Value), '~w · ~w / ~w', [CountText, Weight, Capacity])
    ),
    line('背包', Value).

count_label_(Count, Text) :-
    format(atom(Text), '~w 件', [Count]).

here_items_line_ :-
    i_am_at(Room),
    findall(Name, (at(Item, Room), item_title(Item, Name)), Names),
    (   Names == []
    ->  line('地上', '空')
    ;   atomic_list_concat(Names, '、', Joined),
        line('地上', Joined)
    ).

adversary_line_ :-
    findall(Text, (adversary_at(Who, Room),
                   adversary_title(Who, WhoName),
                   room_title(Room, RoomName),
                   format(atom(Text), '~w ~w', [WhoName, RoomName])), Parts),
    atomic_list_concat(Parts, ' · ', Joined),
    line('对手', Joined).

game_line_ :-
    game_status(Status),
    status_title_(Status, Text),
    line('局面', Text).

status_title_(running, '进行中').
status_title_(won,     '已逃脱').
status_title_(lost,    '已失败').

% ===========================================================================
% 6. show_inventory/0
% ===========================================================================

show_inventory :-
    nl,
    rule2,
    inventory(Items),
    inventory_weight(Weight),
    inventory_capacity(Capacity),
    length(Items, Count),
    (   Count =:= 0
    ->  format("  背包：空（0 / ~w）~n", [Capacity])
    ;   format("  背包：~w 件，共 ~w / ~w~n", [Count, Weight, Capacity]),
        rule,
        pad('物品', 14, Head1),
        pad('重量', 6, Head2),
        format("  ~w~w~w~n", [Head1, Head2, '说明']),
        forall(member(Item, Items), inventory_row_(Item))
    ),
    rule2.

inventory_row_(Item) :-
    item_title(Item, Name),
    item_weight(Item, Weight),
    item_desc(Item, Desc),
    pad(Name, 14, NamePadded),
    number_codes(Weight, WeightCodes),
    atom_codes(WeightAtom, WeightCodes),
    pad(WeightAtom, 5, WeightPadded),
    format("  ~w~w~w~n", [NamePadded, WeightPadded, Desc]).

% ===========================================================================
% 7. show_player_events/1 与 show_events/1
%
%     玩家事件项来自 player_actions:perform/3 的 completed(PlayerEvents, _)。
%     对手事件项由丙的 adversary_execution.pl 输出（INTERFACE.md 第 4 节）：
%       enemy_action(Action) invalid_action(Action) replan(Reason)
%       fallback(Reason)     enemy_wait(Reason)     game_message(Atom)
% ===========================================================================

show_player_events(Events) :-
    forall(member(Event, Events),
           (   player_event_text(Event, Text),
               format("  · ~w~n", [Text])
           )).

show_events([]) :-
    !,
    format("  对手没有动作。~n", []).
show_events(Events) :-
    is_list(Events),
    !,
    forall(member(Event, Events),
           (   enemy_event_text(Event, Text),
               format("  × ~w~n", [Text])
           )).
show_events(Event) :-
    enemy_event_text(Event, Text),
    format("  × ~w~n", [Text]).

% ===========================================================================
% 8. show_command_echo/1 -- 命令回显
%
%    自动执行（start/1、start/2）时把内部 term 还原成玩家实际会敲的语法，
%    这样 transcript 才能同时显示「输入了什么」和「系统回答了什么」，
%    符合课程对 transcript 的要求。
% ===========================================================================

show_command_echo(Command) :-
    command_echo_text(Command, Text),
    format("~narchive> ~w~n", [Text]).

command_echo_text(go(Direction), Text) :-
    !, format(atom(Text), 'go ~w', [Direction]).
command_echo_text(take(Item), Text) :-
    !, format(atom(Text), 'take ~w', [Item]).
command_echo_text(drop(Item), Text) :-
    !, format(atom(Text), 'drop ~w', [Item]).
command_echo_text(use(Item), Text) :-
    !, format(atom(Text), 'use ~w', [Item]).
command_echo_text(unlock, 'unlock') :- !.
command_echo_text(escape, 'escape') :- !.
command_echo_text(wait, 'wait') :- !.
command_echo_text(look, 'look') :- !.
command_echo_text(status, 'status') :- !.
command_echo_text(inventory, 'inventory') :- !.
command_echo_text(map, 'map') :- !.
command_echo_text(instructions, 'instructions') :- !.
command_echo_text(Command, Text) :-
    format(atom(Text), '~w', [Command]).

% ===========================================================================
% 9. show_final/0
% ===========================================================================

show_final :-
    game_status(Status),
    (   Status == won
    ->  turn(Turn), lantern_energy(Energy),
        nl, rule2,
        format("  你跨出了档案馆。~n", []),
        format("  星核在你手里，日光在身后。~n", []),
        format("  共 ~w 回合，剩余灯火 ~w。~n", [Turn, Energy]),
        rule2
    ;   Status == lost
    ->  loss_reason(Reason),
        loss_title(Reason, ReasonText),
        nl, rule2,
        format("  失败：~w。~n", [ReasonText]),
        rule2
    ;   true
    ).

% ===========================================================================
% 10. map_selfcheck/0 -- 平面图与世界拓扑一致性自检
%
%     平面图的房间坐标是硬编码的视觉资产。若甲调整了 world:path/3，
%     这里会立刻指出「画出来的边」和「能走的边」对不上。
%     联调时手动执行 ?- ui:map_selfcheck.
% ===========================================================================

map_selfcheck :-
    (   catch(findall(Pair, (path(A, _, B), normalise_pair_(A, B, Pair)), E0), _, fail),
        E0 \== []
    ->  sort(E0, Walkable),
        findall(Pair, (drawn_adjacent_(A, B), normalise_pair_(A, B, Pair)), D0),
        sort(D0, Drawn),
        (   Drawn == Walkable
        ->  format("map_selfcheck: OK — ~w edges agree with path/3~n", [Drawn])
        ;   format("map_selfcheck: MISMATCH~n", []),
            forall(member(E, Drawn),
                   (   \+ memberchk(E, Walkable)
                   ->  format("  drawn but not walkable: ~w~n", [E])
                   ;   true
                   )),
            forall(member(E, Walkable),
                   (   \+ memberchk(E, Drawn)
                   ->  format("  walkable but not drawn: ~w~n", [E])
                   ;   true
                   ))
        )
    ;   format("map_selfcheck: path/3 unavailable, skipped~n", [])
    ).

normalise_pair_(A, B, A-B) :- A @< B, !.
normalise_pair_(A, B, B-A).

drawn_adjacent_(A, B) :- map_row_adjacent_(A, B).
drawn_adjacent_(A, B) :- map_column_adjacent_(A, B).

map_row_adjacent_(R1, R2) :-
    ( map_row_1(Rs) ; map_row_2(Rs) ; map_row_3(Rs) ),
    nth0(I, Rs, R1-_), I2 is I + 1, nth0(I2, Rs, R2-_).

% 上下两排之间画了竖线连接的三处
map_column_adjacent_(atrium, entrance).
map_column_adjacent_(observatory, gallery).
map_column_adjacent_(gallery, gatehouse).
