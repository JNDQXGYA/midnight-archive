/*  acceptance_tests/ui_acceptance.pl -- 界面层与通关路线验收。负责人：丁。
 *
 *  运行（项目根目录）：
 *      swipl -g "consult('acceptance_tests/ui_acceptance.pl'), run_acceptance, halt."
 *  或进入 swipl：
 *      ?- [acceptance_tests/ui_acceptance].
 *      ?- run_acceptance.
 *
 *  与甲、丙的测试分工：
 *      tests/unit/t_state.pl           甲的动态知识库不变量
 *      tests/integration/              丙的桥接、执行、缓存、回退
 *      acceptance_tests/               丁的界面渲染与端到端通关
 *
 *  本文件用真实 game_state 与真实规划器，不使用 mock。
 *  通关项较慢（每局数秒），界面项很快；全部合计约 15 秒。
 */

:- use_module(library(filesex), [directory_file_path/3]).

:- prolog_load_context(directory, Here),
   directory_file_path(Here, '../midnight_archive.pl', Entry),
   load_files(Entry).

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(random)).
:- use_module(library(yall)).

% ---------------------------------------------------------------------------
% 入口
% ---------------------------------------------------------------------------

run_acceptance :-
    % 本套断言全是中文文本。默认语言已改成英文（网页一进来是英文版），
    % 所以这里必须显式锁中文 —— 靠「默认恰好是 zh」是不稳的，改一次默认就全红。
    catch(content:set_lang(zh), _, true),
    banner,
    checks(Checks),
    run_checks(Checks, 0, 0, Passed, Failed),
    banner,
    (   Failed =:= 0
    ->  format("  RESULT: ~w passed, 0 failed~n", [Passed])
    ;   format("  RESULT: ~w passed, ~w FAILED~n", [Passed, Failed])
    ),
    banner.

run_checks([], P, F, P, F).
run_checks([Name-Goal|T], P0, F0, P, F) :-
    % checks/1 是一个大项，各项里的同名变量会被共享；执行前 copy 一份。
    copy_term(Name-Goal, FreshName-FreshGoal),
    (   catch(call(FreshGoal), Error,
              ( print_message(error, Error), fail ))
    ->  format("  [PASS] ~w~n", [FreshName]),
        P1 is P0 + 1, F1 = F0
    ;   format("  [FAIL] ~w~n", [FreshName]),
        P1 = P0, F1 is F0 + 1
    ),
    run_checks(T, P1, F1, P, F).

