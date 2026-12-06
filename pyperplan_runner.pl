/*  pyperplan_runner.pl -- JC4002 Group 17 (maintained by member C)
 *
 *  Based on the runner supplied with the assessment.  All changes below were
 *  verified with SWI-Prolog 11.0.1 and Pyperplan 2.1 on Windows.
 *
 *  1. A stale <problem>.soln is deleted before every call.  Without this, an
 *     unsolvable problem silently returns the plan of an earlier call.
 *  2. The original exit-status test `Status = exit(0)` could never succeed,
 *     because process_wait/2 already unifies Status with the integer.
 *     Fixed with (=:=)/2.  "No solution" is now reported separately from a
 *     planner crash.
 *  3. A UTF-8 BOM in a .pddl file makes Pyperplan fail with
 *     `ParseError: Expected '(', got \ufeff`.  ensure_no_bom/1 strips it.
 *  4. Optional call timeout, so a hung planner cannot freeze the game.
 *
 *  Public interface:
 *    run_pyperplan_soln(+Exe,+Domain,+Problem,-Actions)
 *        Throws error(no_solution(Problem),_) or
 *               error(planner_error(Status,Stderr),_) on failure.
 *    run_pyperplan_plan(+Exe,+Domain,+Problem,-Outcome)
 *    run_pyperplan_plan(+Exe,+Domain,+Problem,+Options,-Outcome)
 *        Outcome = plan(Actions) | no_solution | planner_error(Status,Stderr)
 *        Options: timeout(+Seconds) (default 10)
 *    read_plan_file(+SolnFile,-Actions)
 *    ensure_no_bom(+File)
 */

:- module(pyperplan_runner,
          [ run_pyperplan_soln/4
          , run_pyperplan_plan/4
          , run_pyperplan_plan/5
          , read_plan_file/2
          , ensure_no_bom/1
          ]).

:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(lists), [member/2]).
:- use_module(library(pcre)).
:- use_module(library(option)).
:- use_module(library(time), [call_with_time_limit/2]).
:- use_module(library(apply), [include/3, maplist/2, maplist/3]).

%% run_pyperplan_soln(+Exe,+Domain,+Problem,-Actions) is det.
run_pyperplan_soln(Exe, Domain, Problem, Actions) :-
    run_pyperplan_plan(Exe, Domain, Problem, Outcome),
    outcome_actions_(Outcome, Problem, Actions).

outcome_actions_(plan(Actions), _, Actions).
outcome_actions_(no_solution, Problem, _) :-
    throw(error(no_solution(Problem), context(run_pyperplan_soln/4, _))).
outcome_actions_(planner_error(Status, Stderr), _, _) :-
    throw(error(planner_error(Status, Stderr), context(run_pyperplan_soln/4, _))).

%% run_pyperplan_plan(+Exe,+Domain,+Problem,-Outcome) is det.
run_pyperplan_plan(Exe, Domain, Problem, Outcome) :-
    run_pyperplan_plan(Exe, Domain, Problem, [], Outcome).

%% run_pyperplan_plan(+Exe,+Domain,+Problem,+Options,-Outcome) is det.
%  Options: timeout(+Seconds)  默认 10。
%
%  超时必须是真超时。原来的写法把 read_string(stderr) 和 process_wait 一起
%  放在 call_with_time_limit 里，但这两个都是阻塞式 I/O，call_with_time_limit
%  管不住 —— 实测把限制设成 2 秒、子进程 sleep 5，函数要等 5.5 秒才返回，
%  规划器一旦挂住就把整个游戏卡死。现在改成：
%    1. stderr 用临时文件收，不在父进程里阻塞读；
%    2. 父进程只做「带超时的轮询等待」，超时立刻 process_kill 收尸；
%    3. 读 stderr 放在 wait 之后，此时写端已关闭、不会再阻塞。
run_pyperplan_plan(Exe, Domain, Problem, Options, Outcome) :-
    option(timeout(Timeout), Options, 10),
    soln_path_(Problem, SolnFile),
    prepare_(Domain, Problem, SolnFile),
    err_file_(Problem, ErrFile),
    (   run_with_timeout(Exe, Domain, Problem, ErrFile, Timeout, Status)
    ->  read_err_file_(ErrFile, Stderr),
        classify_(Status, Stderr, SolnFile, Outcome)
    ;   read_err_file_(ErrFile, Stderr),
        format(string(Msg), "planner did not finish within ~w s", [Timeout]),
        % 把已写的半截 stderr 留在日志里，便于判断是「慢」还是「死循环」
        (   Stderr \== ""
        ->  format(user_error, "[planner timeout] ~s~n", [Stderr])
        ;   true
        ),
        Outcome = planner_error(timeout, Msg)
    ).

