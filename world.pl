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
 *  另有一张 v2 专用图 t_v2（3×3 九间房，多出展览馆 / 画室两间侧厅），
 *  只在 set_room_set(v2) 时使用，不参与随机——v2 固定单图。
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
          , v2_templates/1
          , layout_turns/1
          , shortest/3
          , set_room_set/1
          , current_room_set/1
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

% ===========================================================================
% 模板八：v2 专用九房间图（展览馆 / 画室 两间侧厅）
%
%        x=40            x=220             x=400
%   y=60  q1 入口   ---   q2 长廊     ---   q3 天文室
%                            |                  |
%   y=200 q4 库房   ---   q5 大厅     ---   q6 展览馆
%            |               |                  |
%   y=340 q7 档案室 ---   q8 画室     ---   q9 闸门
%
%   入口仍在左上角 (40,60)，即地图最边缘；玩家每局从那里出生。
%   刻意不连「入口—库房」：库房只能经大厅或档案室进入，
%   盗影把星核送回库房的路上必须穿过有人走动的地方。
% ===========================================================================

tpl_pos(t_v2, q1,  40,  60).
tpl_pos(t_v2, q2, 220,  60).
tpl_pos(t_v2, q3, 400,  60).
tpl_pos(t_v2, q4,  40, 200).
tpl_pos(t_v2, q5, 220, 200).
tpl_pos(t_v2, q6, 400, 200).
tpl_pos(t_v2, q7,  40, 340).
tpl_pos(t_v2, q8, 220, 340).
tpl_pos(t_v2, q9, 400, 340).

edge_fact(t_v2, q1, e, q2).
edge_fact(t_v2, q2, e, q3).
edge_fact(t_v2, q4, e, q5).
edge_fact(t_v2, q5, e, q6).
edge_fact(t_v2, q7, e, q8).
edge_fact(t_v2, q8, e, q9).
edge_fact(t_v2, q2, s, q5).
edge_fact(t_v2, q3, s, q6).
edge_fact(t_v2, q4, s, q7).
edge_fact(t_v2, q5, s, q8).
edge_fact(t_v2, q6, s, q9).

tpl_entrance(t_v2, q1).

% ===========================================================================
% 模板九 / 十 / 十一：v2 的另外三张九房间图
%
%  三张图与 t_v2 共用同一套 3×3 坐标（所以终端字符画、Web 画布都不用改），
%  区别在**哪些门开着** —— 玩家看到的是通路形状不同：
%
%    t_v2b「回」   只留外圈 + 大厅两根竖向辐条，中间那一排横向不通
%                  → 南北要走两侧，绕路感最强
%    t_v2c「双横梁」 六条竖线全开，只在最上与最下两排有横门
%                  → 中间一排必须竖着穿，横向只能绕到上下边
%    t_v2d「之」   六条横线全开，只留左右两列的竖线
%                  → 中间一列上下不通，南北向必须走两侧再折回
%
%  房间里摆什么、对手从哪出发，由种子决定（见 v2_random_layout/0）。
% ===========================================================================

% --- t_v2b 「回」：外圈通行，中心塔只与上下相连 ---
%
%        q1 入口 --- q2        q3
%          |          |         |
%        q4          q5        q6
%          |          |         |
%        q7 --- q8        q9

tpl_pos(t_v2b, q1,  40,  60).
tpl_pos(t_v2b, q2, 220,  60).
tpl_pos(t_v2b, q3, 400,  60).
tpl_pos(t_v2b, q4,  40, 200).
tpl_pos(t_v2b, q5, 220, 200).
tpl_pos(t_v2b, q6, 400, 200).
tpl_pos(t_v2b, q7,  40, 340).
tpl_pos(t_v2b, q8, 220, 340).
tpl_pos(t_v2b, q9, 400, 340).

edge_fact(t_v2b, q1, e, q2).
edge_fact(t_v2b, q2, e, q3).
edge_fact(t_v2b, q7, e, q8).
edge_fact(t_v2b, q8, e, q9).
edge_fact(t_v2b, q1, s, q4).
edge_fact(t_v2b, q4, s, q7).
edge_fact(t_v2b, q3, s, q6).
edge_fact(t_v2b, q6, s, q9).
edge_fact(t_v2b, q2, s, q5).
edge_fact(t_v2b, q5, s, q8).

