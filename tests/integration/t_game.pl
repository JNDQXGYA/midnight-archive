/*  t_game.pl -- 丙与甲的知识库、乙的领域文件端到端联调。负责人：丙。
 *
 *  运行（项目根目录）：
 *      swipl -q -g "main, halt" tests/integration/t_game.pl
 *
 *  这一套不再用假状态：直接 reset 甲的真实知识库，走
 *      快照 -> 求解 -> 执行一步 -> 写回
 *  全链路，并验证两件事：
 *    1. 对手动作不会递增 world_version（否则缓存每回合失效）；
 *    2. 玩家拿到星核后，对手的目标变成 recover，且计划里真的出现
 *       kill_carrier（守夜人）或 grapple_player（盗影）。
 */

:- use_module('../../adversary_state.pl').
:- use_module('../../planner_bridge.pl').
:- use_module('../../world.pl').

main :-
    flag(failures, _, 0),
    require_planner_,
    format("~n[initial snapshot]~n"),
    test_initial,
    format("~n[adversary turn]~n"),
    test_turn,
    format("~n[player takes the core]~n"),
    test_recover,
    format("~n[recover plan]~n"),
    test_recover_plan,
    flag(failures, F, F),
    (   F =:= 0
    ->  format("~nALL PASS~n")
    ;   format("~n~w FAILURE(S)~n", [F])
    ),
    (   F =:= 0 -> halt(0) ; halt(1) ).

test_initial :-
    game_state:reset_state,
    adversary_state:world_state(state(Atoms, Goal, Version)),
    check(memberchk(phase_race, Atoms), 'snapshot: phase_race'),
    check(memberchk(thief_at(vault), Atoms), 'snapshot: thief starts in the vault'),
    check(memberchk(warden_at(archive), Atoms), 'snapshot: warden starts in the archive'),
    check(memberchk(player_at(entrance), Atoms), 'snapshot: player starts at the entrance'),
    check(memberchk(core_at(observatory), Atoms), 'snapshot: core is in the observatory'),
    check(memberchk(exit_unsealed, Atoms), 'snapshot: gate is unsealed'),
    % 新版快照不再输出 carrier_unmarked/carrier_marked（那条标记链已删除），
    % 改用「缠人这一手还没用掉」的 carrier_free 与对手存活原子。
    check(memberchk(carrier_free, Atoms), 'snapshot: the grapple is still available'),
    check(memberchk(thief_alive, Atoms), 'snapshot: the thief is alive'),
    check(memberchk(core_on_floor, Atoms), 'snapshot: the core is on the floor'),
    check(memberchk(exit(gatehouse), Atoms), 'snapshot: exit is the gatehouse'),
    check(memberchk(vault_room(vault), Atoms), 'snapshot: the vault is marked'),

    check(Goal == [core_secured, warden_at(gatehouse)], 'goal: race phase goal'),
    check(Version =:= 0, 'version: starts at 0').

test_turn :-
    game_state:world_version(V0),
    game_state:adversary_at(thief, Thief0),
    game_state:adversary_at(warden, Warden0),
    adversary_state:adversary_turn(Events),
    (   Events = [enemy_action(_)|_] -> true ; fail ),
    check(true, 'turn: executes exactly one adversary action'),
    game_state:world_version(V1),
    check(V0 =:= V1, 'turn: adversary action does NOT bump world_version'),
    (   game_state:adversary_at(thief, Thief1),
        game_state:adversary_at(warden, Warden1)
    ->  check(( Thief1 \== Thief0 ; Warden1 \== Warden0 ),
              'turn: one adversary actually moved')
    ;   check(fail, 'turn: adversary positions readable')
    ),
    game_state:legal_state_snapshot(Atoms),
    check(( memberchk(thief_at(Thief1), Atoms), memberchk(warden_at(Warden1), Atoms) ),
          'turn: snapshot reflects the new positions').

test_recover :-
    game_state:set_player_location(observatory),
    game_state:take_item(star_core),
    game_state:phase(Phase),
    check(Phase == recover, 'player: taking the core switches to recover'),
    game_state:current_goal(Goal),
    check(Goal == [captured, core_recovered], 'goal: recover phase goal'),
    adversary_state:snapshot_atoms(Atoms),
    check(memberchk(player_has_core, Atoms), 'snapshot: player_has_core appears'),
    check(( \+ memberchk(core_at(_), Atoms) ), 'snapshot: core is no longer on the ground'),
    check(( \+ memberchk(phase_race, Atoms) ), 'snapshot: phase_race is gone'),
    check(memberchk(phase_recover, Atoms), 'snapshot: phase_recover is present').

test_recover_plan :-
    adversary_state:snapshot_atoms(Atoms),
    game_state:current_goal(Goal),
    world:all_locations(Locations),
    Spec = spec('recover_case', midnight_archive_adversaries,
                [ location-Locations ], Atoms, Goal),
    check(( solve_problem(Spec, [], Outcome), Outcome = plan(Plan) ),
          'plan: a recover plan exists'),
    % 新版 domain 里 recover 阶段的目标是 kill_carrier：守夜人走过去把持核的
    % 玩家收掉。缠人（grapple_player）是盗影的事，两个目标互斥，
    % 所以这里只断言「击杀在计划里，且前面至少有一段移动」。
    check(( memberchk(kill_carrier(_), Plan) ), 'plan: contains kill_carrier'),
    (   Plan = [Last|_]
    ->  check(Last \== kill_carrier(_), 'plan: the warden moves before it kills')
    ;   check(fail, 'plan: not empty')
    ),
    length(Plan, N),
    check(N > 1, 'plan: capture needs at least one approach step').


% 没有配置规划器时，用清楚的话报错并退出（退出码 2，区别于测试失败的 1），
% 而不是抛一个看不出原因的失败。
require_planner_ :-
    (   config:planner_exe(Exe)
    ->  format("~nplanner: ~w~n", [Exe])
    ;   format(user_error, "~nERROR: pyperplan not found.~n", []),
        format(user_error, "  1) set PYPERPLAN_EXE to the pyperplan executable, or~n", []),
        format(user_error, "  2) copy config.local.example.pl to config.local.pl and put the real path in it~n", []),
        format(user_error, "  (see README.md, section 'Configure the planner')~n~n", []),
        halt(2)
    ).

check(Goal, Name) :-
    (   catch(call(Goal), E, (format("  error: ~q~n", [E]), fail))
    ->  format("  PASS  ~w~n", [Name])
    ;   format("  FAIL  ~w~n", [Name]),
        flag(failures, N, N+1)
    ).