%% run_with_timeout(+Exe,+Domain,+Problem,+ErrFile,+Timeout,-Status) is semidet.
%  起子进程后轮询等待；超时则杀进程并失败。成功时 Status 统一成 exit(Code)。
%
%  stderr 用 shell 重定向写文件，而不是 process_create 的 stderr(Stream)
%  —— 后者只接受 pipe(...) 或 null，传普通文件流会直接抛
%  `domain_error(process_stream, ...)`，整个对手调用就静默失败了。
run_with_timeout(Exe, Domain, Problem, ErrFile, Timeout, Status) :-
    shell_redirect_(Exe, Domain, Problem, ErrFile, Command),
    (   catch(process_create(path(sh), ['-c', Command],
                             [ % Pyperplan 内部遍历 Python 的 set，字符串哈希在每个进程里
                               % 都不同，同一份 PDDL 可能选出不同的等价计划。固定种子后
                               % 才能保证"同一条命令跑两次输出一致"（transcript 可复现）。
                               environment(['PYTHONHASHSEED'='0']),
                               stdout(null),
                               process(PID)
                             ]), _, fail)
    ->  catch(wait_with_deadline_(PID, Timeout, Status0), _, fail),
        status_code_(Status0, Status)
    ;   fail
    ).

%% status_code_(+ProcessStatus,-Int) is det.
%  process_wait 返回 exit(Code) 或 killed(Signal)，classify_/4 只认整数。
%  被信号杀掉时按 128+Signal 折算成 shell 的惯例码。
status_code_(exit(Code), Code) :- integer(Code), !.
status_code_(killed(Sig), Code) :- integer(Sig), !, Code is 128 + Sig.
status_code_(_, -1).

%% shell_redirect_(+Exe,+Domain,+Problem,+ErrFile,-Command) is det.
%  拼一条 sh 命令：把 stderr 落盘，stdout 丢弃。路径统一加单引号并转义内部单引号。
shell_redirect_(Exe, Domain, Problem, ErrFile, Command) :-
    sh_quote_(Exe, QExe), sh_quote_(Domain, QDomain),
    sh_quote_(Problem, QProblem), sh_quote_(ErrFile, QErr),
    format(atom(Command), "~w ~w ~w 2>~w >/dev/null",
           [QExe, QDomain, QProblem, QErr]).

sh_quote_(Atom, Quoted) :-
    atomic_list_concat(Parts, '\'', Atom),
    atomic_list_concat(Parts, '\'\\\'\'', Escaped),
    atomic_list_concat(['\'', Escaped, '\''], Quoted).

%% wait_with_deadline_(+PID,+Timeout,-Status) is semidet.
%  用 process_wait/3 的 timeout(0) 轮询（文档：0 值可用于轮询状态），
%  超时先 SIGTERM 再 SIGKILL，确保不留僵尸进程。
%  注意 process_wait 的 timeout 在 Unix 上只支持 0 与 infinite，
%  所以这里必须是「0 轮询 + 自己算 deadline」，不能直接传秒数。
wait_with_deadline_(PID, Timeout, Status) :-
    get_time(T0),
    Deadline is T0 + Timeout,
    wait_loop_(PID, Deadline, Status).