tpl_entrance(t_v2b, q1).

% --- t_v2c 「工字」：六条横线全开，竖线只留左右两列 ---
%
%        q1 入口 --- q2 --- q3
%          |                  |
%        q4 --- q5 --- q6
%          |                  |
%        q7 --- q8 --- q9
%
%   中间一列上下不通，南北向只能走两侧再横折回来 —— 走「工」字那两竖。

tpl_pos(t_v2c, q1,  40,  60).
tpl_pos(t_v2c, q2, 220,  60).
tpl_pos(t_v2c, q3, 400,  60).
tpl_pos(t_v2c, q4,  40, 200).
tpl_pos(t_v2c, q5, 220, 200).
tpl_pos(t_v2c, q6, 400, 200).
tpl_pos(t_v2c, q7,  40, 340).
tpl_pos(t_v2c, q8, 220, 340).
tpl_pos(t_v2c, q9, 400, 340).

edge_fact(t_v2c, q1, e, q2).
edge_fact(t_v2c, q2, e, q3).
edge_fact(t_v2c, q4, e, q5).
edge_fact(t_v2c, q5, e, q6).
edge_fact(t_v2c, q7, e, q8).
edge_fact(t_v2c, q8, e, q9).
edge_fact(t_v2c, q1, s, q4).
edge_fact(t_v2c, q4, s, q7).
edge_fact(t_v2c, q3, s, q6).
edge_fact(t_v2c, q6, s, q9).

tpl_entrance(t_v2c, q1).

% --- t_v2d 「环廊」：绕一圈的闭环，入口挂在外环上 ---
%
%        q1 入口 --- q2 --- q3
%                      |      |
%        q4 --- q5 --- q6      |
%          |                  |
%        q7 --- q8 --- q9 -----+   （q6 与 q9 之间是竖线）
%
%   八个房间围成一圈，入口是外挂的一根支路。从入口到任何地方都得沿环走，
%   没有捷径 —— 这张图上「谁先绕到哪一侧」比步数更重要。

tpl_pos(t_v2d, q1,  40,  60).
tpl_pos(t_v2d, q2, 220,  60).
tpl_pos(t_v2d, q3, 400,  60).
tpl_pos(t_v2d, q4,  40, 200).
tpl_pos(t_v2d, q5, 220, 200).
tpl_pos(t_v2d, q6, 400, 200).
tpl_pos(t_v2d, q7,  40, 340).
tpl_pos(t_v2d, q8, 220, 340).
tpl_pos(t_v2d, q9, 400, 340).

edge_fact(t_v2d, q1, e, q2).
edge_fact(t_v2d, q2, e, q3).
edge_fact(t_v2d, q3, s, q6).
edge_fact(t_v2d, q6, s, q9).
edge_fact(t_v2d, q9, w, q8).
edge_fact(t_v2d, q8, w, q7).
edge_fact(t_v2d, q7, n, q4).
edge_fact(t_v2d, q4, e, q5).
edge_fact(t_v2d, q5, n, q2).

tpl_entrance(t_v2d, q1).

% ===========================================================================
% 模板十二到十五：v2 的不规则图（不再是 3×3 满格）
%
%  前面四张都是「九宫格 + 换门」：房间躲不开那九个格子，一眼就看得出是格子。
%  这四张改成**不规则轮廓** —— 有的房间多出一列，有的少一格留出天井，有的
%  上宽下窄。格子仍然是 4 列 × 3 行的坐标（x = 40/220/400/580，y = 60/200/340），
%  但每张图只用其中 9 个，留出 3 个空位，形状就不再是方方正正一大块。
%
%  之所以还守「格点 + 只在相邻格点之间连门」这条线，是因为终端字符画是靠
%  「同一行里 x 相邻才有横线、同一列里排相邻才有竖线」来画的（见 ui.pl 的
%  map_row_/4）。只要边都落在相邻格点上，网格少几格也不会画错。
% ===========================================================================

% --- t_v2e 「阶梯」：上排 4 间，中排 3 间，下排 2 间 ---
%
%        q1 --- q2 --- q3 --- q4
%          |      |      |
%        q5 --- q6 --- q7
%                 |      |
%                q8 --- q9
%
%  从左上斜下到右下，越往下越窄。q4 是走廊尽头，只连 q3 —— 进了 q4 就得原路出来。

