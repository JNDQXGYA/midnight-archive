/*  player_actions.pl -- 玩家动作、回合消耗与终局判定。负责人：甲。
 *
 *  分工边界：本文件只改变真实知识库，不负责交互式输入。
 *  每个成功的消耗动作遵循同一顺序：
 *      修改玩家状态 -> 扣回合/灯火及随机穿堂风 -> 检查灯火失败
 *      -> 调用丙的真实对手回合 -> 检查星核入库/玩家被捕。
 *  非法命令不消耗回合；escape 成功后不再给对手额外行动。
 */

:- module(player_actions,
          [ perform/2
          , perform/3
          ]).

:- use_module(library(lists)).
:- use_module(library(option)).
:- use_module(library(random), [random/1]).
:- use_module(world).
:- use_module(game_state).
:- use_module(adversary_state).

%% perform(+Command,-Outcome) is det.
%  Outcome = rejected(Reason) | completed(PlayerEvents,EnemyEvents)。
perform(Command, Outcome) :-
    perform(Command, [], Outcome).

%% perform(+Command,+Options,-Outcome) is det.
%  Options 中 draft(random|true|false) 用于确定性测试；正常游戏使用 random。
perform(Command, Options, Outcome) :-
    (   game_status(running)
    ->  perform_running_(Command, Options, Outcome)
    ;   Outcome = rejected(game_not_running)
    ).

perform_running_(Command, Options, Outcome) :-
    catch(apply_command_(Command, Events0),
          action_rejected(Reason),
          Failure = reason(Reason)),
    (   nonvar(Failure)
    ->  Failure = reason(Reason),
        Outcome = rejected(Reason)
    ;   spend_turn,
        draft_event_(Options, DraftEvents),
        append(Events0, DraftEvents, PlayerEvents),
        lantern_energy(Energy),
        (   Energy =:= 0
        ->  set_loss(lantern_empty),
            Outcome = completed(PlayerEvents, [])
        ;   Command == escape
        ->  set_won,
            Outcome = completed(PlayerEvents, [])
        ;   safe_adversary_turn_(EnemyEvents),
            check_adversary_loss_,
            Outcome = completed(PlayerEvents, EnemyEvents)
        )
    ).

% ---------------------------------------------------------------------------
% 玩家命令：所有失败都显式说明原因，不留下部分状态变化
% ---------------------------------------------------------------------------

apply_command_(go(Direction), [moved(From, To)]) :-
    !,
    (   memberchk(Direction, [n, s, e, w])
    ->  true
    ;   reject_(unknown_direction(Direction))
    ),
    i_am_at(From),
    (   path(From, Direction, To)
    ->  set_player_location(To)
    ;   reject_(no_path(Direction))
    ).

apply_command_(take(Item), [took(Item)]) :-
    !,
    (   item_weight(Item, _)
    ->  true
    ;   reject_(unknown_item(Item))
    ),
    i_am_at(Room),
    (   at(Item, Room)
    ->  true
    ;   reject_(item_not_here(Item))
    ),
    (   can_carry(Item)
    ->  true
    ;   inventory_weight(Current),
        item_weight(Item, Weight),
        inventory_capacity(Capacity),
        reject_(capacity_exceeded(Current, Weight, Capacity))
    ),
    (   take_item(Item)
    ->  true
    ;   reject_(state_changed(Item))
    ).

apply_command_(drop(Item), [dropped(Item)]) :-
    !,
    (   Item == star_core
    ->  reject_(core_cannot_be_dropped)
    ;   inventory(Items),
        memberchk(Item, Items)
    ->  true
    ;   reject_(not_holding(Item))
    ),
    (   drop_item(Item)
    ->  true
    ;   reject_(state_changed(Item))
    ).

apply_command_(unlock, [unlocked]) :-
    !,
    exit_location(Exit),
    i_am_at(Room),
    (   Room == Exit
    ->  true
    ;   reject_(not_at_exit)
    ),
    inventory(Items),
    (   memberchk(brass_key, Items)
    ->  true
    ;   reject_(need_brass_key)
    ),
    gate_state(Gate),
    (   Gate == open
    ->  reject_(gate_already_open)
    ;   set_gate_state(open)
    ).

apply_command_(use(brass_key), Events) :-
    !,
    apply_command_(unlock, Events).
apply_command_(use(lamp_oil), [used_oil(Old, New)]) :-
    !,
    require_holding_(lamp_oil),
    lantern_energy(Old),
    lantern_capacity(Capacity),
    (   Old < Capacity
    ->  true
    ;   reject_(lantern_full)
    ),
    consume_item(lamp_oil),
    New is min(Capacity, Old + 4),
    set_lantern_energy(New).
apply_command_(use(ward_charm), [used_charm]) :-
    !,
    require_holding_(ward_charm),
    carrier_status(Status),
    (   Status == marked
    ->  true
    ;   reject_(carrier_not_marked)
    ),
    consume_item(ward_charm),
    set_carrier_status(unmarked).
apply_command_(use(Item), _) :-
    !,
    reject_(not_usable(Item)).

apply_command_(escape, [escaped]) :-
    !,
    exit_location(Exit),
    i_am_at(Room),
    (   Room == Exit -> true ; reject_(not_at_exit) ),
    inventory(Items),
    (   memberchk(star_core, Items) -> true ; reject_(need_star_core) ),
    (   gate_state(open) -> true ; reject_(gate_not_open) ),
    (   lantern_energy(Energy), Energy > 0
    ->  true
    ;   reject_(lantern_empty)
    ).

apply_command_(wait, [waited]) :-
    !.
apply_command_(Command, _) :-
    reject_(unknown_action(Command)).

require_holding_(Item) :-
    inventory(Items),
    (   memberchk(Item, Items)
    ->  true
    ;   reject_(not_holding(Item))
    ).

reject_(Reason) :-
    throw(action_rejected(Reason)).

% ---------------------------------------------------------------------------
% 回合、随机事件与对手
% ---------------------------------------------------------------------------

draft_event_(Options, Events) :-
    option(draft(Mode), Options, random),
    (   Mode == true
    ->  add_draft_(Events)
    ;   Mode == false
    ->  Events = []
    ;   Mode == random
    ->  random(R),
        (   R < 0.20 -> add_draft_(Events) ; Events = [] )
    ;   throw(error(domain_error(draft_mode, Mode), perform/3))
    ).

add_draft_([draft(Old, New)]) :-
    lantern_energy(Old),
    New is max(0, Old - 1),
    set_lantern_energy(New).

safe_adversary_turn_(Events) :-
    (   catch(adversary_state:adversary_turn(Events), Error, true)
    ->  (   nonvar(Error)
        ->  print_message(error, Error),
            Events = [enemy_wait(adversary_runtime_error)]
        ;   true
        )
    ;   Events = [enemy_wait(adversary_failed)]
    ).

check_adversary_loss_ :-
    (   core_secured
    ->  set_loss(core_secured)
    ;   captured
    ->  set_loss(captured)
    ;   true
    ).
