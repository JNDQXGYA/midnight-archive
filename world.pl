/*  world.pl -- 世界定义与随机布局。负责人：甲（布局随机化由丁实现）。
 *
 *  本文件保存两类东西：
 *    1. 不会变的：三套布局模板（每套 7 个坐标点及其正交连接）、物品重量、灯火上下限；
 *    2. 每局可变的：用哪套模板、哪个房间名落在哪个坐标点、玩家与对手的起点、物品位置。
 *
 *  分工方案要求「path/3 是地图唯一数据源」—— 这条成立：
 *  path/3 = 当前模板的坐标连接（tpl_edge/5）+ 房间名到坐标点的映射（room_at_/2），
 *  PDDL 的 link 事实照旧从 path/3 生成，不存在第二份拓扑。
 *
 *  七套模板的差别不只是坐标，连接关系也不同：
 *      t_grid    上排 4 间、下排 3 间，两条竖向通道，环最多；
 *      t_stair   上排 4 间，然后逐级下沉；
 *      t_lshape  上排 4 间后向南直下再折向东；
 *      t_ring    2×3 的闭合环，东侧多挂一间；
 *      t_tower   两列三层的梯子，中层向东多一间；
 *      t_cross   中心一间，四个方向各伸一条臂；
 *      t_zigzag  来回折返的一条走廊，没有岔路。
 *  所有模板的入口都在左上角 (40,60)：玩家每局从地图最边缘进入。
 *
 *  两种模式：
 *      use_layout(fixed)   固定模板 + 固定映射，与随机化之前逐字一致，测试用；
 *      use_layout(random)  随机模板 + 随机映射 + 随机起点，游戏用。
 *  都受当时的随机种子约束，所以 start(42, [...]) 可复现同一张图。
 */

:- module(world,
          [ room/1
          , path/3
          , room_pos/3
          , canvas_size/2
          , opposite_direction/2
          , vault_location/1
          , exit_location/1
          , item_weight/2
          , inventory_capacity/1
          , initial_lantern/1
          , lantern_capacity/1
          , initial_player_location/1
          , initial_adversary_location/2
          , initial_item_location/2
          , all_locations/1
          , use_layout/1
          , current_layout/1
          , current_template/1
          ]).

% 三套模板的坐标与边分散在各节，子句不连续是刻意的
:- discontiguous tpl_pos/4.
:- discontiguous edge_fact/4.
:- discontiguous tpl_entrance/2.

:- use_module(library(lists), [max_list/2]).
:- use_module(library(random), [random_permutation/2, random_member/2]).

:- dynamic room_at_/2.
:- dynamic start_pos_/2.
:- dynamic layout_mode_/1.
:- dynamic current_template_/1.

opposite_direction(n, s).
opposite_direction(s, n).
opposite_direction(e, w).
opposite_direction(w, e).

% ===========================================================================
% 模板一：上 4 下 3，两条竖向通道（原地图）
%
%   p1 --- p2 --- p3 --- p4
%                  |      |
%                  p5 --- p6 --- p7
% ===========================================================================

tpl_pos(t_grid, p1,  40,  60).
tpl_pos(t_grid, p2, 220,  60).
tpl_pos(t_grid, p3, 400,  60).
tpl_pos(t_grid, p4, 580,  60).
tpl_pos(t_grid, p5, 400, 200).
tpl_pos(t_grid, p6, 580, 200).
tpl_pos(t_grid, p7, 760, 200).

edge_fact(t_grid, p1, e, p2).
edge_fact(t_grid, p2, e, p3).
edge_fact(t_grid, p3, e, p4).
edge_fact(t_grid, p3, s, p5).
edge_fact(t_grid, p4, s, p6).
edge_fact(t_grid, p5, e, p6).
edge_fact(t_grid, p6, e, p7).

tpl_entrance(t_grid, p1).

% ===========================================================================
% 模板二：阶梯（截图里的那种分布）
%
%   q1 --- q2 --- q3 --- q4
%                  |
%                  q5 --- q6
%                          |
%                          q7
% ===========================================================================

tpl_pos(t_stair, q1,  40,  60).
tpl_pos(t_stair, q2, 220,  60).
tpl_pos(t_stair, q3, 400,  60).
tpl_pos(t_stair, q4, 580,  60).
tpl_pos(t_stair, q5, 400, 200).
tpl_pos(t_stair, q6, 580, 200).
tpl_pos(t_stair, q7, 580, 340).