tpl_pos(t_v2e, q1,  40,  60).
tpl_pos(t_v2e, q2, 220,  60).
tpl_pos(t_v2e, q3, 400,  60).
tpl_pos(t_v2e, q4, 580,  60).
tpl_pos(t_v2e, q5,  40, 200).
tpl_pos(t_v2e, q6, 220, 200).
tpl_pos(t_v2e, q7, 400, 200).
tpl_pos(t_v2e, q8, 220, 340).
tpl_pos(t_v2e, q9, 400, 340).

edge_fact(t_v2e, q1, e, q2).
edge_fact(t_v2e, q2, e, q3).
edge_fact(t_v2e, q3, e, q4).
edge_fact(t_v2e, q5, e, q6).
edge_fact(t_v2e, q6, e, q7).
edge_fact(t_v2e, q8, e, q9).
edge_fact(t_v2e, q1, s, q5).
edge_fact(t_v2e, q2, s, q6).
edge_fact(t_v2e, q3, s, q7).
edge_fact(t_v2e, q6, s, q8).
edge_fact(t_v2e, q7, s, q9).

tpl_entrance(t_v2e, q1).

% --- t_v2f 「天井」：八间围成一圈，中间空着一格，另挂一间耳房 ---
%
%        q1 --- q2 --- q3
%          |            |
%        q8            q4 --- q5
%          |            |
%        q7 --- q6 --- q9
%
%  中间那一格（q2 与 q6 之间）是空的：地图中央留出一个洞，绕圈时看得见天井。
%  q5 是外挂的耳房，只连 q4 —— 藏东西的好地方，也是死路。

tpl_pos(t_v2f, q1,  40,  60).
tpl_pos(t_v2f, q2, 220,  60).
tpl_pos(t_v2f, q3, 400,  60).
tpl_pos(t_v2f, q8,  40, 200).
tpl_pos(t_v2f, q4, 400, 200).
tpl_pos(t_v2f, q5, 580, 200).
tpl_pos(t_v2f, q7,  40, 340).
tpl_pos(t_v2f, q6, 220, 340).
tpl_pos(t_v2f, q9, 400, 340).

edge_fact(t_v2f, q1, e, q2).
edge_fact(t_v2f, q2, e, q3).
edge_fact(t_v2f, q3, s, q4).
edge_fact(t_v2f, q4, e, q5).
edge_fact(t_v2f, q4, s, q9).
edge_fact(t_v2f, q9, w, q6).
edge_fact(t_v2f, q6, w, q7).
edge_fact(t_v2f, q7, n, q8).
edge_fact(t_v2f, q8, n, q1).

tpl_entrance(t_v2f, q1).

% --- t_v2g 「翼廊」：中间一排最长，上面三间、下面两间 ---
%
%        q1 --- q2 --- q3
%          |      |      |
%        q4 --- q5 --- q6 --- q7
%          |      |
%        q8 --- q9
%
%  横着的一条主廊（q4—q7）撑起整张图，上下各伸出一截。q7 是主廊右端，
%  一条支路，走过去要留意回头路。

tpl_pos(t_v2g, q1,  40,  60).
tpl_pos(t_v2g, q2, 220,  60).
tpl_pos(t_v2g, q3, 400,  60).
tpl_pos(t_v2g, q4,  40, 200).
tpl_pos(t_v2g, q5, 220, 200).
tpl_pos(t_v2g, q6, 400, 200).
tpl_pos(t_v2g, q7, 580, 200).
tpl_pos(t_v2g, q8,  40, 340).
tpl_pos(t_v2g, q9, 220, 340).

edge_fact(t_v2g, q1, e, q2).
edge_fact(t_v2g, q2, e, q3).
edge_fact(t_v2g, q4, e, q5).
edge_fact(t_v2g, q5, e, q6).
edge_fact(t_v2g, q6, e, q7).
edge_fact(t_v2g, q8, e, q9).
edge_fact(t_v2g, q1, s, q4).
edge_fact(t_v2g, q2, s, q5).
edge_fact(t_v2g, q3, s, q6).
edge_fact(t_v2g, q4, s, q8).
edge_fact(t_v2g, q5, s, q9).

tpl_entrance(t_v2g, q1).

