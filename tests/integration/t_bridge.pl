/*  t_bridge.pl -- planner_bridge 集成测试。负责人：丙。
 *
 *  运行（在项目根目录）：
 *      swipl -q -g "main, halt" tests/integration/t_bridge.pl
 *
 *  覆盖：problem.pddl 渲染、调用 pyperplan 取计划、计划缓存与失效、计划推进。
 *  不需要甲的状态库，也不需要乙的正式领域文件。
 */

:- use_module('../../planner_bridge.pl').

main :-
    flag(failures, _, 0),
    require_planner_,
    mock_spec(Spec),
    format("~n[render]~n"),
    test_render(Spec),
    format("~n[solve]~n"),
    test_solve(Spec),
    format("~n[cache]~n"),
    test_cache(Spec),
    format("~n[advance]~n"),
    test_advance,
    format("~n[goal guard]~n"),
    test_goal_guard,
    flag(failures, F, F),
    (   F =:= 0
    ->  format("~nALL PASS~n")
    ;   format("~n~w FAILURE(S)~n", [F])
    ),
    (   F =:= 0 -> halt(0) ; halt(1) ).

% 与 mock_domain.pddl 同构的最小世界：两个对手，一个目标。
mock_spec(spec('mock_1_1', 'midnight_archive_adversaries',
               [ location-[vault, archive, atrium, entrance] ],
               [ link(vault, archive),
                 link(archive, atrium),
                 player_at(entrance),
                 thief_at(vault),
                 warden_at(atrium),
                 core_at(atrium),
                 core_on_floor,
                 phase_race,
                 exit_unsealed,
                 thief_alive,
                 warden_not_guarding,
                 carrier_free
               ],
               [ thief_holds_core ])).

test_render(Spec) :-
    check(( render_problem(Spec, T),
            sub_string(T, _, _, _, "(define (problem mock_1_1)") ),
          'render: problem header'),
    check(( render_problem(Spec, T),
            sub_string(T, _, _, _, "(:domain midnight_archive_adversaries)") ),
          'render: domain name'),
    check(( render_problem(Spec, T),
            sub_string(T, _, _, _, "(thief_at vault)") ),
          'render: init fact'),
    check(( render_problem(Spec, T),
            sub_string(T, _, _, _, "vault archive atrium entrance - loc") ),
          'render: typed objects'),
    check(( render_problem(Spec, T),
            \+ sub_string(T, _, _, _, "\r") ),
          'render: LF only, no CR'),
    check(( render_problem(Spec, T),
            \+ sub_string(T, 0, 1, _, "\uFEFF") ),
          'render: no BOM').

test_solve(Spec) :-
    config:project_path('adversary_domain.pddl', Domain),
    check(( exists_file(Domain) ), 'solve: mock domain file present'),
    check(( solve_problem(Spec, [domain(Domain), version(1)], Outcome),
            Outcome == plan([ move_thief(vault,archive),
                              move_thief(archive,atrium),
                              take_core(atrium) ]) ),
          'solve: expected plan').

test_cache(Spec) :-
    plan_goal_key(Spec, Key),
    plan_cache_store(7, Key, [move_thief(vault,archive)]),
    check(( plan_cache_lookup(7, Key, P),
            P == [move_thief(vault,archive)] ),
          'cache: store then lookup'),
    check(( \+ plan_cache_lookup(8, Key, _) ),
          'cache: different version misses'),
    plan_cache_clear,
    check(( \+ cached_plan(_) ), 'cache: clear removes everything').

test_advance :-
    check(( advance_plan([a,b,c], Rest), Rest == [b,c] ),
          'advance: drops the executed head').

% 目标里出现 domain 未声明的谓词时，必须在送进 Pyperplan 之前就拦下来。
% 放进去的后果是 Pyperplan 整份问题报错退出，而那条路径和"无解"共用同一个
% 退出码，线上就分不清是"我们的建模写错了"还是"对手真的走不到目标"。
test_goal_guard :-
    % goal_outside_domain/2 是 semidet：全部合法时失败（没有"多余谓词"可言），
    % 所以断言合法的方式是 "not provable"，不是 "结果等于 []"。
    check(( \+ goal_outside_domain(
                spec(x, x, [], [], [captured, core_recovered, thief_weary]), _) ),
          'guard: a goal made of domain predicates passes'),
    check(( goal_outside_domain(
                spec(x, x, [], [], [exit_sealed, carrier_marked]), Stray),
            Stray == [carrier_marked, exit_sealed] ),
          'guard: unknown predicates are reported, sorted'),
    % 带参数的目标交给 Pyperplan 做类型检查，这一层不重复实现。
    check(( \+ goal_outside_domain(spec(x, x, [], [], [warden_at(gatehouse)]), _) ),
          'guard: parameterised goals are left to the planner').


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