edge_fact(t_stair, q1, e, q2).
edge_fact(t_stair, q2, e, q3).
edge_fact(t_stair, q3, e, q4).
edge_fact(t_stair, q3, s, q5).
edge_fact(t_stair, q5, e, q6).
edge_fact(t_stair, q6, s, q7).

% 入口同样固定在左上角，保证玩家每局都从地图最边缘进入
tpl_entrance(t_stair, q1).

% ===========================================================================
% 模板三：L 形，上排之后向南直下再折向东
%
%   r1 --- r2 --- r3 --- r4
%                  |
%                  r5
%                  |
%                  r6 --- r7
% ===========================================================================

tpl_pos(t_lshape, r1,  40,  60).
tpl_pos(t_lshape, r2, 220,  60).
tpl_pos(t_lshape, r3, 400,  60).
tpl_pos(t_lshape, r4, 580,  60).
tpl_pos(t_lshape, r5, 400, 200).
tpl_pos(t_lshape, r6, 400, 340).
tpl_pos(t_lshape, r7, 580, 340).

edge_fact(t_lshape, r1, e, r2).
edge_fact(t_lshape, r2, e, r3).
edge_fact(t_lshape, r3, e, r4).
edge_fact(t_lshape, r3, s, r5).
edge_fact(t_lshape, r5, s, r6).
edge_fact(t_lshape, r6, e, r7).

tpl_entrance(t_lshape, r1).

% ===========================================================================
% 模板四：回字形 —— 2×3 的闭合环，东侧多挂一间
%
%   u1 --- u2 --- u3
%    |      |      |
%   u4 --- u5 --- u6 --- u7
% ===========================================================================

tpl_pos(t_ring, u1,  40,  60).
tpl_pos(t_ring, u2, 220,  60).
tpl_pos(t_ring, u3, 400,  60).
tpl_pos(t_ring, u4,  40, 200).
tpl_pos(t_ring, u5, 220, 200).
tpl_pos(t_ring, u6, 400, 200).
tpl_pos(t_ring, u7, 580, 200).

edge_fact(t_ring, u1, e, u2).
edge_fact(t_ring, u2, e, u3).
edge_fact(t_ring, u3, s, u6).
edge_fact(t_ring, u6, w, u5).
edge_fact(t_ring, u5, w, u4).
edge_fact(t_ring, u4, n, u1).
edge_fact(t_ring, u6, e, u7).

tpl_entrance(t_ring, u1).

% ===========================================================================
% 模板五：塔形 —— 两列三层的梯子，中层向东多一间
%
%   v1 --- v2
%    |      |
%   v3 --- v4 --- v7
%    |      |
%   v5 --- v6
% ===========================================================================

tpl_pos(t_tower, v1,  40,  60).
tpl_pos(t_tower, v2, 220,  60).
tpl_pos(t_tower, v3,  40, 200).
tpl_pos(t_tower, v4, 220, 200).
tpl_pos(t_tower, v7, 400, 200).
tpl_pos(t_tower, v5,  40, 340).
tpl_pos(t_tower, v6, 220, 340).

edge_fact(t_tower, v1, e, v2).
edge_fact(t_tower, v1, s, v3).
edge_fact(t_tower, v2, s, v4).
edge_fact(t_tower, v3, s, v5).
edge_fact(t_tower, v4, s, v6).
edge_fact(t_tower, v3, e, v4).
edge_fact(t_tower, v5, e, v6).
edge_fact(t_tower, v4, e, v7).

tpl_entrance(t_tower, v1).

% ===========================================================================
% 模板六：十字形 —— 中心一间，四个方向各伸一条臂
%
%   w1 --- w2            w3
%           |             |
%           w4 --- w5 --- w6
%                   |
%                   w7
% ===========================================================================

tpl_pos(t_cross, w1,  40,  60).
tpl_pos(t_cross, w2, 220,  60).
tpl_pos(t_cross, w3, 400,  60).
tpl_pos(t_cross, w4, 220, 200).
tpl_pos(t_cross, w5, 400, 200).
tpl_pos(t_cross, w6, 580, 200).
tpl_pos(t_cross, w7, 400, 340).

edge_fact(t_cross, w1, e, w2).
edge_fact(t_cross, w2, s, w4).
edge_fact(t_cross, w4, e, w5).
edge_fact(t_cross, w5, e, w6).
edge_fact(t_cross, w5, n, w3).
edge_fact(t_cross, w5, s, w7).

