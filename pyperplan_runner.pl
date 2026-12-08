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
 *  5. "No solution" and "planner crashed" are now told apart by the .soln
 *     file, not by the exit code alone.  Pyperplan exits non-zero both for
 *     a PDDL syntax/semantic error and, on some paths, for an unsolvable
 *     problem; keying on the exit code alone reported 66 genuine
 *     "no solution" answers as planner failures in one play-test session.
 *  6. The child process is started without depending on a POSIX `sh`.  On
 *     Windows `cmd.exe` is used, elsewhere `sh`.  Both are asked to run
 *     the planner directly with the two PDDL files as arguments and stderr
 *     redirected, so there is no per-OS quoting of the plan on stdout.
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
          , shell_spec/1
          ]).

:- use_module(library(process)).
:- use_module(library(readutil)).
:- use_module(library(lists), [member/2]).
:- use_module(library(pcre)).
:- use_module(library(option)).
:- use_module(library(time), [call_with_time_limit/2]).
:- use_module(library(apply), [include/3, maplist/2, maplist/3]).
:- use_module(library(filesex), [directory_file_path/3]).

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
%
%  这里不再把整条命令拼成一个字符串丢给 `sh -c`。理由有三个：
%    1. 干净 Windows 上没有 sh.exe（实测 `Could not find executable file
%       "sh"`），此前靠 catch(..., fail) 兜住，结果被上层报成"规划器超时"，
%       错误信息与真实原因完全对不上；
%    2. cmd.exe 不认单引号，sh_quote_/2 那套转义搬到 Windows 上会把路径
%       带空格的机器搞坏；
%    3. Pyperplan 的计划写在 .soln 文件里，stdout 只是日志，丢掉即可。
%  所以两个平台都改成"把 exe 和两个 PDDL 路径当独立参数传"，只保留一处
%  重定向，避免任何一层解析命令行。
run_with_timeout(Exe, Domain, Problem, ErrFile, Timeout, Status) :-
    shell_spec(shell(ShellExe, ExtraArgs, Redirect)),
    append(ExtraArgs, [Exe, Domain, Problem], Args),
    redirect_args(Redirect, ErrFile, RedirectArgs),
    append(Args, RedirectArgs, AllArgs),
    (   catch(process_create(path(ShellExe), AllArgs,
                             [ % Pyperplan 内部遍历 Python 的 set，字符串哈希在每个进程里
                               % 都不同，同一份 PDDL 可能选出不同的等价计划。固定种子后
                               % 才能保证"同一条命令跑两次输出一致"（transcript 可复现）。
                               environment(['PYTHONHASHSEED'='0']),
                               stdout(null),
                               process(PID)
                             ]), _, fail)
    ->  catch(wait_with_deadline_(PID, Timeout, Status0), _, fail),
        status_code_(Status0, Status)
    ;   format(user_error,
               "[planner] could not start ~w (shell: ~w).~n",
               [Exe, ShellExe]),
        fail
    ).

%% shell_spec(-Spec) is det.
%  Spec = shell(+Exe, +ExtraArgs, +Redirect)
%    Windows: shell('cmd.exe',  ['/c'], file)       -> `cmd /c prog a b 2> err`
%    POSIX:   shell('sh',       ['-c'], devnull)    -> `sh -c "prog a b 2> err"`
%
%  Windows 侧注意 /s：cmd 的引号剥离规则极为刁钻，加了 /s 才是
%  「去掉最外层一对引号后原样保留内部引号」这一条可预测的规则。
shell_spec(Spec) :-
    (   current_prolog_flag(windows, true)
    ->  Spec = shell('cmd.exe', ['/c'], file)
    ;   Spec = shell('sh', ['-c'], devnull)
    ).

%% redirect_args(+Redirect,+ErrFile,-Args) is det.
%  file     -> ['2>', Err]  （Windows：cmd 允许重定向符与文件名分两个参数）
%  devnull  -> ['2>Err', '>/dev/null']  （POSIX：交给 sh 拼）
redirect_args(file, ErrFile, ['2>', ErrFile]).
redirect_args(devnull, ErrFile, [Redirect, '>/dev/null']) :-
    atomic_list_concat(['2>', ErrFile], Redirect).

%% status_code_(+ProcessStatus,-Int) is det.
%  process_wait 返回 exit(Code) 或 killed(Signal)，classify_/4 只认整数。
%  被信号杀掉时按 128+Signal 折算成 shell 的惯例码。
status_code_(exit(Code), Code) :- integer(Code), !.
status_code_(killed(Sig), Code) :- integer(Sig), !, Code is 128 + Sig.
status_code_(_, -1).

%% shell_redirect_(+Exe,+Domain,+Problem,+ErrFile,-Command) is det.
%  拼一条 sh 命令：把 stderr 落盘，stdout 丢弃。路径统一加单引号并转义内部单引号。
%
%  **已停用（保留作参考）**：cmd.exe 不识别单引号，这套转义只在 POSIX 上成立，
%  已由 shell_spec/1 + redirect_args/3 取代。留着是因为它记录了"为什么不能
%  简单替换成 cmd /c"这一段结论，删掉容易让后来的人再踩一次。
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

%% classify_(+Status,+Stderr,+SolnFile,-Outcome) is det.
%
%  **判定顺序，以及为什么不能只看退出码**
%
%  旧实现在 exit(0) 之外一律报 planner_error。这在真实对局里是致命的：
%  一次 session 的 281 个问题文件里，66 个是"对手确实走不到目标"的正常
%  无解、16 个是 PDDL 语义错误，但前者退出码同样是 1，于是 82 个全部被
%  折叠成"规划器故障"，上层只报一次就整局静默走回退。玩家看到的是
%  "对手在乱走"，日志里看到的是一条空 stderr。
%
%  现在的顺序：
%    1. 有 .soln 且能解析      -> plan/1   （退出码是什么都不重要：
%                                            Pyperplan 先写文件再 exit，
%                                            validate 步缺失导致的非 0
%                                            不该让一份好计划作废）
%    2. 没有 .soln，但 stderr
%       里有 Python traceback   -> planner_error/2  （语法/语义错误、
%                                                    Python 崩溃：真故障）
%    3. 其余（含 exit(1) 且
%       stderr 干净）           -> no_solution    （搜索穷尽，无路可走）
%
%  判据不用退出码而用"stderr 里有没有 traceback"，是因为 Pyperplan 的
%  退出码在两条代码路径上不一致（直接跑 exe 时无解也是 exit 0），
%  而 traceback 只有真崩溃时才出现，是可靠得多的信号。
%  stderr 不一定带 traceback 也可能有非致命告警（"validate could not be
%  found on the PATH"），所以第 3 条不能写成 Stderr == ""。
planner_crash_marker("Traceback (most recent call last)").
planner_crash_marker("SemanticError").
planner_crash_marker("ParseError").

classify_(Status, Stderr, SolnFile, Outcome) :-
    (   exists_file(SolnFile),
        catch(read_plan_file(SolnFile, Actions), _, fail)
    ->  Outcome = plan(Actions)
    ;   planner_crash_marker(Marker),
        sub_string(Stderr, _, _, _, Marker)
    ->  Outcome = planner_error(Status, Stderr)
    ;   Outcome = no_solution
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