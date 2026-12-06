/*  game_state.pl -- 动态知识库、状态不变量与快照。负责人：甲。
 *
 *  状态修改纪律：
 *    1. 玩家造成的规划相关变化通过 bump_world_version/0 递增版本。
 *    2. 对手执行动作时不在这里递增版本，由丙推进缓存计划的尾部。
 *    3. 灯火、回合、普通背包内容不进入 PDDL。
 *    4. 星核必须且只能拥有一种所有权表示。
 */

:- module(game_state,
          [ i_am_at/1
          , at/2
          , inventory/1
          , adversary_at/2
          , enemy_holding/2
          , phase/1
          , gate_state/1
          , carrier_status/1
          , lantern_energy/1
          , turn/1
          , game_status/1
          , loss_reason/1
          , world_version/1
          , core_secured/0
          , core_recovered/0
          , captured/0
          , reset_state/0
          , reset_state/1
          , legal_state_snapshot/1
          , current_goal/1
          , inventory_weight/1
          , can_carry/1
          , take_item/1
          , drop_item/1
          , consume_item/1
          , set_player_location/1
          , set_adversary_location/2
          , set_phase/1
          , set_gate_state/1
          , set_carrier_status/1
          , set_lantern_energy/1
          , spend_turn/0
          , set_won/0
          , set_loss/1
          , bump_world_version/0
          , all_state_facts/1
          , clear_state/0
          , restore_state/1
          ]).

:- use_module(library(lists)).
:- use_module(library(apply), [maplist/3]).
:- use_module(world).

:- dynamic i_am_at/1.
:- dynamic at/2.
:- dynamic inventory/1.
:- dynamic adversary_at/2.
:- dynamic enemy_holding/2.
:- dynamic phase/1.
:- dynamic gate_state/1.
:- dynamic carrier_status/1.
:- dynamic lantern_energy/1.
:- dynamic turn/1.
:- dynamic game_status/1.
:- dynamic loss_reason/1.
:- dynamic world_version/1.
:- dynamic core_secured/0.
:- dynamic core_recovered/0.
:- dynamic captured/0.

% ---------------------------------------------------------------------------
% 初始化
% ---------------------------------------------------------------------------

%% reset_state is det.
%  固定布局重开一局。测试与 transcript 依赖固定的房间与起点。
reset_state :-
    reset_state(fixed).

%% reset_state(+Layout) is det.
%  Layout = fixed | random | v2 | v2_random。
%    fixed / random  一律先把房间集切回 v1 —— 否则上一局 v2 留下的九间房
%                    会污染这一局的随机摆法（模板只有七个坐标点）。
%    v2              九房间固定图（t_v2，含展览馆 / 画室两间侧厅），
%                    房间与起点都是写死的 —— 测试与 transcript 靠它做基线。
%    v2_random       九房间**随机图**：四张模板里抽一张，房间分配与起点都由
%                    种子决定（Web 每局走这条）。
%  random 会让房间换位、起点与物品重新散落，具体摆法由调用时已设好的随机种子
%  决定，因此同种子仍是同一张图。
reset_state(v2) :-
    !,
    world:set_room_set(v2),
    reset_state_(fixed).
%  v2(Template)：九房间固定图，但由调用方指定是哪一张（演示 「一图一条线」用）。
reset_state(v2(Template)) :-
    !,
    world:set_room_set(v2),
    world:use_layout(fixed(Template)),
    reset_state_after_layout_.
reset_state(v2_random) :-
    !,
    world:set_room_set(v2),
    reset_state_(random).
reset_state(Layout) :-
    memberchk(Layout, [fixed, random]),
    world:set_room_set(v1),
    reset_state_(Layout).

reset_state_(Layout) :-
    world:use_layout(Layout),
    reset_state_after_layout_.

%% reset_state_after_layout_ is det.
%  布局已经摆好（room_at_ / start_pos_ 就位）之后的公共状态初始化。
%  拆出来是为了让 use_layout(fixed(Template)) 这条路径复用同一段代码 ——
%  布局由调用方指定时不能再调 use_layout/1 一次，否则会覆盖掉指定结果。
reset_state_after_layout_ :-
    retractall(i_am_at(_)),
    retractall(at(_, _)),
    retractall(inventory(_)),
    retractall(adversary_at(_, _)),
    retractall(enemy_holding(_, _)),
    retractall(phase(_)),
    retractall(gate_state(_)),
    retractall(carrier_status(_)),
    retractall(lantern_energy(_)),
    retractall(turn(_)),
    retractall(game_status(_)),
    retractall(loss_reason(_)),
    retractall(world_version(_)),
    retractall(core_secured),
    retractall(core_recovered),
    retractall(captured),
    initial_player_location(Player),
    assertz(i_am_at(Player)),
    forall(initial_adversary_location(Enemy, Room),
           assertz(adversary_at(Enemy, Room))),
    forall(initial_item_location(Item, Room),
           assertz(at(Item, Room))),
    initial_lantern(Lantern),
    assertz(inventory([])),
    assertz(phase(race)),
    assertz(gate_state(locked)),
    assertz(carrier_status(unmarked)),
    assertz(lantern_energy(Lantern)),
    assertz(turn(0)),
    assertz(game_status(running)),
    assertz(loss_reason(none)),
    assertz(world_version(0)).

