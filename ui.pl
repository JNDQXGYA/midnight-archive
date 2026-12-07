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
          , show_rules/0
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

%% ui_line(+Key, +Value) is det.
%  状态面板的一行：字段名按当前语言取，值原样打印。
%  保留 line/2 不动 —— 它是排版原语，不该知道语言这回事。
ui_line(Key, Value) :-
    ui_t(Key, Label),
    line(Label, Value).

% ===========================================================================
% 0. ui_t/2 -- 终端排版自己的标签
%
%    这些不是剧情文本（剧情在 content / content_en），而是「排版用的字」：
%    「地上：」「出口：」「重量」这类。所以不放进 content 那张剧情表。
%
%    分派方式与 content.pl 一致：英文子句在前并 cut，lang 不是 en 时落回中文。
% ===========================================================================

ui_t(Key, Text) :- content:lang(en), !, ui_t_en(Key, Text).
ui_t(Key, Text) :- ui_t_zh(Key, Text).

ui_t_zh(instr_head,       '  命令（未标注者消耗 1 回合与 1 点灯火）：').
ui_t_zh(cost_note,        '  [耗 1 回合]').
ui_t_zh(rules_head,       '玩法规则').
ui_t_zh(rule_sep,         '：').
ui_t_zh(sep_list,         '、').
ui_t_zh(sep_part,         '，').
ui_t_zh(floor_empty,      '  地上：空。').
ui_t_zh(floor_prefix,     '  地上：').
ui_t_zh(exit_none,        '  出口：无。').
ui_t_zh(exit_prefix,      '  出口：').
ui_t_zh(adv_none,         '  对手：无。').
ui_t_zh(adv_prefix,       '  对手：').
ui_t_zh(adv_link,         '在').
ui_t_zh(adv_dead,         '（已倒下）').
ui_t_zh(map_legend,       '  @ = 你').
ui_t_zh(state_head,       '  状态').
ui_t_zh(f_room,           '位置').
ui_t_zh(f_phase,          '阶段').
ui_t_zh(f_turn,           '回合').
ui_t_zh(f_gate,           '闸门').
ui_t_zh(f_mark,           '标记').
ui_t_zh(f_pack,           '背包').
ui_t_zh(f_floor,          '地上').
ui_t_zh(f_adv,            '对手').
ui_t_zh(f_status,         '局面').
ui_t_zh(f_lantern,        '灯火').
ui_t_zh(f_core,           '星核').
ui_t_zh(f_key,            '钥匙').
ui_t_zh(v_held,           '在你手上').
ui_t_zh(v_thief_holds,    '在盗影手上').
ui_t_zh(v_vaulted,        '已入库').
ui_t_zh(v_missing,        '不见了').
ui_t_zh(v_empty,          '空').
ui_t_zh(count_pieces,     '~w 件').
ui_t_zh(inv_empty,        '  背包：空（0 / ~w）').
ui_t_zh(inv_head,         '  背包：~w 件，共 ~w / ~w').
ui_t_zh(h_item,           '物品').
ui_t_zh(h_weight,         '重量').
ui_t_zh(h_desc,           '说明').
ui_t_zh(no_enemy_action,  '  对手没有动作。').
ui_t_zh(win_line1,        '  你跨出了档案馆。').
ui_t_zh(win_line2,        '  星核在你手里，日光在身后。').
ui_t_zh(win_line3,        '  共 ~w 回合，剩余灯火 ~w。').
ui_t_zh(lose_prefix,      '  失败：').
ui_t_zh(full_stop,        '。').
ui_t_zh(st_running,       '进行中').
ui_t_zh(st_won,           '已逃脱').
ui_t_zh(st_lost,          '已失败').