% --- t_v2h 「凸字」：上排四间宽，中排只剩两间，下排三间 ---
%
%        q1 --- q2 --- q3 --- q4
%                 |             |
%                q5            q6
%                 |             |
%        q7 --- q8 --- q9
%
%  中排只留两间，于是上下两排靠左右两根竖线吊着，中间是空的。
%  从 q1 到 q9 要么走左边（q2→q5→q8），要么走右边（q4→q6→q9），两边不对称。

tpl_pos(t_v2h, q1,  40,  60).
tpl_pos(t_v2h, q2, 220,  60).
tpl_pos(t_v2h, q3, 400,  60).
tpl_pos(t_v2h, q4, 580,  60).
tpl_pos(t_v2h, q5, 220, 200).
tpl_pos(t_v2h, q6, 580, 200).
tpl_pos(t_v2h, q7,  40, 340).
tpl_pos(t_v2h, q8, 220, 340).
tpl_pos(t_v2h, q9, 400, 340).

edge_fact(t_v2h, q1, e, q2).
edge_fact(t_v2h, q2, e, q3).
edge_fact(t_v2h, q3, e, q4).
edge_fact(t_v2h, q7, e, q8).
edge_fact(t_v2h, q8, e, q9).
edge_fact(t_v2h, q2, s, q5).
edge_fact(t_v2h, q4, s, q6).
edge_fact(t_v2h, q5, s, q8).
edge_fact(t_v2h, q6, s, q9).

tpl_entrance(t_v2h, q1).

%% v2_templates(-List) is det.
%  v2 可用的固定图。reset_game(v2) 一律用 t_v2（回归基线），
%  reset_game(v2_random) 才在这里按种子抽一张。
%  六张里只有 t_v2 与 t_v2b 是九宫格满格，其余四张都是不规则轮廓
%  （t_v2c「工字」/ t_v2d「环廊」仍是九宫格换门，留在文件里但不进随机池，
%   想加回来把它们塞进下面这个列表即可）。
v2_templates([ t_v2, t_v2b, t_v2e, t_v2f, t_v2g, t_v2h ]).

%% v2_template_pool(-List) is det.
%  抽样池：把 v2_templates/1 里的图按各自的「摆得出来」的比例重复几次。
%
%  为什么要重复：v2_random_layout_within_budget/0 是拒绝采样，合格的摆法才
%  留下；连边多、直径小的图（t_v2g「翼廊」11 条边、直径 4）几乎次次合格，
%  而外圈稀疏的 t_v2b「回廊」有一半的摆法过不了距离门槛，于是会被反复重抽、
%  最终出现得更少 —— 实测 300 局里 t_v2g 出现 78 次、t_v2b 只有 32 次，
%  玩家会觉得「老是同一张图」。
%
%  这里按实测比例补权重（多重集，不是集合），改完 300 局的分布接近均分。
%  以后加模板或调门槛，可以重跑一次统计再改这张表。
v2_template_pool([ t_v2,  t_v2
                 , t_v2b, t_v2b, t_v2b
                 , t_v2e, t_v2e
                 , t_v2f, t_v2f, t_v2f
                 , t_v2g, t_v2g
                 , t_v2h, t_v2h
                 ]).

%% templates(-List) is det.
%  随机布局可选的模板（都是 v1 的七间房）。v2 只用 t_v2 这一张固定图，
%  不参与随机——按需求「只用单一种子、单一地图测试」。
templates([ t_grid, t_stair, t_lshape, t_ring, t_tower, t_cross, t_zigzag ]).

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

:- dynamic room_name_/1.
:- dynamic room_set_/1.

%% room_name(?Room) is nondet.
%  当前布局用到的房间名。v1 七间；v2 加两间侧厅（展览馆 / 画室），
%  这样地图变大而不用改任何谓词的形状。
room_name(Room) :- room_name_(Room).

%% set_room_set(+Set) is det.
%  必须在 use_layout/1 之前调用；reset_game/1 会按模式替我们做。
set_room_set(Set) :-
    memberchk(Set, [v1, v2]),
    retractall(room_set_(_)),
    assertz(room_set_(Set)),
    retractall(room_name_(_)),
    room_names(Set, Names),
    forall(member(N, Names), assertz(room_name_(N))).