% ---------------------------------------------------------------------------
% 背包：列表是唯一表示；重量通过 item_weight/2 计算
% ---------------------------------------------------------------------------

inventory_weight(Weight) :-
    inventory(Items),
    maplist(item_weight, Items, Weights),
    sum_list(Weights, Weight).

can_carry(Item) :-
    item_weight(Item, ItemWeight),
    inventory_weight(Current),
    inventory_capacity(Capacity),
    Current + ItemWeight =< Capacity.

%% take_item(+Item) is semidet.
% 仅执行状态变化；失败原因与文字输出由 player_actions/ui 处理。
take_item(Item) :-
    i_am_at(Room),
    at(Item, Room),
    can_carry(Item),
    inventory(Items0),
    retract(at(Item, Room)),
    retract(inventory(Items0)),
    assertz(inventory([Item|Items0])),
    (   Item == star_core
    ->  replace_phase_(recover)
    ;   true
    ),
    bump_world_version.

%% drop_item(+Item) is semidet.
% 星核绑定玩家，不能通过普通 drop 命令丢弃。
drop_item(Item) :-
    Item \== star_core,
    inventory(Items0),
    select(Item, Items0, Items),
    i_am_at(Room),
    retract(inventory(Items0)),
    assertz(inventory(Items)),
    assertz(at(Item, Room)),
    bump_world_version.

%% consume_item(+Item) is semidet.
% 灯油、护符等消耗品使用；规划相关效果由对应玩家动作另行更新。
consume_item(Item) :-
    inventory(Items0),
    select(Item, Items0, Items),
    retract(inventory(Items0)),
    assertz(inventory(Items)).

% ---------------------------------------------------------------------------
% 玩家与对手状态修改
% ---------------------------------------------------------------------------

set_player_location(Room) :-
    room(Room),
    i_am_at(Old),
    (   Room == Old
    ->  true
    ;   retract(i_am_at(Old)),
        assertz(i_am_at(Room)),
        bump_world_version
    ).

% 对手位置变化不递增版本，否则丙的缓存计划每回合都会失效。
set_adversary_location(Enemy, Room) :-
    valid_enemy_(Enemy),
    room(Room),
    retractall(adversary_at(Enemy, _)),
    assertz(adversary_at(Enemy, Room)).

valid_enemy_(thief).
valid_enemy_(warden).

set_phase(Phase) :-
    memberchk(Phase, [race, recover]),
    phase(Old),
    (   Phase == Old
    ->  true
    ;   replace_phase_(Phase),
        bump_world_version
    ).

replace_phase_(Phase) :-
    retractall(phase(_)),
    assertz(phase(Phase)).

set_gate_state(State) :-
    memberchk(State, [locked, open]),
    gate_state(Old),
    (   State == Old
    ->  true
    ;   replace_gate_state_(State),
        bump_world_version
    ).

% 玩家 unlock 走 set_gate_state/1（会 bump 版本）；这个内部谓词不递增版本，
% 留给「只想改状态、不惊动计划缓存」的场合。
replace_gate_state_(State) :-
    retractall(gate_state(_)),
    assertz(gate_state(State)).

set_carrier_status(Status) :-
    memberchk(Status, [marked, unmarked]),
    carrier_status(Old),
    (   Status == Old
    ->  true
    ;   replace_carrier_status_(Status),
        bump_world_version
    ).

replace_carrier_status_(Status) :-
    retractall(carrier_status(_)),
    assertz(carrier_status(Status)).

set_lantern_energy(Energy) :-
    integer(Energy),
    Energy >= 0,
    retractall(lantern_energy(_)),
    assertz(lantern_energy(Energy)).

% 消耗一个普通回合；随机穿堂风由 player_actions.pl 额外处理。
spend_turn :-
    turn(Turn0),
    Turn is Turn0 + 1,
    retractall(turn(_)),
    assertz(turn(Turn)),
    lantern_energy(Old),
    New is max(0, Old - 1),
    set_lantern_energy(New).

