/*  t_pddl_compat.pl -- PDDL 投影与运行时兼容性回归测试。
 *
 *  运行（项目根目录）：
 *      swipl -q -g "main, halt" tests/integration/t_pddl_compat.pl
 *
 *  缓存测试使用真实状态层、执行层和给定计划，验证版本契约。
 *  最后一项从开局执行玩家命令并调用真实 Pyperplan，验证协作抓捕。
 */

:- use_module('../../game_state.pl').
:- use_module('../../adversary_state.pl').
:- use_module('../../adversary_execution.pl').
:- use_module('../../planner_bridge.pl').
:- use_module('../../player_actions.pl').

main :-
    require_planner_,
    flag(failures, _, 0),
    format("~n[gate projection]~n"),
    test_locked_to_open_projection,
    format("~n[cache reuse]~n"),
    test_cache_reuse,
    format("~n[reopened exit]~n"),
    test_reopened_exit_invalidates_capture,
    format("~n[mark carrier]~n"),
    test_mark_carrier_colocation,
    format("~n[real capture]~n"),
    test_real_capture,
    flag(failures, F, F),
    (   F =:= 0
    ->  format("~nALL PASS~n")
    ;   format("~n~w FAILURE(S)~n", [F])
    ),
    (   F =:= 0 -> halt(0) ; halt(1) ).

test_locked_to_open_projection :-
    game_state:reset_state,
    game_state:legal_state_snapshot(Before),
    game_state:world_version(V0),
    game_state:set_gate_state(open),
    game_state:legal_state_snapshot(After),
    game_state:world_version(V1),
    check(( Before == After,
            V0 =:= V1,
            memberchk(exit_unsealed, After),
            \+ memberchk(exit_sealed, After) ),
          'locked -> open keeps the PDDL snapshot and version').

test_cache_reuse :-
    planner_bridge:plan_cache_clear,
    game_state:reset_state,
    game_state:legal_state_snapshot(Atoms0),
    game_state:current_goal(Goal),
    game_state:world_version(Version),
    adversary_execution:adversary_turn(
        Atoms0,
        [ version(Version), goal(Goal),
          outcome(plan([move_thief(vault, archive),
                        move_thief(archive, atrium)])) ],
        FirstEvents, Atoms1),
    adversary_state:apply_atoms(Atoms0, Atoms1),
    game_state:set_gate_state(open),
    game_state:world_version(Version),
    game_state:legal_state_snapshot(AtomsAfterOpen),
    adversary_execution:adversary_turn(
        AtomsAfterOpen,
        [ version(Version), goal(Goal), outcome(no_solution) ],
        SecondEvents, Atoms2),
    check(( FirstEvents == [enemy_action(move_thief(vault, archive))],
            SecondEvents == [enemy_action(move_thief(archive, atrium))],
            \+ memberchk(replan(_), SecondEvents),
            memberchk(thief_at(atrium), Atoms2) ),
          'same-version cached tail executes without replanning').

test_reopened_exit_invalidates_capture :-
    planner_bridge:plan_cache_clear,
    recover_at_exit_(Version, OpenAtoms, Goal),
    adversary_execution:adversary_turn(
        OpenAtoms,
        [ version(Version), goal(Goal),
          outcome(plan([seal_exit(gatehouse), capture_carrier(gatehouse)])) ],
        SealEvents, _),
    adversary_state:apply_adversary_action(seal_exit(gatehouse)),
    game_state:world_version(Version),
    game_state:set_gate_state(open),
    game_state:world_version(ReopenedVersion),
    game_state:legal_state_snapshot(ReopenedAtoms),
    adversary_execution:adversary_turn(
        ReopenedAtoms,
        [ version(ReopenedVersion), goal(Goal), outcome(no_solution) ],
        Events, _),
    check(( SealEvents == [enemy_action(seal_exit(gatehouse))],
            ReopenedVersion =:= Version + 1,
            memberchk(exit_unsealed, ReopenedAtoms),
            \+ memberchk(exit_sealed, ReopenedAtoms),
            memberchk(fallback(no_solution), Events),
            \+ memberchk(enemy_action(capture_carrier(gatehouse)), Events) ),
          'sealed -> open changes version before a cached capture can run').

test_mark_carrier_colocation :-
    recover_at_exit_(_, _, _),
    game_state:set_carrier_status(unmarked),
    adversary_state:apply_adversary_action(mark_carrier(gatehouse)),
    game_state:carrier_status(marked),
    game_state:reset_state,
    game_state:set_player_location(observatory),
    game_state:take_item(star_core),
    game_state:set_adversary_location(thief, atrium),
    check(( catch(adversary_state:apply_adversary_action(mark_carrier(observatory)),
                  Error,
                  true),
            nonvar(Error),
            Error = error(illegal_action(mark_carrier(observatory)), _) ),
          'mark_carrier accepts co-location and rejects an adjacent thief').

test_real_capture :-
    set_random(seed(3)),
    game_state:reset_state,
    CaptureCommands = [ take(brass_key), go(n), take(lamp_oil), go(e),
                        take(star_core), wait, wait, wait, use(lamp_oil),
                        wait, wait, wait ],
    run_commands_(CaptureCommands, Outcomes),
    findall(Event, (member(completed(_, Events), Outcomes), member(Event, Events)), Events),
    check(( memberchk(enemy_action(mark_carrier(observatory)), Events),
            memberchk(enemy_action(seal_exit(gatehouse)), Events),
            memberchk(enemy_action(capture_carrier(observatory)), Events),
            \+ memberchk(fallback(_), Events),
            game_state:loss_reason(captured) ),
          'seed 3 reaches mark, seal, and capture through Pyperplan without fallback').

run_commands_([], []).
run_commands_([Command|Rest], [Outcome|Outcomes]) :-
    player_actions:perform(Command, Outcome),
    run_commands_(Rest, Outcomes).

recover_at_exit_(Version, Atoms, Goal) :-
    game_state:reset_state,
    game_state:set_player_location(observatory),
    game_state:take_item(star_core),
    game_state:set_player_location(gatehouse),
    game_state:set_adversary_location(thief, gatehouse),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_carrier_status(marked),
    game_state:world_version(Version),
    game_state:legal_state_snapshot(Atoms),
    game_state:current_goal(Goal).

check(Goal, Name) :-
    (   catch(call(Goal), E, (format("  error: ~q~n", [E]), fail))
    ->  format("  PASS  ~w~n", [Name])
    ;   format("  FAIL  ~w~n", [Name]),
        flag(failures, N, N+1)
    ).

require_planner_ :-
    (   config:planner_exe(_)
    ->  true
    ;   format(user_error, "ERROR: pyperplan not found; t_pddl_compat did not run.~n", []),
        halt(2)
    ).