banner :-
    length(C, 74), maplist(=(0'=), C), atom_codes(A, C),
    format("~n  ~w~n", [A]).

% ---------------------------------------------------------------------------
% 断言辅助
% ---------------------------------------------------------------------------

% 每项检查前重开一局：调用 midnight_archive:reset_game/0。
% 这里不另定义同名谓词 —— 它会与模块导入冲突。

% 输出里是否含某个 atom
contains(Text, Atom) :-
    atom_string(Atom, Needle),
    sub_string(Text, _, _, _, Needle).

% 捕获某谓词的输出
captured(Goal, Text) :-
    with_output_to(string(Text), call(Goal)).

% 按终端显示列数计算宽度（汉字 2 列）
display_cols(Text, Cols) :-
    string_codes(Text, Codes),
    foldl([C, A0, A]>>( ( C > 127 -> A is A0 + 2 ; A is A0 + 1 ) ), Codes, 0, Cols).

% ---------------------------------------------------------------------------
% 验收项
% ---------------------------------------------------------------------------

checks([

% --- 命令表：课程要求 start. 必须先打印可用命令 --------------------------
'instructions list every command syntax'-
    ( midnight_archive:reset_game,
      captured(ui:show_instructions, S),
      forall(content:command(_, Syntax, _, _), contains(S, Syntax)) ),

'instructions list every group'-
    ( midnight_archive:reset_game,
      captured(ui:show_instructions, S),
      forall(content:command_group(_, Title), contains(S, Title)) ),

'instructions mark turn cost'-
    ( midnight_archive:reset_game,
      captured(ui:show_instructions, S),
      contains(S, '耗 1 回合') ),

% --- 平面图 --------------------------------------------------------------
'map shows all seven rooms'-
    ( midnight_archive:reset_game,
      captured(ui:show_map, S),
      forall((world:room(R), content:room_title(R, T)), contains(S, T)) ),

'map marks player position'-
    ( midnight_archive:reset_game,
      captured(ui:show_map, S),
      contains(S, '@') ),

% 上排 4 个房间、下排 3 个，两行宽度本就不同，
% 因此不再要求等宽，只要求每行的方框都按列对齐渲染出来。
'map renders box rows'-
    ( midnight_archive:reset_game,
      captured(ui:show_map, S),
      split_string(S, "\n", "", Lines),
      include([L]>>sub_string(L, _, _, _, "+---"), Lines, Rows),
      length(Rows, N),
      N >= 2,
      forall(member(R, Rows), ( display_cols(R, W), W > 20 )) ),

'map agrees with path/3'-
    ( midnight_archive:reset_game,
      captured(ui:map_selfcheck, S),
      contains(S, 'OK') ),

% --- 房间视图 ------------------------------------------------------------
'room view lists description, items, exits, adversaries'-
    ( midnight_archive:reset_game,
      captured(ui:show_room, S),
      contains(S, '入口'),
      contains(S, '钥匙'),
      contains(S, '出口：'),
      contains(S, '盗影') ),

'room view follows player movement'-
    ( midnight_archive:reset_game,
      player_actions:perform(go(n), _),
      captured(ui:show_room, S),
      contains(S, '大厅') ),

% 移动后应连地图一起刷新；原地动作（take/use/unlock）不应重复整张图
% 九房间图的入口只向东通往长廊，所以这里用 go(e) 而不是旧七房间的 go(n)。
'move refreshes the floor plan'-
    ( midnight_archive:reset_game,
      captured(midnight_archive:start(42, [go(e)]), S),
      contains(S, '@ = 你'),
      contains(S, '【长廊】') ),

'stationary action does not redraw the map'-
    ( midnight_archive:reset_game,
      captured(midnight_archive:start(42, [take(brass_key)]), S),
      \+ contains(S, '@ = 你') ),

% --- 状态面板 ------------------------------------------------------------
'state panel shows all fields'-
    ( midnight_archive:reset_game,
      captured(ui:show_state, S),
      forall(member(F, ['位置', '阶段', '灯火', '回合', '闸门', '标记',
                        '背包', '对手', '局面']),
             contains(S, F)) ),

'state panel translates phase'-
    ( midnight_archive:reset_game,
      player_actions:perform(take(brass_key), _),
      player_actions:perform(go(n), _),
      player_actions:perform(go(e), _),
      player_actions:perform(take(star_core), _),
      game_state:phase(recover),
      captured(ui:show_state, S),
      contains(S, '追索') ),

'lantern bar is twelve cells'-
    ( midnight_archive:reset_game,
      captured(ui:show_state, S),
      contains(S, '############') ),

% --- 物品栏 --------------------------------------------------------------
'inventory empty at start'-
    ( midnight_archive:reset_game,
      captured(ui:show_inventory, S),
      contains(S, '空（0 / 4）') ),

'inventory lists items with weight'-
    ( midnight_archive:reset_game,
      player_actions:perform(take(brass_key), _),
      captured(ui:show_inventory, S),
      contains(S, '钥匙'),
      contains(S, '1 / 4') ),

% --- 事件翻译 ------------------------------------------------------------
'all six adversary event types are rendered'-
    ( midnight_archive:reset_game,
      captured(ui:show_events(
          [ enemy_action(move_thief(vault, archive)),
            invalid_action(take_core(vault)),
            replan(player_took_core),
            fallback(no_solution),
            enemy_wait(no_legal_action),
            game_message('灯芯噼啪响了一声。') ]), S),
      contains(S, '盗影从库房潜行到档案室'),
      contains(S, '已不合法'),
      contains(S, '重新规划'),
      contains(S, '确定性回退'),
      % v3.2 删掉了「对手本回合按兵不动：」这个前缀，wait_text/2 只留原因本身。
      contains(S, '当前没有合法动作'),
      contains(S, '灯芯噼啪响了一声') ),

'unknown event is not swallowed'-
    ( midnight_archive:reset_game,
      captured(ui:show_events([something_new(x)]), S),
      contains(S, 'something_new') ),

'player events are translated'-
    ( midnight_archive:reset_game,
      captured(ui:show_player_events([moved(entrance, atrium), took(brass_key)]), S),
      contains(S, '你从入口走到大厅'),
      contains(S, '你取得钥匙') ),

% --- 命令回显（transcript 必需） -----------------------------------------
'command echo restores player syntax'-
    ( midnight_archive:reset_game,
      captured(ui:show_command_echo(go(n)), S1),
      contains(S1, 'archive> go n'),
      captured(ui:show_command_echo(take(brass_key)), S2),
      contains(S2, 'take brass_key') ),

% --- 端到端：胜利 --------------------------------------------------------
% 九房间图 t_v2：入口→长廊→天文室取核→展览馆→闸门。
% 闸门口会被盗影缠住一次（它与你同速，这是设计），所以 escape 要按两次：
% 第一次被吞掉但回合照走、盗影因此虚弱两回合，第二次才真正踏出去。
% 这条路线也顺带验证了「缠人只吞命令、不吞回合」和「盗影同回合虚弱」。
'victory route wins with fixed seed'-
    ( midnight_archive:reset_game,
      set_random(seed(2)),
      captured(midnight_archive:start(2,
          [ take(brass_key), go(e), go(e), take(star_core),
            go(s), go(s), unlock, escape, escape ]), S),
      game_state:game_status(won),
      contains(S, '你跨出了档案馆'),
      contains(S, '缠住了你') ),

'victory transcript is reproducible'-
    ( midnight_archive:reset_game,
      captured(midnight_archive:start(2,
          [ take(brass_key), go(e), go(e), take(star_core),
            go(s), go(s), unlock, escape, escape ]), S1),
      midnight_archive:reset_game,
      captured(midnight_archive:start(2,
          [ take(brass_key), go(e), go(e), take(star_core),
            go(s), go(s), unlock, escape, escape ]), S2),
      S1 == S2 ),

% --- 端到端：失败 --------------------------------------------------------
% 九房间图灯火只够撑 10 回合，而盗影固定 10 回合左右就入库 —— 两条败因几乎
% 同时到达，谁先判负取决于穿堂风。种子 4 实测吹了 4 阵风，灯火在第 8 回合
% 归零，判定为 lantern_empty；种子 2/3/42 同一条命令会先被判 core_secured。
% 所以这里钉死种子 4：断言的是「灯火耗尽这条判负分支能被走到」，不是「随便
% 一局都会这样输」。
'lantern failure is reported'-
    ( midnight_archive:reset_game,
      captured(midnight_archive:start(4,
          [ wait, wait, wait, wait, wait, wait, wait, wait,
            wait, wait, wait, wait, wait, wait, wait, wait ]), S),
      game_state:game_status(lost),
      game_state:loss_reason(Reason),
      Reason == lantern_empty,
      contains(S, '灯火熄灭') ),

'illegal move does not spend a turn'-
    ( midnight_archive:reset_game,
      player_actions:perform(go(n), _),
      game_state:turn(T1),
      % 大厅只有西、东、南三个出口，没有北
      player_actions:perform(go(n), Outcome),
      Outcome == rejected(no_path(n)),
      game_state:turn(T2),
      T1 =:= T2 ),

% --- 边界：不存在的命令不给对手额外回合 ----------------------------------
'unknown command is rejected without a turn'-
    ( midnight_archive:reset_game,
      game_state:turn(T1),
      player_actions:perform(fly(away), Outcome),
      Outcome = rejected(unknown_action(_)),
      game_state:turn(T2),
      T1 =:= T2 )

]).