%% current_room_set(-Set) is det.
%  当前用的是哪一套房间（v1 七间 / v2 九间）。没设过就是 v1。
current_room_set(Set) :-
    (   room_set_(S)
    ->  Set = S
    ;   Set = v1
    ).

room_names(v1, [ vault, archive, atrium, observatory,
                 entrance, gallery, gatehouse ]).
room_names(v2, [ vault, archive, atrium, observatory,
                 entrance, gallery, gatehouse,
                 gallery_north, gallery_south ]).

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
%  另支持 use_layout(fixed(Template))：指定模板 + 固定房间映射 + 固定起点。
%  演示要「一张地图录一条线」，所以要有办法钉死是哪一张图，而不是每次都
%  落到 t_v2。Template 必须是 v2_templates/1 里的九房间模板。
use_layout(fixed(Template)) :-
    atom(Template),
    v2_templates(Templates),
    memberchk(Template, Templates),
    !,
    set_room_set(v2),
    retractall(layout_mode_(_)),
    assertz(layout_mode_(fixed)),
    set_template_(Template),
    retractall(room_at_(_, _)),
    retractall(start_pos_(_, _)),
    fixed_rooms,
    fixed_starts.

use_layout(Mode) :-
    memberchk(Mode, [fixed, random]),
    (   room_set_(_)
    ->  true
    ;   set_room_set(v1)
    ),
    retractall(layout_mode_(_)),
    assertz(layout_mode_(Mode)),
    (   room_set_(v2),
        Mode == random
    ->  % v2 的随机图：九间房、四张模板、房间与起点全按种子摆
        v2_random_layout_within_budget
    ;   effective_mode_(Mode, Effective),
        (   Effective == fixed
        ->  fixed_template_(Template),
            set_template_(Template),
            retractall(room_at_(_, _)),
            retractall(start_pos_(_, _)),
            fixed_rooms,
            fixed_starts
        ;   random_layout_within_budget
        )
    ).

%% effective_mode_(+Requested, -Effective) is det.
%  v1 只有「固定 / 随机」两种。v2 的随机走 v2_random_layout_within_budget/0
%  （在 use_layout/1 里提前分流），这里保持原样只为兼容 v1 的调用点。
effective_mode_(random, fixed) :-
    room_set_(v2),
    !.
effective_mode_(Mode, Mode).

%% fixed_template_(-T) is det.
fixed_template_(t_v2) :- room_set_(v2), !.
fixed_template_(t_grid).

set_template_(T) :-
    retractall(current_template_(_)),
    assertz(current_template_(T)).

fixed_rooms :-
    (   room_set_(v2)
    ->  forall(member(R-P, [ entrance-      q1
                           , gallery-       q2
                           , observatory-   q3
                           , vault-         q4
                           , atrium-        q5
                           , gallery_north- q6
                           , archive-       q7
                           , gallery_south- q8
                           , gatehouse-     q9
                           ]),
               assertz(room_at_(R, P)))
    ;   forall(member(R-P, [ vault-       p1
                           , archive-     p2
                           , atrium-      p3
                           , observatory- p4
                           , entrance-    p5
                           , gallery-     p6
                           , gatehouse-   p7
                           ]),
               assertz(room_at_(R, P)))
    ).

fixed_starts :-
    (   room_set_(v2)
    ->  % v2：盗影从档案室出发（离天文室 4 步），守夜人从库房出发，
        % 要走 3 步才到闸门——这样开局能看见它「先去守闸门」。
        % 灯油三瓶：大厅一瓶，展览馆与画室各一瓶。
        assertz(start_pos_(player, entrance)),
        assertz(start_pos_(thief,  archive)),
        assertz(start_pos_(warden, vault)),
        assertz(start_pos_(item(brass_key),  entrance)),
        assertz(start_pos_(item(ward_charm), gallery)),
        assertz(start_pos_(item(star_core),  observatory)),
        assertz(start_pos_(item(lamp_oil),   atrium)),
        assertz(start_pos_(item(lamp_oil),   gallery_north)),
        assertz(start_pos_(item(lamp_oil),   gallery_south))
    ;   assertz(start_pos_(player, entrance)),
        assertz(start_pos_(thief,  vault)),
        assertz(start_pos_(warden, archive)),
        assertz(start_pos_(item(brass_key),  entrance)),
        assertz(start_pos_(item(lamp_oil),   atrium)),
        assertz(start_pos_(item(ward_charm), gallery)),
        assertz(start_pos_(item(star_core),  observatory))
    ).

