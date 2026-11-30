/*  t_playthrough.pl -- 玩家动作、真实对手层、Pyperplan 与终局端到端测试。
 *
 *  运行（项目根目录，需能调用 Pyperplan 2.1）：
 *      swipl -q -g "run_tests, halt" tests/integration/t_playthrough.pl
 *
 *  draft(false) 只用于消除穿堂风随机性；所有移动、规划、对手执行和知识库
 *  写回均走正式实现，不使用预写对手动作。
 */

:- use_module(library(plunit)).
:- use_module(library(lists)).
:- use_module('../../midnight_archive.pl').

:- initialization(require_planner_, main).

require_planner_ :-
    (   config:planner_exe(_)
    ->  true
    ;   format(user_error, "~nERROR: pyperplan not found; playthrough tests did not run.~n", []),
        format(user_error, "Set PYPERPLAN_EXE or configure config.local.pl first.~n", []),
        halt(2)
    ).

:- begin_tests(playthrough).

test(invalid_action_does_not_spend_turn) :-
    reset_game,
    player_actions:perform(go(s), [draft(false)], Outcome),
    assertion(Outcome == rejected(no_path(s))),
    game_state:turn(Turn),
    game_state:lantern_energy(Energy),
    game_state:world_version(Version),
    assertion(Turn == 0),
    assertion(Energy == 10),
    assertion(Version == 0).

test(real_victory_route) :-
    reset_game,
    Commands = [ take(brass_key), go(n), go(e), take(star_core),
                 go(s), go(e), unlock, escape ],
    run_commands_(Commands),
    game_state:game_status(Status),
    game_state:turn(Turn),
    game_state:lantern_energy(Energy),
    assertion(Status == won),
    assertion(Turn == 8),
    assertion(Energy == 2),
    assertion(\+ game_state:captured),
    assertion(\+ game_state:core_secured),
    % escape 是终局，不允许对手再行动。
    player_actions:perform(wait, [draft(false)], After),
    assertion(After == rejected(game_not_running)),
    game_state:turn(AfterTurn),
    assertion(AfterTurn == 8).

test(real_lantern_failure_route) :-
    reset_game,
    repeat_command_(wait, 10, Commands),
    run_commands_(Commands),
    game_state:game_status(Status),
    game_state:loss_reason(Reason),
    game_state:turn(Turn),
    game_state:lantern_energy(Energy),
    assertion(Status == lost),
    assertion(Reason == lantern_empty),
    assertion(Turn == 10),
    assertion(Energy == 0).

run_commands_([]).
run_commands_([Command|Rest]) :-
    player_actions:perform(Command, [draft(false)], Outcome),
    assertion(Outcome = completed(_, _)),
    run_commands_(Rest).

repeat_command_(_, 0, []) :-
    !.
repeat_command_(Command, N, [Command|Rest]) :-
    N1 is N - 1,
    repeat_command_(Command, N1, Rest).

:- end_tests(playthrough).

% 与较新版本 PLUnit 的 assertion/1 等价；失败会直接让当前测试失败。
assertion(Goal) :-
    call(Goal).