set_won :-
    retractall(game_status(_)),
    assertz(game_status(won)),
    retractall(loss_reason(_)),
    assertz(loss_reason(none)).

set_loss(Reason) :-
    retractall(game_status(_)),
    assertz(game_status(lost)),
    retractall(loss_reason(_)),
    assertz(loss_reason(Reason)).

bump_world_version :-
    world_version(Old),
    New is Old + 1,
    retractall(world_version(_)),
    assertz(world_version(New)).

% ---------------------------------------------------------------------------
% PDDL 快照与当前目标
% ---------------------------------------------------------------------------

current_goal([core_secured, warden_at(gatehouse)]) :-
    phase(race),
    !.
current_goal([captured, core_recovered]) :-
    phase(recover).

legal_state_snapshot(Atoms) :-
    exactly_one_(i_am_at(_)),
    exactly_one_(adversary_at(thief, _)),
    exactly_one_(adversary_at(warden, _)),
    exactly_one_(phase(_)),
    exactly_one_(gate_state(_)),
    findall(CoreAtom, core_atom_(CoreAtom), CoreAtoms),
    require_one_core_(CoreAtoms),
    CoreAtoms = [CoreAtom],
    findall(link(From, To), path(From, _, To), Links),
    vault_location(Vault),
    exit_location(Exit),
    i_am_at(Player),
    adversary_at(thief, Thief),
    adversary_at(warden, Warden),
    phase(Phase),
    phase_atom_(Phase, PhaseAtom),
    gate_state(Gate),
    gate_atom_(Gate, GateAtom),
    findall(A, carrier_free_atom_(A), CarrierFree),
    findall(A, core_floor_atom_(A), CoreFloor),
    enemy_atoms_(EnemyAtoms),
    captured_atoms_(CapturedAtoms),
    append([ Links
           , [vault_room(Vault), exit(Exit)]
           , [player_at(Player), thief_at(Thief), warden_at(Warden)]
           , [CoreAtom, PhaseAtom, GateAtom]
           , CoreFloor
           , CarrierFree
           , EnemyAtoms
           , CapturedAtoms
           ], Atoms).

core_atom_(core_at(Room)) :-
    at(star_core, Room).
core_atom_(player_has_core) :-
    inventory(Items),
    memberchk(star_core, Items).
core_atom_(thief_holds_core) :-
    enemy_holding(thief, star_core).
core_atom_(core_secured) :-
    core_secured.
core_atom_(core_recovered) :-
    core_recovered.

%% core_floor_atom_(-Atom) is semidet.
%  「星核躺在地上」与「躺在哪一间」是两件事：前者是 take_core 的前置，
%  后者是 core_at(Room)。core_atom_ 一次只产出一个原子（保持唯一性不变量），
%  所以这条单独输出，与 core_at 并存。
core_floor_atom_(core_on_floor) :-
    at(star_core, _).

require_one_core_([_]) :-
    !.
require_one_core_(CoreAtoms) :-
    throw(error(state_invariant_error(core_ownership(CoreAtoms)), _)).

phase_atom_(race, phase_race).
phase_atom_(recover, phase_recover).

% 闸门只有两种状态映射到 PDDL：locked 与 open 都是「还没被封」。
% v3 没有封门动作，所以不存在 exit_sealed —— 闸门开局就是锁着的，
% 玩家用黄铜钥匙开锁，守夜人全程不碰门。
gate_atom_(locked, exit_unsealed).
gate_atom_(open,   exit_unsealed).

carrier_atom_(unmarked, carrier_unmarked).
carrier_atom_(marked, carrier_marked).

%% carrier_free_atom_(-Atom) is semidet.
%  缠人这一手一局只能生效一次：还没被缠过就输出 carrier_free，
%  缠过之后**什么都不输出** —— 效果里删掉它，世界就再也没有这个原子。
%
%  为什么不用「成对原子」：那要求效果同时「删旧的、加新的」，而删与加是
%  两步，写回自检时中间态必然对不上。存在型原子（有就是有）在 STRIPS 里更干净。
carrier_free_atom_(carrier_free) :-
    \+ catch(npc_v2:grappled_once, _, fail).