% --- 随机布局 ---

%% random_layout_within_budget is det.
%  纯随机会让「起点→钥匙→星核→闸门」走得太远，12 点灯火不够用。
%  这里拒绝采样：算一遍这条路的回合数，超过 10 就换模板重摆。
random_layout_within_budget :-
    repeat,
    templates(Templates),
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

% --- v2 的随机图：种子同时决定模板、房间分配与起点 ---

%% v2_random_layout_within_budget is det.
%  与 v1 的 random_layout_within_budget/0 目的相同（别摆出一局太轻松或走不通
%  的图），但手法不同：v1 是「整张图重摆，不合格就整张丢掉」，放到九间房里
%  合格率只有百分之一二，而且四张模板被抽中的概率会被各自的合格率带偏。
%
%  这里改成**按条件定向摆位**：先摆入口，再把闸门、天文室、库房逐个放到
%  「满足距离要求」的候选位置上（回溯逐个试，失败只换一个位置），剩下的房间
%  洗牌填满；然后同样定向安排盗影与守夜人的起点。
%  最后只剩「是不是走得太远」这一条需要整张重来（约 15%）。
v2_random_layout_within_budget :-
    repeat,
    v2_template_pool(Templates),
    random_member(T, Templates),
    set_template_(T),
    retractall(room_at_(_, _)),
    retractall(start_pos_(_, _)),
    tpl_entrance(T, EntPos),
    assertz(room_at_(entrance, EntPos)),
    % 三个有距离要求的房间：闸门要离入口远；天文室要离闸门远（否则取到核就能
    % 立刻逃）；库房要离天文室远（否则盗影夺核后一步入库，玩家没有反应窗口），
    % 并且不能贴着闸门 —— 守夜人默认守在闸门，库房要是挨着它，盗影跑过去
    % 等于自投罗网，「等守夜人替我清掉盗影」就成了白捡的最优解。
    v2_pick_(T, gatehouse,   [entrance-3],                _),
    v2_pick_(T, observatory, [gatehouse-3, entrance-2],   _),
    v2_pick_(T, vault,       [observatory-3, gatehouse-2], _),
    v2_fill_rooms_(T),
    v2_place_movers_,
    (   v2_layout_ok
    ->  !
    ;   fail
    ).

%% v2_pick_(+T, +Room, +Checks, -Pos) is semidet.
%  把 Room 放到模板里某个空位上，且满足 Checks 里的「房间-最少步数」。
v2_pick_(T, Room, Checks, Pos) :-
    findall(P, ( tpl_pos(T, P, _, _),
                 \+ room_at_(_, P),
                 v2_checks_ok_(T, P, Checks) ),
            Cands),
    Cands \== [],
    random_member(Pos, Cands),
    assertz(room_at_(Room, Pos)).

v2_checks_ok_(T, Pos, Checks) :-
    forall(member(Other-Min, Checks),
           ( room_at_(Other, OtherPos),
             tpl_dist(T, Pos, OtherPos, D),
             D >= Min
           )).

%% tpl_dist(+T, +P1, +P2, -D) is semidet.
%  模板图上两个格子之间的最短路。
%  摆位过程中不能改用 shortest/3：那时还有格子没放房间，path/3 看不到它们，
%  量出来的距离是「此路不通」，会把所有候选位置判成不合格而陷入死循环。
tpl_dist(T, P1, P2, D) :-
    between(0, 12, D),
    tpl_walk_(T, P1, P2, D, [P1]),
    !.

tpl_walk_(_, A, A, 0, _).
tpl_walk_(T, A, B, N, Visited) :-
    N > 0,
    N1 is N - 1,
    pos_edge(T, A, _, C),
    \+ memberchk(C, Visited),
    tpl_walk_(T, C, B, N1, [C|Visited]).

%% v2_fill_rooms_(+T) is det.
%  剩下的五间房随机落到剩下的五个位置上。
v2_fill_rooms_(T) :-
    findall(P, ( tpl_pos(T, P, _, _), \+ room_at_(_, P) ), FreePos),
    findall(R, ( room_name(R), \+ room_at_(R, _) ), FreeRooms),
    random_permutation(FreePos, ShuffledPos),
    random_permutation(FreeRooms, ShuffledRooms),
    pairs_names_(ShuffledRooms, ShuffledPos, Pairs),
    forall(member(R-P, Pairs), assertz(room_at_(R, P))).

