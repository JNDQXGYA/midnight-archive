:- module(t_state, [run/0]).

:- use_module(library(plunit)).
:- use_module('../../world').
:- use_module('../../game_state').

run :-
    run_tests([world, game_state]).

:- begin_tests(world).

test(fourteen_directed_edges, true(Count == 14)) :-
    findall(From-To, path(From, _, To), Edges),
    length(Edges, Count).

test(every_edge_has_a_reverse, forall(path(From, Direction, To))) :-
    once(opposite_direction(Direction, Opposite)),
    once(path(To, Opposite, From)).

test(all_initial_items_are_in_rooms, forall(initial_item_location(_, Room))) :-
    room(Room).

:- end_tests(world).

:- begin_tests(game_state).

test(initial_snapshot) :-
    reset_state,
    legal_state_snapshot(Atoms),
    memberchk(player_at(entrance), Atoms),
    memberchk(thief_at(vault), Atoms),
    memberchk(warden_at(archive), Atoms),
    memberchk(core_at(observatory), Atoms),
    memberchk(phase_race, Atoms),
    memberchk(exit_unsealed, Atoms),
    memberchk(carrier_unmarked, Atoms),
    memberchk(link(gallery, gatehouse), Atoms),
    current_goal(Goal),
    Goal == [core_secured, warden_at(gatehouse)].

test(initial_inventory_and_numbers) :-
    reset_state,
    inventory([]),
    inventory_weight(0),
    lantern_energy(10),
    turn(0),
    world_version(0),
    game_status(running).

test(take_key_updates_list_and_version_once) :-
    reset_state,
    take_item(brass_key),
    inventory([brass_key]),
    inventory_weight(1),
    \+ at(brass_key, entrance),
    world_version(1).

test(drop_returns_item_to_current_room) :-
    reset_state,
    take_item(brass_key),
    drop_item(brass_key),
    inventory([]),
    at(brass_key, entrance),
    world_version(2).

test(core_pickup_changes_phase_and_goal) :-
    reset_state,
    set_player_location(atrium),
    set_player_location(observatory),
    world_version(2),
    take_item(star_core),
    inventory([star_core]),
    phase(recover),
    legal_state_snapshot(Atoms),
    memberchk(player_has_core, Atoms),
    memberchk(phase_recover, Atoms),
    \+ memberchk(core_at(observatory), Atoms),
    current_goal(Goal),
    Goal == [captured, core_recovered],
    world_version(3).

test(core_cannot_be_dropped, fail) :-
    reset_state,
    set_player_location(atrium),
    set_player_location(observatory),
    take_item(star_core),
    drop_item(star_core).

test(capacity_is_enforced, fail) :-
    reset_state,
    take_item(brass_key),
    set_player_location(atrium),
    take_item(lamp_oil),
    set_player_location(entrance),
    set_player_location(gallery),
    take_item(ward_charm),
    inventory_weight(3),
    set_player_location(observatory),
    take_item(star_core).

test(spend_turn_does_not_invalidate_plan) :-
    reset_state,
    spend_turn,
    turn(1),
    lantern_energy(9),
    world_version(0).

test(unlocking_keeps_pddl_snapshot_and_version) :-
    reset_state,
    legal_state_snapshot(Before),
    set_gate_state(open),
    legal_state_snapshot(After),
    Before == After,
    world_version(0).

test(unsealing_changes_pddl_snapshot_and_version_once) :-
    reset_state,
    set_gate_state(sealed),
    world_version(1),
    set_gate_state(open),
    legal_state_snapshot(Atoms),
    memberchk(exit_unsealed, Atoms),
    \+ memberchk(exit_sealed, Atoms),
    world_version(2).

test(carrier_change_increments_version_once) :-
    reset_state,
    set_carrier_status(marked),
    set_carrier_status(marked),
    world_version(1).

test(adversary_move_does_not_increment_version) :-
    reset_state,
    set_adversary_location(thief, archive),
    adversary_at(thief, archive),
    world_version(0).

:- end_tests(game_state).
