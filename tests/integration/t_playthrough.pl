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
    assertion(Energy == 12),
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
    assertion(Energy == 4),
    assertion(\+ game_state:captured),
    assertion(\+ game_state:core_secured),
    % escape 是终局，不允许对手再行动。
    player_actions:perform(wait, [draft(false)], After),
    assertion(After == rejected(game_not_running)),
    game_state:turn(AfterTurn),
    assertion(AfterTurn == 8).

test(real_lantern_failure_route) :-
    reset_game,
    repeat_command_(wait, 12, Commands),
    run_commands_(Commands),
    game_state:game_status(Status),
    game_state:loss_reason(Reason),
    game_state:turn(Turn),
    game_state:lantern_energy(Energy),
    assertion(Status == lost),
    assertion(Reason == lantern_empty),
    assertion(Turn == 12),
    assertion(Energy == 0).

%% 带着最后 1 点灯火冲门：扣完变 0，但人已经出去了 —— 判胜，不判烧死。
%% 这是 spend_turn 之后灯火判定排在 escape 之前时留下的坑，回归用例盯住它。
test(escape_with_last_lantern_wins) :-
    reset_game,
    stage_core_at_exit_,
    game_state:set_lantern_energy(1),
    player_actions:perform(escape, [draft(false)], Outcome),
    game_state:game_status(Status),
    game_state:lantern_energy(Energy),
    assertion(Outcome == completed([escaped], [])),
    assertion(Status == won),
    assertion(Energy == 0).

%% 灯火为 0 时逃脱仍被拒绝：不能让人用「已烧死」的状态走出去。
test(escape_without_lantern_rejected) :-
    reset_game,
    stage_core_at_exit_,
    game_state:set_lantern_energy(0),
    player_actions:perform(escape, [draft(false)], Outcome),
    game_state:turn(Turn),
    assertion(Outcome == rejected(lantern_empty)),
    % 被拒的命令不消耗回合。
    assertion(Turn == 0).

%% 把玩家和星核都摆到闸门、闸门打开：构成「只差最后一步」的局面。
stage_core_at_exit_ :-
    world:exit_location(Exit),
    (   retract(game_state:at(star_core, _))
    ->  true
    ;   true
    ),
    assertz(game_state:at(star_core, Exit)),
    game_state:set_player_location(Exit),
    game_state:take_item(star_core),
    game_state:set_gate_state(open).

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