tpl_entrance(t_cross, w1).

% ===========================================================================
% 模板七：之字形 —— 一条来回折返的走廊，没有岔路
%
%   x1 --- x2            x5 --- x6
%            |            |      |
%            x3 --- x4    |      x7
%
%   x4 与 x5 上下相连（同一列），x6 与 x7 上下相连。
% ===========================================================================

tpl_pos(t_zigzag, x1,  40,  60).
tpl_pos(t_zigzag, x2, 220,  60).
tpl_pos(t_zigzag, x3, 220, 200).
tpl_pos(t_zigzag, x4, 400, 200).
tpl_pos(t_zigzag, x5, 400,  60).
tpl_pos(t_zigzag, x6, 580,  60).
tpl_pos(t_zigzag, x7, 580, 200).

edge_fact(t_zigzag, x1, e, x2).
edge_fact(t_zigzag, x2, s, x3).
edge_fact(t_zigzag, x3, e, x4).
edge_fact(t_zigzag, x4, n, x5).
edge_fact(t_zigzag, x5, e, x6).
edge_fact(t_zigzag, x6, s, x7).

tpl_entrance(t_zigzag, x1).

% ---------------------------------------------------------------------------
% 有向连接：模板只写正向，反向在这里补
% ---------------------------------------------------------------------------

pos_edge(T, A, D, B) :-
    (   edge_fact(T, A, D, B)
    ;   edge_fact(T, B, Rev, A),
        opposite_direction(Rev, D)
    ).

% ---------------------------------------------------------------------------
% 房间名
% ---------------------------------------------------------------------------

room_name(vault).
room_name(archive).
room_name(atrium).
room_name(observatory).
room_name(entrance).
room_name(gallery).
room_name(gatehouse).

% ---------------------------------------------------------------------------
% 当前布局
% ---------------------------------------------------------------------------

%% room(-Room) is nondet.
room(Room) :- room_at_(Room, _).

%% room_pos(-Room, -X, -Y) is nondet.
room_pos(Room, X, Y) :-
    room_at_(Room, P),
    tpl_pos_cur_(P, X, Y).

tpl_pos_cur_(P, X, Y) :-
    current_template_(T),
    tpl_pos(T, P, X, Y).

%% canvas_size(-W, -H) is det.
%  当前模板需要的画布尺寸（含右/下边距）。
canvas_size(W, H) :-
    current_template_(T),
    findall(X, tpl_pos(T, _, X, _), Xs),
    findall(Y, tpl_pos(T, _, _, Y), Ys),
    max_list(Xs, MaxX), max_list(Ys, MaxY),
    W is MaxX + 180,
    H is MaxY + 120.

%% path(?From, ?Dir, ?To) is nondet.
path(From, Dir, To) :-
    room_at_(From, PFrom),
    current_template_(T),
    pos_edge(T, PFrom, Dir, PTo),
    room_at_(To, PTo).

%% current_layout(-Mode) is det.
current_layout(Mode) :-
    (   layout_mode_(Mode)
    ->  true
    ;   Mode = none
    ).

%% current_template(-T) is det.
current_template(T) :-
    (   current_template_(T)
    ->  true
    ;   T = none
    ).

% ---------------------------------------------------------------------------
% 布局切换
% ---------------------------------------------------------------------------

%% use_layout(+Mode) is det.
use_layout(Mode) :-
    memberchk(Mode, [fixed, random]),
    retractall(layout_mode_(_)),
    assertz(layout_mode_(Mode)),
    (   Mode == fixed
    ->  set_template_(t_grid),
        retractall(room_at_(_, _)),
        retractall(start_pos_(_, _)),
        fixed_rooms,
        fixed_starts
    ;   random_layout_within_budget
    ).

set_template_(T) :-
    retractall(current_template_(_)),
    assertz(current_template_(T)).

fixed_rooms :-
    forall(member(R-P, [ vault-       p1
                       , archive-     p2
                       , atrium-      p3
                       , observatory- p4
                       , entrance-    p5
                       , gallery-     p6
                       , gatehouse-   p7
                       ]),
           assertz(room_at_(R, P))).

fixed_starts :-
    assertz(start_pos_(player, entrance)),
    assertz(start_pos_(thief,  vault)),
    assertz(start_pos_(warden, archive)),
    assertz(start_pos_(item(brass_key),  entrance)),
    assertz(start_pos_(item(lamp_oil),   atrium)),
    assertz(start_pos_(item(ward_charm), gallery)),
    assertz(start_pos_(item(star_core),  observatory)).