ui_t_en(instr_head,       '  Commands (unmarked ones cost 1 round and 1 lantern point):').
ui_t_en(cost_note,        '  [1 round]').
ui_t_en(rules_head,       'Rules').
ui_t_en(rule_sep,         ': ').
ui_t_en(sep_list,         ', ').
ui_t_en(sep_part,         ', ').
ui_t_en(floor_empty,      '  On the floor: nothing.').
ui_t_en(floor_prefix,     '  On the floor: ').
ui_t_en(exit_none,        '  Exits: none.').
ui_t_en(exit_prefix,      '  Exits: ').
ui_t_en(adv_none,         '  Opponents: none.').
ui_t_en(adv_prefix,       '  Opponents: ').
ui_t_en(adv_link,         ' in ').
ui_t_en(adv_dead,         ' (down)').
ui_t_en(map_legend,       '  @ = you').
ui_t_en(state_head,       '  Status').
ui_t_en(f_room,           'Room').
ui_t_en(f_phase,          'Phase').
ui_t_en(f_turn,           'Round').
ui_t_en(f_gate,           'Gate').
ui_t_en(f_mark,           'Mark').
ui_t_en(f_pack,           'Pack').
ui_t_en(f_floor,          'Floor').
ui_t_en(f_adv,            'Opponents').
ui_t_en(f_status,         'Outcome').
ui_t_en(f_lantern,        'Lantern').
ui_t_en(f_core,           'Star Core').
ui_t_en(f_key,            'Key').
ui_t_en(v_held,           'in your hands').
ui_t_en(v_thief_holds,    'in the Thief''s hands').
ui_t_en(v_vaulted,        'vaulted').
ui_t_en(v_missing,        'gone').
ui_t_en(v_empty,          'empty').
ui_t_en(count_pieces,     '~w item(s)').
ui_t_en(inv_empty,        '  Pack: empty (0 / ~w)').
ui_t_en(inv_head,         '  Pack: ~w item(s), ~w / ~w total').
ui_t_en(h_item,           'Item').
ui_t_en(h_weight,         'Weight').
ui_t_en(h_desc,           'Notes').
ui_t_en(no_enemy_action,  '  The opponents do nothing.').
ui_t_en(win_line1,        '  You stepped out of the archive.').
ui_t_en(win_line2,        '  The star core is in your hands, and daylight is behind you.').
ui_t_en(win_line3,        '  ~w rounds, ~w lantern points left.').
ui_t_en(lose_prefix,      '  Defeat: ').
ui_t_en(full_stop,        '.').
ui_t_en(st_running,       'running').
ui_t_en(st_won,           'escaped').
ui_t_en(st_lost,          'failed').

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
    ui_t(instr_head, InstrHead),
    format("~w~n", [InstrHead]),
    forall(command_group(Group, Title), show_command_group_(Group, Title)),
    nl.

show_command_group_(Group, Title) :-
    format("~n  ~w~n", [Title]),
    forall(command(Group, Syntax, Help, Cost),
           show_command_(Syntax, Help, Cost)).

show_command_(Syntax, Help, Cost) :-
    pad(Syntax, 22, SyntaxPadded),
    (   Cost == yes -> ui_t(cost_note, Note)
    ;   Note = ''
    ),
    format("    ~w~w~w~n", [SyntaxPadded, Help, Note]).

% ===========================================================================
% 2b. show_rules/0
%     玩法规则。与网页右上角「查看规则」共用 content:rule_section/4，
%     所以两边永远说的是同一件事 —— 改玩法只需改一处。
% ===========================================================================

show_rules :-
    nl,
    ui_t(rules_head, RulesHead),
    format("  ~w~n", [RulesHead]),
    rule3,
    forall(rule_section(Key, Title, Tagline, Items),
           show_rule_section_(Key, Title, Tagline, Items)),
    nl.

show_rule_section_(Key, Title, Tagline, Items) :-
    nl,
    format("  ◆ ~w  ~w~n", [Title, Tagline]),
    (   Key == player -> format("  ~w~n", ['──────────────────────────────────────────'])
    ;   format("  ~w~n", ['──────────────────────────────────────────'])
    ),
    forall(member(Item, Items), show_rule_item_(Item)).

show_rule_item_(Item) :-
    (   rule_compound_(Item, Label, Text)
    ->  ui_t(rule_sep, Sep),
        format("    ~w~w~w~n", [Label, Sep, Text])
    ;   format("    · ~w~n", [Item])
    ).

% `=..` 对任何 Atom 都会"成功"（atom =.. [atom]），所以必须确认真的是 Compound，
% 否则普通要点会被拆成「整段列表的头：尾」这种乱码。
rule_compound_(Item, Label, Text) :-
    nonvar(Item),
    Item =.. [_, Label, Text].

rule3 :- format("  ~w~n", ['══════════════════════════════════════════']).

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
    ->  ui_t(floor_empty, Empty), format("~w~n", [Empty])
    ;   findall(Name, (member(I, Items), item_title(I, Name)), Names),
        ui_t(sep_list, Sep),
        atomic_list_concat(Names, Sep, Joined),
        ui_t(floor_prefix, Prefix),
        ui_t(full_stop, Stop),
        format("~w~w~w~n", [Prefix, Joined, Stop])
    ).