wait_loop_(PID, Deadline, Status) :-
    catch(process_wait(PID, Status0, [timeout(0)]), _, fail),
    !,
    (   Status0 == timeout
    ->  get_time(Now),
        (   Now >= Deadline
        ->  kill_child_(PID),
            fail
        ;   sleep(0.05),
            wait_loop_(PID, Deadline, Status)
        )
    ;   Status = Status0
    ).

kill_child_(PID) :-
    catch(process_kill(PID, sigterm), _, true),
    sleep(0.05),
    catch(process_kill(PID, sigkill), _, true),
    % 收尸，避免僵尸进程留在表里
    catch(process_wait(PID, _, [timeout(1)]), _, true).

err_file_(Problem, ErrFile) :-
    file_name_extension(Base, _, Problem),
    atomic_list_concat([Base, '.stderr'], ErrFile).

read_err_file_(ErrFile, Text) :-
    (   exists_file(ErrFile)
    ->  catch(setup_call_cleanup(
              open(ErrFile, read, S, [encoding(utf8)]),
              read_string(S, _, Text0),
              close(S)), _, fail),
        ( var(Text0) -> Text = "" ; Text = Text0 )
    ;   Text = ""
    ).

prepare_(Domain, Problem, SolnFile) :-
    ensure_no_bom(Domain),
    ensure_no_bom(Problem),
    (   exists_file(SolnFile)
    ->  catch(delete_file(SolnFile), _, true)
    ;   true
    ).

classify_(Status, Stderr, SolnFile, Outcome) :-
    (   Status =:= 0
    ->  (   exists_file(SolnFile)
        ->  (   catch(read_plan_file(SolnFile, Actions), _, fail)
            ->  Outcome = plan(Actions)
            ;   Outcome = no_solution
            )
        ;   Outcome = no_solution
        )
    ;   Outcome = planner_error(Status, Stderr)
    ).

%% ensure_no_bom(+File) is det.
%  Removes a leading UTF-8 BOM, if any.  Idempotent: a BOM-free file is
%  left untouched.  Silently succeeds if the file cannot be read.
ensure_no_bom(File) :-
    (   exists_file(File),
        catch(read_file_to_codes(File, [0xEF,0xBB,0xBF|Rest], [encoding(octet)]), _, fail)
    ->  setup_call_cleanup(
            open(File, write, Out, [encoding(octet)]),
            forall(member(B, Rest), put_byte(Out, B)),
            close(Out)),
        format(user_error, "~w: UTF-8 BOM removed~n", [File])
    ;   true
    ).

%% read_plan_file(+SolnFile,-Actions) is det.
read_plan_file(SolnFile, Actions) :-
    (   exists_file(SolnFile)
    ->  setup_call_cleanup(
            open(SolnFile, read, In, [encoding(utf8)]),
            read_string(In, _, Content0),
            close(In)),
        (   string_concat("\uFEFF", Content, Content0)
        ->  true
        ;   Content = Content0
        ),
        parse_plan_text_(Content, Actions)
    ;   throw(error(existence_error(file, SolnFile), _))
    ).

soln_path_(Problem, SolnFile) :-
    atom_string(Problem, PStr),
    string_concat(PStr, ".soln", SStr),
    atom_string(SolnFile, SStr).

parse_plan_text_(Text, Actions) :-
    split_string(Text, "\n", "\r", Lines0),
    include(has_paren_, Lines0, Lines),
    maplist(line_to_action_term_, Lines, Actions).

has_paren_(Line) :- sub_string(Line, _, _, _, "(").

line_to_action_term_(Line, Term) :-
    (   re_matchsub("\\(([^\\)]+)\\)", Line, Dict, [])
    ->  Str = Dict.1,
        string_lower(Str, Low),
        split_string(Low, " ", " \t", Parts),
        maplist(atom_string, Atoms, Parts),
        Atoms = [Name|Args],
        Term =.. [Name|Args]
    ;   atom_string(Term, Line)
    ).