% --- 随机布局 ---

%% random_layout_within_budget is det.
%  纯随机会让「起点→钥匙→星核→闸门」走得太远，12 点灯火不够用。
%  这里拒绝采样：算一遍这条路的回合数，超过 10 就换模板重摆。
random_layout_within_budget :-
    repeat,
    findall(T, tpl_entrance(T, _), Templates),
    random_member(T, Templates),
    set_template_(T),
    retractall(room_at_(_, _)),
    retractall(start_pos_(_, _)),
    tpl_entrance(T, EntPos),
    assertz(room_at_(entrance, EntPos)),
    findall(P, ( tpl_pos(T, P, _, _), P \== EntPos ), Rest),
    random_permutation(Rest, Shuffled),
    findall(R, ( room_name(R), R \== entrance ), Others),
    random_permutation(Others, OtherShuffled),
    pairs_names_(OtherShuffled, Shuffled, Pairs),
    forall(member(R-P, Pairs), assertz(room_at_(R, P))),
    random_starts,
    (   layout_turns(Turns),
        Turns =< 10
    ->  !
    ;   fail
    ).

%% random_starts is det.
%  玩家固定在入口出生；星核固定在天文室（房间名固定，位置随布局而变）；
%  其余 5 个房间分配给两个对手和三件物品，互不重叠。
random_starts :-
    assertz(start_pos_(player, entrance)),
    findall(R, ( room_name(R), R \== entrance, R \== observatory ), Free),
    random_permutation(Free, [Thief, Warden, KeyRoom, OilRoom, CharmRoom]),
    assertz(start_pos_(thief,  Thief)),
    assertz(start_pos_(warden, Warden)),
    assertz(start_pos_(item(brass_key),  KeyRoom)),
    assertz(start_pos_(item(lamp_oil),   OilRoom)),
    assertz(start_pos_(item(ward_charm), CharmRoom)),
    assertz(start_pos_(item(star_core),  observatory)).

pairs_names_([], [], []).
pairs_names_([N|Ns], [P|Ps], [N-P|Rest]) :-
    pairs_names_(Ns, Ps, Rest).

% --- 布局的通行成本 ---

%% layout_turns(-Turns) is semidet.
%  这一局通关最少要花多少个消耗回合：
%  走到钥匙 + 走到星核 + 走到闸门，再加 4 个动作（拿钥匙、拿核、开锁、逃）。
layout_turns(Turns) :-
    start_pos_(player, Player),
    start_pos_(item(brass_key), KeyRoom),
    start_pos_(item(star_core), CoreRoom),
    exit_location(Exit),
    shortest(Player, KeyRoom, D1),
    shortest(KeyRoom, CoreRoom, D2),
    shortest(CoreRoom, Exit, D3),
    Turns is D1 + D2 + D3 + 4.

shortest(From, To, Steps) :-
    between(0, 12, Steps),
    walk_(From, To, Steps, [From]),
    !.

walk_(A, A, 0, _).
walk_(A, B, N, Visited) :-
    N > 0,
    N1 is N - 1,
    path(A, _, C),
    \+ memberchk(C, Visited),
    walk_(C, B, N1, [C|Visited]).

% ---------------------------------------------------------------------------
% 对外的初始状态查询（读当前布局）
% ---------------------------------------------------------------------------

vault_location(vault).
exit_location(gatehouse).

initial_player_location(Room) :- start_pos_(player, Room).

initial_adversary_location(thief,  Room) :- start_pos_(thief, Room).
initial_adversary_location(warden, Room) :- start_pos_(warden, Room).

initial_item_location(Item, Room) :- start_pos_(item(Item), Room).

all_locations(Locations) :-
    findall(Room, room(Room), Locations).

% ---------------------------------------------------------------------------
% 物品与数值参数（固定）
% ---------------------------------------------------------------------------

item_weight(brass_key,  1).
item_weight(lamp_oil,   1).
item_weight(ward_charm, 1).
item_weight(star_core,  2).

inventory_capacity(4).
initial_lantern(12).
lantern_capacity(12).

% ---------------------------------------------------------------------------
% 模块加载时先摆一张固定图，保证任何初始化代码跑之前 room/1 与 path/3 可用
% ---------------------------------------------------------------------------

:- initialization(use_layout(fixed)).
