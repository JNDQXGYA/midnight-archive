/*  t_runner.pl -- pyperplan_runner 回归测试。负责人：丙。
 *
 *  运行（项目根目录）：
 *      swipl -q -g "main, halt" tests/integration/t_runner.pl
 *
 *  这三个用例对应我们修掉的三处问题，测试文件在运行时生成，
 *  不往仓库里提交带 BOM 的 PDDL 或陈旧的 .soln：
 *    1. stale  -- 先种一个假 .soln，再求解，必须拿到真计划而不是假计划
 *    2. unsolvable -- 目标不可达，必须得到 no_solution 而不是崩溃
 *    3. bom   -- problem 文件带头 UTF-8 BOM，必须被自动剥掉后正常求解
 */

:- use_module('../../planner_bridge.pl').
:- use_module('../../pyperplan_runner.pl').
:- use_module(library(readutil), [read_file_to_codes/3]).

main :-
    flag(failures, _, 0),
    require_planner_,
    config:ensure_runtime_dir,
    config:project_path('adversary_domain.pddl', Domain),
    run_stale(Domain),
    run_unsolvable(Domain),
    run_bom(Domain),
    run_invalid_goal(Domain),
    flag(failures, F, F),
    (   F =:= 0
    ->  format("~nALL PASS~n")
    ;   format("~n~w FAILURE(S)~n", [F])
    ),
    (   F =:= 0 -> halt(0) ; halt(1) ).

solvable_spec(spec('runner_solvable', 'midnight_archive_adversaries',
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

% 星核不在任何地方 => take_core 永远不可用 => 无解
unsolvable_spec(spec('runner_unsolvable', 'midnight_archive_adversaries',
                     [ location-[vault, archive, atrium, entrance] ],
                     [ link(vault, archive),
                       link(archive, atrium),
                       player_at(entrance),
                       thief_at(vault),
                       warden_at(atrium),
                       phase_race,
                       exit_unsealed,
                       thief_alive,
                       warden_not_guarding,
                       carrier_free
                     ],
                     [ thief_holds_core ])).

% 1. 陈旧 .soln
run_stale(Domain) :-
    solvable_spec(Spec),
    case_file(stale, Problem),
    config:planner_exe(Exe),
    write_problem(Spec, Problem),
    atom_concat(Problem, '.soln', Soln),
    plant_soln_(Soln, "(bogus_action)"),
    format("[stale]~n"),
    run_pyperplan_plan(Exe, Domain, Problem, Outcome),
    check(( Outcome = plan(Plan),
            Plan \= [],
            \+ memberchk(bogus_action, Plan),
            Plan = [move_thief(vault,archive)|_] ),
          'stale .soln is replaced by a real plan').

% 2. 无解
run_unsolvable(Domain) :-
    unsolvable_spec(Spec),
    case_file(unsolvable, Problem),
    config:planner_exe(Exe),
    write_problem(Spec, Problem),
    format("~n[unsolvable]~n"),
    run_pyperplan_plan(Exe, Domain, Problem, Outcome),
    check(Outcome == no_solution, 'unsolvable problem yields no_solution'),
    check(( catch(run_pyperplan_soln(Exe, Domain, Problem, _), Err, true),
            Err = error(no_solution(_), _) ),
          'run_pyperplan_soln throws no_solution').

% 3. BOM
run_bom(Domain) :-
    solvable_spec(Spec),
    case_file(bom, Problem),
    config:planner_exe(Exe),
    write_problem(Spec, Problem),
    prepend_bom_(Problem),
    format("~n[bom]~n"),
    check(( read_first_bytes_(Problem, [0xEF,0xBB,0xBF]) ),
          'fixture really starts with a BOM'),
    run_pyperplan_plan(Exe, Domain, Problem, Outcome),
    check(( Outcome = plan([move_thief(vault,archive)|_]) ),
          'BOM is stripped and the problem is solved').

% 4. 语法错误不能被当成"无解"
%
%  这是 2026-12-08 那次排查的直接产物：Pyperplan 对"目标不可达"和
%  "PDDL 里用了未声明的谓词"退出码都是 1，旧实现只看退出码，于是把
%  66 次合法无解误报成 66 次规划器故障，上层只播报一次就整局静默回退，
%  玩家看到的现象是"对手在乱走"。
%
%  这里故意往目标里塞一个 domain 没声明的谓词，断言拿到的是
%  planner_error 而不是 no_solution —— 两者一旦混为一谈，线上就再也
%  分不清"对手确实没路走"和"我们的 PDDL 写错了"。
run_invalid_goal(Domain) :-
    solvable_spec(spec(Name, DomName, Objs, Init, _)),
    case_file(invalid_goal, Problem),
    config:planner_exe(Exe),
    write_problem(spec(Name, DomName, Objs, Init, [totally_unknown_predicate]), Problem),
    format("~n[invalid goal]~n"),
    run_pyperplan_plan(Exe, Domain, Problem, Outcome),
    check(( Outcome = planner_error(_, Msg),
            sub_string(Msg, _, _, _, "unknown predicate") ),
          'a PDDL semantic error is reported as planner_error, not no_solution').

case_file(Name, Path) :-
    atomic_list_concat(['runner_', Name, '.pddl'], File),
    config:runtime_path(File, Path).

plant_soln_(File, Text) :-
    setup_call_cleanup(open(File, write, Out, [encoding(utf8)]),
                       format(Out, "~w~n", [Text]),
                       close(Out)).

prepend_bom_(File) :-
    read_file_to_codes(File, Codes, [encoding(octet)]),
    setup_call_cleanup(open(File, write, Out, [encoding(octet)]),
                       format(Out, "~s", [[0xEF,0xBB,0xBF|Codes]]),
                       close(Out)).

read_first_bytes_(File, Bytes) :-
    setup_call_cleanup(open(File, read, In, [encoding(octet)]),
                       read_string(In, 3, Head),
                       close(In)),
    string_codes(Head, Bytes).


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