%% v2_place_movers_ is det.
%  入口留给玩家、天文室留给星核；盗影要离天文室至少 3 步（给玩家起步时间），
%  守夜人要离闸门至少 2 步（它得「走过去」守门，而不是一开始就蹲在门口）；
%  剩下五间分给钥匙、护符和三瓶灯油。
v2_place_movers_ :-
    assertz(start_pos_(player, entrance)),
    assertz(start_pos_(item(star_core), observatory)),
    findall(R, ( room_name(R), R \== entrance, R \== observatory ), Free),
    v2_pick_mover_(Free, check(observatory, 3), Thief, Rest1),
    v2_pick_mover_(Rest1, check(gatehouse, 2), Warden, Rest2),
    random_permutation(Rest2, [KeyRoom, CharmRoom, Oil1, Oil2, Oil3]),
    assertz(start_pos_(thief,  Thief)),
    assertz(start_pos_(warden, Warden)),
    assertz(start_pos_(item(brass_key),  KeyRoom)),
    assertz(start_pos_(item(ward_charm), CharmRoom)),
    assertz(start_pos_(item(lamp_oil),   Oil1)),
    assertz(start_pos_(item(lamp_oil),   Oil2)),
    assertz(start_pos_(item(lamp_oil),   Oil3)).

%% v2_pick_mover_(+Rooms, +Check, -Room, -Rest) is semidet.
%  Check = check(OtherRoom, MinDist)：挑一个离 OtherRoom 至少 MinDist 步的房间。
v2_pick_mover_(Rooms, check(Other, Min), Room, Rest) :-
    room_at_(Other, OtherPos),
    current_template_(T),
    include(far_from_(T, OtherPos, Min), Rooms, Ok),
    Ok \== [],
    random_member(Room, Ok),
    delete(Rooms, Room, Rest).

far_from_(T, OtherPos, Min, Room) :-
    room_at_(Room, Pos),
    tpl_dist(T, Pos, OtherPos, D),
    D >= Min.

%% v2_layout_ok is semidet.
%  一张随机图能不能用。大部分条件在摆位时就保证了，这里整体复核一遍：
%  只要有一条不满足，就当这张图没摆好（以后调 v2_pick_ 的阈值时这层能兜住）。
%  钥匙与星核的距离不设限：顺手捡到钥匙是好事，不算「太容易」。
v2_layout_ok :-
    exit_location(Exit),
    start_pos_(player, Player),
    start_pos_(item(star_core), Core),
    start_pos_(thief, Thief),
    start_pos_(warden, Warden),
    vault_location(Vault),
    layout_turns(Turns), Turns =< 12,
    shortest(Player, Exit, ToExit), ToExit >= 3,
    shortest(Player, Core, ToCore), ToCore >= 2,
    shortest(Thief, Core, ThiefToCore), ThiefToCore >= 3,
    shortest(Warden, Exit, WardenToExit), WardenToExit >= 2,
    % 库房是盗影的终点，不能就在天文室隔壁，否则夺核即入库、玩家毫无反应时间；
    % 也不能贴着闸门 —— 守夜人最初就守在闸门，库房挨着它，盗影的必经之路
    % 正好穿过岗哨，「让盗影被抓再等它死」会变成稳赚的最优解。
    shortest(Core, Vault, CoreToVault), CoreToVault >= 3,
    shortest(Vault, Exit, VaultToExit), VaultToExit >= 2.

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
% 星核被夺走时原地留下的「残响」：不进背包，只在原地当场引动，
% 这里保留 0 负重只是为了让物品表完整（take 会被显式拒绝）。
item_weight(core_echo,  0).

inventory_capacity(4).
% 开局灯火 12 点，但上限放到 16：前 12 点是保底节奏，
% 多出来的 4 点是玩家靠灯油攒出来的余量，够多走两三个房间的弯路。
initial_lantern(12).
lantern_capacity(16).

% ---------------------------------------------------------------------------
% 模块加载时先摆一张固定图，保证任何初始化代码跑之前 room/1 与 path/3 可用
% ---------------------------------------------------------------------------

:- initialization(use_layout(fixed)).
