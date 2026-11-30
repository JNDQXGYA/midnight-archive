/*  world.pl -- 静态世界定义。负责人：甲。
 *
 *  本文件只保存不会随回合改变的事实。动态状态统一放在 game_state.pl。
 *  path/3 是地图的唯一数据源；生成 PDDL link/2 时必须读取这里。
 */

:- module(world,
          [ room/1
          , path/3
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
          ]).

% ---------------------------------------------------------------------------
% 房间与方向连接
% ---------------------------------------------------------------------------

room(vault).
room(archive).
room(atrium).
room(observatory).
room(entrance).
room(gallery).
room(gatehouse).

path(vault,       e, archive).
path(archive,     w, vault).
path(archive,     e, atrium).
path(atrium,      w, archive).
path(atrium,      e, observatory).
path(atrium,      s, entrance).
path(observatory, w, atrium).
path(observatory, s, gallery).
path(entrance,    n, atrium).
path(entrance,    e, gallery).
path(gallery,     w, entrance).
path(gallery,     n, observatory).
path(gallery,     e, gatehouse).
path(gatehouse,   w, gallery).

opposite_direction(n, s).
opposite_direction(s, n).
opposite_direction(e, w).
opposite_direction(w, e).

vault_location(vault).
exit_location(gatehouse).

% ---------------------------------------------------------------------------
% 物品与数值参数
% ---------------------------------------------------------------------------

item_weight(brass_key, 1).
item_weight(lamp_oil, 1).
item_weight(ward_charm, 1).
item_weight(star_core, 2).

inventory_capacity(4).
initial_lantern(10).
lantern_capacity(12).

% ---------------------------------------------------------------------------
% 开局状态；reset_state/0 读取这些事实建立动态知识库
% ---------------------------------------------------------------------------

initial_player_location(entrance).
initial_adversary_location(thief, vault).
initial_adversary_location(warden, archive).

initial_item_location(brass_key, entrance).
initial_item_location(lamp_oil, atrium).
initial_item_location(ward_charm, gallery).
initial_item_location(star_core, observatory).

all_locations(Locations) :-
    findall(Location, room(Location), Locations).