%% enemy_atoms_(-Atoms) is det.
%  对手自身的状态原子。这些在 game_state 里没有对应事实，由 npc_v2 的
%  脚本层标记提供（thief_dead / thief_stunned / warden_guarding）。
%  每次都必须给出确定值，否则快照不完整、规划器会认为前置永远缺一块。
enemy_atoms_(Atoms) :-
    (   catch(npc_v2:thief_dead, _, fail)
    ->  Status = [thief_killed]
    ;   catch(npc_v2:thief_stunned, _, fail)
    ->  Status = [thief_alive, thief_weary]
    ;   Status = [thief_alive]
    ),
    (   catch(npc_v2:warden_guarding, _, fail)
    ->  Guard = [warden_guarding]
    ;   Guard = [warden_not_guarding]
    ),
    append(Status, Guard, Atoms0),
    (   warden_stands_at_gate_
    ->  Atoms = [warden_at_gate|Atoms0]
    ;   Atoms = Atoms0
    ).

%% warden_stands_at_gate_ is semidet.
%  守夜人此刻就站在闸门。这是世界状态，不是「它正打算去」。
warden_stands_at_gate_ :-
    adversary_at(warden, Room),
    exit_location(Room).

captured_atoms_([captured]) :-
    captured,
    !.
captured_atoms_([]).

exactly_one_(Goal) :-
    findall(witness, Goal, Witnesses),
    (   Witnesses = [witness]
    ->  true
    ;   throw(error(state_invariant_error(expected_exactly_one(Goal)), _))
    ).

% ---------------------------------------------------------------------------
% 快照支持（给 history.pl 用）
%
% 回退需要「读全部状态 / 清空 / 逐条写回」。这些操作不放进公开接口表，
% 而是集中成三个谓词，这样 history 不必知道内部有哪十几个动态事实，
% 也不会因为导出表太长而失控。
% ---------------------------------------------------------------------------

%% all_state_facts(-Facts) is det.
all_state_facts(Facts) :-
    findall(F, state_fact_(F), Facts).

state_fact_(i_am_at(R))          :- i_am_at(R).
state_fact_(at(I, R))            :- at(I, R).
state_fact_(inventory(Is))       :- inventory(Is).
state_fact_(adversary_at(W, R))  :- adversary_at(W, R).
state_fact_(enemy_holding(W, I)) :- enemy_holding(W, I).
state_fact_(phase(P))            :- phase(P).
state_fact_(gate_state(G))       :- gate_state(G).
state_fact_(carrier_status(C))   :- carrier_status(C).
state_fact_(lantern_energy(E))   :- lantern_energy(E).
state_fact_(turn(T))             :- turn(T).
state_fact_(game_status(S))      :- game_status(S).
state_fact_(loss_reason(R))      :- loss_reason(R).
state_fact_(world_version(V))    :- world_version(V).
state_fact_(core_secured)        :- core_secured.
state_fact_(core_recovered)      :- core_recovered.
state_fact_(captured)            :- captured.

%% clear_state is det.
clear_state :-
    retractall(i_am_at(_)),
    retractall(at(_, _)),
    retractall(inventory(_)),
    retractall(adversary_at(_, _)),
    retractall(enemy_holding(_, _)),
    retractall(phase(_)),
    retractall(gate_state(_)),
    retractall(carrier_status(_)),
    retractall(lantern_energy(_)),
    retractall(turn(_)),
    retractall(game_status(_)),
    retractall(loss_reason(_)),
    retractall(world_version(_)),
    retractall(core_secured),
    retractall(core_recovered),
    retractall(captured).

%% restore_state(+Facts) is det.
restore_state(Facts) :-
    clear_state,
    forall(member(F, Facts), assert_state_fact_(F)).

assert_state_fact_(i_am_at(R))          :- assertz(i_am_at(R)).
assert_state_fact_(at(I, R))            :- assertz(at(I, R)).
assert_state_fact_(inventory(Is))       :- assertz(inventory(Is)).
assert_state_fact_(adversary_at(W, R))  :- assertz(adversary_at(W, R)).
assert_state_fact_(enemy_holding(W, I)) :- assertz(enemy_holding(W, I)).
assert_state_fact_(phase(P))            :- assertz(phase(P)).
assert_state_fact_(gate_state(G))       :- assertz(gate_state(G)).
assert_state_fact_(carrier_status(C))   :- assertz(carrier_status(C)).
assert_state_fact_(lantern_energy(E))   :- assertz(lantern_energy(E)).
assert_state_fact_(turn(T))             :- assertz(turn(T)).
assert_state_fact_(game_status(S))      :- assertz(game_status(S)).
assert_state_fact_(loss_reason(R))      :- assertz(loss_reason(R)).
assert_state_fact_(world_version(V))    :- assertz(world_version(V)).
assert_state_fact_(core_secured)        :- assertz(core_secured).
assert_state_fact_(core_recovered)      :- assertz(core_recovered).
assert_state_fact_(captured)            :- assertz(captured).