exits_(Room) :-
    findall(Text, (path(Room, Dir, To),
                   direction_title(Dir, DirName),
                   room_title(To, ToName),
                   format(atom(Text), '~w→~w', [DirName, ToName])), Parts),
    (   Parts == []
    ->  ui_t(exit_none, None), format("~w~n", [None])
    ;   atomic_list_concat(Parts, '  ', Joined),
        ui_t(exit_prefix, Prefix),
        format("~w~w~n", [Prefix, Joined])
    ).

adversaries_ :-
    ui_t(adv_link, Link),
    findall(Text, (adversary_at(Who, Room),
                   adversary_text_(Who, Room, Link, Text)), Parts),
    (   Parts == []
    ->  ui_t(adv_none, None), format("~w~n", [None])
    ;   ui_t(sep_part, Sep),
        atomic_list_concat(Parts, Sep, Joined),
        ui_t(adv_prefix, Prefix),
        ui_t(full_stop, Stop),
        format("~w~w~w~n", [Prefix, Joined, Stop])
    ).

%% adversary_text_(+Who, +Room, +Link, -Text) is det.
%  对手一行字。盗影出局后仍留在原地，末尾标一句「已倒下」。
adversary_text_(Who, Room, Link, Text) :-
    adversary_title(Who, WhoName),
    room_title(Room, RoomName),
    (   Who == thief,
        catch(npc_v2:thief_dead, _, fail)
    ->  ui_t(adv_dead, Dead),
        format(atom(Text), '~w~w~w~w', [WhoName, Link, RoomName, Dead])
    ;   format(atom(Text), '~w~w~w', [WhoName, Link, RoomName])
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
%       +----------+   +----------+   +----------+   +----------+
%       |   库房   |---|  档案室  |---|   大厅   |---|  天文室  |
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
%
%  【v2 之后】排版不再写死房间名，而是按 world:room_pos/3 把房间摆成网格：
%  y 相同的算一排、x 相同的算一列，横向/纵向相邻且 path/3 里真的有路才画线。
%  这样七间房的 v1 图、九间房的 v2 图、以及随机模板都是同一套代码画出来的，
%  不会再出现「随机布局时字符画和实际能走的路对不上」。
% ===========================================================================

show_map :-
    nl,
    i_am_at(Player),
    map_rows_(Rows),
    draw_rows_(Rows, Player),
    ui_t(map_legend, Legend),
    format("~n~w~n", [Legend]).

%% map_rows_(-Rows) is det.
%  Rows = [Row, ...]，Row = [Room-(X, Up, Down), ...]，按 x 升序。
%  X 是方框起始显示列（6 + 15 * 列号），Up/Down 表示上/下边有没有竖线接口。
map_rows_(Rows) :-
    findall(Y, room_pos(_, _, Y), Ys0), sort(Ys0, Ys),
    findall(X, room_pos(_, X, _), Xs0), sort(Xs0, Xs),
    findall(Row, (member(Y, Ys), map_row_(Ys, Xs, Y, Row)), Rows).

%% map_row_(+Ys, +Xs, +Y, -Row) is det.
%  Row 按显示列从左到右排好（keysort on X）。
%  这一步不能省：render_line_/2 是「按 X 递增推进光标」的，只要有一条乱序，
%  它就会把后面的方框贴到错误的位置。固定图时代房间的断言顺序恰好是从左到右，
%  所以一直没暴露；随机摆图之后房间顺序是洗过的，必须在这里排一次。
map_row_(Ys, Xs, Y, Row) :-
    findall(X-Room-Up-Down,
            ( room_pos(Room, RX, Y),
              nth0(Col, Xs, RX),
              X is 6 + 15 * Col,
              vertical_link_(Room, Ys, RX, Y, up, Up),
              vertical_link_(Room, Ys, RX, Y, down, Down) ),
            Pairs),
    keysort(Pairs, Sorted),
    findall(Room-(X, Up, Down), member(X-Room-Up-Down, Sorted), Row).

%% vertical_link_(+Room, +Ys, +RX, +RY, +Which, -Link) is det.
%  该房间正上/正下方紧邻的房间（同一列、相邻两排）之间是否有路。
vertical_link_(Room, Ys, RX, RY, Which, Link) :-
    (   neighbour_row_(Ys, RY, Which, NY),
        room_pos(Other, RX, NY),
        (   Which == up
        ->  path(Other, s, Room)
        ;   path(Room, s, Other)
        )
    ->  Link = yes
    ;   Link = none
    ).

neighbour_row_(Ys, RY, up, NY) :-
    nth0(I, Ys, RY),
    I > 0,
    I1 is I - 1,
    nth0(I1, Ys, NY).
neighbour_row_(Ys, RY, down, NY) :-
    nth0(I, Ys, RY),
    I1 is I + 1,
    nth0(I1, Ys, NY).

draw_rows_([], _).
draw_rows_([Row|Rest], Player) :-
    draw_row_(Row, Player),
    (   Rest = [Next|_]
    ->  draw_links_(Row, Next)
    ;   true
    ),
    draw_rows_(Rest, Player).

%% draw_links_(+Upper, +Lower) is det.
%  两排之间的竖线：上排里「下方有路」的房间，在方框缺口处（第 6 列）画一根 |。
draw_links_(Upper, _Lower) :-
    findall(Col-'|', (member(_-(X, _, yes), Upper), Col is X + 6), Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

draw_row_(RowSpec, Player) :-
    row_edges_(RowSpec, top),
    row_middle_(RowSpec, Player),
    row_edges_(RowSpec, bot).

row_edges_(RowSpec, Which) :-
    findall(X-Atom, (member(_-(X, Up, Down), RowSpec),
                     (   Which == top
                     ->  Link = Up
                     ;   Link = Down
                     ),
                     edge_atom_(Link, Atom)), Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

edge_atom_(none, '+----------+').
edge_atom_(yes,  '+-----+----+').

row_middle_(RowSpec, Player) :-
    findall(X-Atom, (member(Room-(X, _, _), RowSpec),
                     box_middle_(Room, Player, Atom)), Boxes),
    findall(LinkX-'---',
            ( nth0(I, RowSpec, R1-(X1, _, _)),
              I2 is I + 1,
              nth0(I2, RowSpec, R2-(X2, _, _)),
              X2 =:= X1 + 15,
              (   path(R1, e, R2)
              ;   path(R2, e, R1)
              ),
              LinkX is X1 + 12 ), Links),
    append(Boxes, Links, Unsorted),
    keysort(Unsorted, Items),
    render_line_(Items, Line),
    format("  ~w~n", [Line]).

box_middle_(Room, Player, Atom) :-
    room_title(Room, Name),
    center(Name, 9, Padded),
    (   Room == Player       -> Mark = '@'
    ;   dead_thief_at_(Room) -> Mark = 'x'
    ;   Mark = ' '
    ),
    atomic_list_concat(['|', Padded, Mark, '|'], Atom).

%% dead_thief_at_(+Room) is semidet.
%  盗影出局后仍留在它倒下的房间。终端没有颜色，用 x 顶替 Web 端的灰点。
dead_thief_at_(Room) :-
    catch(npc_v2:thief_dead, _, fail),
    adversary_at(thief, Room).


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
    ui_t(state_head, StateHead),
    format("~w~n", [StateHead]),
    rule,
    i_am_at(Room), room_title(Room, RoomName),
    ui_line(f_room, RoomName),
    phase(Phase), phase_title(Phase, PhaseText),
    ui_line(f_phase, PhaseText),
    core_line_,
    key_line_,
    lantern_,
    turn(Turn),
    ui_line(f_turn, Turn),
    gate_state(Gate), gate_title(Gate, GateText),
    ui_line(f_gate, GateText),
    carrier_status(Carrier), carrier_title(Carrier, CarrierText),
    ui_line(f_mark, CarrierText),
    inventory_line_,
    here_items_line_,
    adversary_line_,
    game_line_,
    rule2.

%% core_line_ is det.
%  星核的位置始终公开：在你手上、在盗影手上、落在某间房，或已经入库。
%  网页端在地图上画菱形标记，这里是终端版的同一条信息 —— 两个界面一致。
core_line_ :-
    (   inventory(Items), memberchk(star_core, Items)
    ->  ui_t(v_held, Held), ui_line(f_core, Held)
    ;   enemy_holding(thief, star_core)
    ->  ui_t(v_thief_holds, Held), ui_line(f_core, Held)
    ;   at(star_core, Room)
    ->  room_title(Room, Name),
        ui_line(f_core, Name)
    ;   ui_t(v_vaulted, Vaulted), ui_line(f_core, Vaulted)
    ).

%% key_line_ is det.
%  钥匙的位置同样公开：和星核一起构成胜利条件，玩家不该靠碰运气找它。
key_line_ :-
    (   inventory(Items), memberchk(brass_key, Items)
    ->  ui_t(v_held, Held), ui_line(f_key, Held)
    ;   at(brass_key, Room)
    ->  room_title(Room, Name),
        ui_line(f_key, Name)
    ;   ui_t(v_missing, Missing), ui_line(f_key, Missing)
    ).

lantern_ :-
    lantern_energy(Energy),    lantern_capacity(Capacity),
    lantern_bar_(Energy, Capacity, Bar),
    format(atom(Value), '~w  ~w / ~w', [Bar, Energy, Capacity]),
    ui_line(f_lantern, Value).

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
    ->  ui_t(v_empty, Empty),
        format(atom(Value), '~w · ~w / ~w', [Empty, Weight, Capacity])
    ;   count_label_(Count, CountText),
        format(atom(Value), '~w · ~w / ~w', [CountText, Weight, Capacity])
    ),
    ui_line(f_pack, Value).

count_label_(Count, Text) :-
    ui_t(count_pieces, Pattern),
    format(atom(Text), Pattern, [Count]).

here_items_line_ :-
    i_am_at(Room),
    findall(Name, (at(Item, Room), item_title(Item, Name)), Names),
    (   Names == []
    ->  ui_t(v_empty, Empty), ui_line(f_floor, Empty)
    ;   ui_t(sep_list, Sep),
        atomic_list_concat(Names, Sep, Joined),
        ui_line(f_floor, Joined)
    ).

adversary_line_ :-
    findall(Text, (adversary_at(Who, Room),
                   adversary_text_(Who, Room, ' ', Text)), Parts),
    atomic_list_concat(Parts, ' · ', Joined),
    ui_line(f_adv, Joined).

game_line_ :-
    game_status(Status),
    status_title_(Status, Text),
    ui_line(f_status, Text).

status_title_(running, T) :- ui_t(st_running, T).
status_title_(won,     T) :- ui_t(st_won, T).
status_title_(lost,    T) :- ui_t(st_lost, T).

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
    ->  ui_t(inv_empty, InvEmpty),
        format(atom(EmptyLine), InvEmpty, [Capacity]),
        format("~w~n", [EmptyLine])
    ;   ui_t(inv_head, InvHead),
        format(atom(HeadLine), InvHead, [Count, Weight, Capacity]),
        format("~w~n", [HeadLine]),
        rule,
        ui_t(h_item, HItem), pad(HItem, 14, Head1),
        ui_t(h_weight, HWeight), pad(HWeight, 6, Head2),
        ui_t(h_desc, HDesc),
        format("  ~w~w~w~n", [Head1, Head2, HDesc]),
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
    ui_t(no_enemy_action, None), format("~w~n", [None]).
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
        ui_t(win_line1, W1), format("~w~n", [W1]),
        ui_t(win_line2, W2), format("~w~n", [W2]),
        ui_t(win_line3, W3),
        format(atom(W3Line), W3, [Turn, Energy]),
        format("~w~n", [W3Line]),
        rule2
    ;   Status == lost
    ->  loss_reason(Reason),
        loss_title(Reason, ReasonText),
        nl, rule2,
        ui_t(lose_prefix, LosePrefix),
        ui_t(full_stop, Stop),
        format("~w~w~w~n", [LosePrefix, ReasonText, Stop]),
        rule2
    ;   true
    ).

% ===========================================================================
% 10. map_selfcheck/0 -- 平面图与世界拓扑一致性自检
%
%     平面图现在由 room_pos/3 + path/3 推出，但「画出来的边」仍可能和
%     「能走的边」不一致：比如某个模板里两个房间斜着相连，字符画只能画横竖线，
%     那条边就画不出来。这里把两边对一遍，对不上就指名道姓地报出来。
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

%% drawn_adjacent_(?A, ?B) is nondet.
%  字符画上真正画了线的相邻房间对：同一排相邻两列，或上下两排同一列。
drawn_adjacent_(A, B) :-
    map_rows_(Rows),
    member(Row, Rows),
    nth0(I, Row, A-(X1, _, _)),
    I2 is I + 1,
    nth0(I2, Row, B-(X2, _, _)),
    X2 =:= X1 + 15.
drawn_adjacent_(A, B) :-
    map_rows_(Rows),
    nth0(I, Rows, Row),
    I2 is I + 1,
    nth0(I2, Rows, Next),
    member(A-(X, _, yes), Row),
    member(B-(X, _, _), Next).
