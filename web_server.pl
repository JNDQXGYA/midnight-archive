/*  web_server.pl -- 浏览器界面入口。负责人：丁。
 *
 *  设计原则：
 *    1. 不替换终端版。`start.` 仍是课程要求的入口，transcript 也基于它；
 *       本文件只是额外提供 `start_web.`，两条路共用同一套 game_state 与规则。
 *    2. 不引入 npm / 构建步骤。老师拿到 ZIP 只需要 swipl 和浏览器，
 *       前端是三个静态文件，由本文件的 HTTP 服务直接吐出去。
 *    3. 地图用 SVG 重绘，不再贴 ASCII。房间坐标与 docs/assets/fig1 保持一致，
 *       数据全部来自 world:room/1 与 world:path/3，不另存一份拓扑。
 *
 *  启动：
 *      ?- [web_server].
 *      ?- start_web.            % 默认 8080
 *      ?- start_web(9000).      % 换端口
 *  然后浏览器打开 http://localhost:8080/
 *
 *  依赖：SWI-Prolog 自带的 http 库，无需额外安装。
 */

:- module(web_server,
          [ start_web/0
          , start_web/1
          , stop_web/0
          , web_port/1
          ]).

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_files)).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(random)).

:- use_module(midnight_archive).
:- use_module(game_state).
:- use_module(world).
:- use_module(content).
:- use_module(player_actions).
:- use_module(history).

% 当前这一局用的随机种子。每局重开时换一个，随状态一起发给前端，
% 这样玩家看到「这局输了」时能记下种子，用 start(Seed, [...]) 复现。
:- dynamic current_seed_/1.

% ---------------------------------------------------------------------------
% 路由
% ---------------------------------------------------------------------------

:- http_handler(root(api/state),   api_state,   []).
:- http_handler(root(api/rules),   api_rules,   []).
:- http_handler(root(api/command), api_command, []).
:- http_handler(root(api/reset),   api_reset,   []).
:- http_handler(root(api/undo),    api_undo,    []).
:- http_handler(root(api/lang),    api_lang,    []).
:- http_handler(root(.),           serve_ui,    [prefix]).

% ---------------------------------------------------------------------------
% 生命周期
% ---------------------------------------------------------------------------

%% web_port(-Port) is det.
%  端口优先取环境变量 PORT，其次 8080。
web_port(Port) :-
    (   catch(getenv('PORT', V), _, fail),
        atom_number(V, P),
        integer(P)
    ->  Port = P
    ;   Port = 8080
    ).

start_web :-
    web_port(Port),
    start_web(Port).

start_web(Port) :-
    integer(Port),
    % 每次起服务都回到默认语言（英文，见 content:lang_/1）。
    % SWI 的进程可能被反复 reload，别把上一轮调试时留下的 zh 带进来。
    catch(content:set_lang(en), _, true),
    random_between(1, 999983, Seed),
    set_random(seed(Seed)),
    retractall(current_seed_(_)),
    assertz(current_seed_(Seed)),
    % v2：九房间图 + 每个对手各自执行。地图与起点由种子随机决定
    % （v2_random）；同一 seed 用 /api/reset 重开就是同一张图。
    midnight_archive:reset_game(v2_random),
    % 默认只开 16 个工作线程，一旦有请求卡住就会把线程池耗尽，
    % 之后页面表现成「点任何键都没反应」。这里放宽到 64 并缩短 HTTP 读超时，
    % 单个请求出错只影响自己，不会再拖死整个服务。
    catch(http_server(http_dispatch, [ port(Port)
                                     , workers(64)
                                     , timeout(30)
                                     ]), Error,
          (   print_message(error, Error),
              format("端口 ~w 可能已被占用，换个端口试试：start_web(9000).~n", [Port]),
              fail
          )),
    format("~n  Web UI 已启动：http://localhost:~w/~n", [Port]),
    world:current_template(Template),
    content:map_title(Template, MapName),
    format("  本局种子：~w  地图：~w（~w）~n", [Seed, MapName, Template]),
    format("  同一个种子在终端跑 start_v2r(~w) 能复现这一局。~n", [Seed]),
    format("  在浏览器中打开上面的地址；要停止服务请执行 stop_web.~n", []),
    format("  界面右上角的 EN / 中文 按钮可切换语言（英文文案在 content_en.pl）。~n", []),
    format("  NPC 模式：v2（每个对手各自执行；守夜人隔一回合行动，对夺核再慢一回合反应）~n~n", []).

stop_web :-
    (   catch(http_stop_server(_, []), _, fail)
    ->  format("Web 服务已停止。~n", [])
    ;   format("没有正在运行的服务。~n", [])
    ).

% ---------------------------------------------------------------------------
% 静态文件
% ---------------------------------------------------------------------------

serve_ui(Request) :-
    ui_dir(Dir),
    % 静态文件同样不缓存：改完前端刷新就能生效，不用清缓存
    http_reply_from_files(Dir, [cache(false)], Request).

%% ui_dir(-Dir) is det.
%  前端静态文件所在目录，相对于本文件的位置。
ui_dir(Dir) :-
    (   prolog_load_context(directory, Here)
    ->  directory_file_path(Here, 'web/ui', Dir)
    ;   Dir = 'web/ui'
    ).

% ---------------------------------------------------------------------------
% API
% ---------------------------------------------------------------------------

%% reply_state(+Fields) is det.
%  取一次当前状态，并进 Fields 一起回给前端。
%  每个会改变世界的接口在回包前都走这里，保证前端拿到的是执行之后的状态。
reply_state(Fields) :-
    state_dict(State),
    put_dict(state, Fields, State, Full),
    % 不缓存：否则浏览器重开一局后仍显示上一次的种子和局面
    reply_json(Full, [ header('Cache-Control'='no-store, no-cache, must-revalidate')
                     , header('Pragma'='no-cache')
                     ]).

%% api_state(+Request) is det.
%  只读：返回当前局面的完整快照，前端据此重绘。
api_state(_Request) :-
    catch(reply_state(_{ ok: true }), Error,
          (   print_message(error, Error),
              reply_json(_{error: 'state_unavailable'}, [status(500)])
          )).

%% api_rules(+Request) is det.
%  右上角「查看规则」要的内容：玩家的目标 + 两个对手的详细规则 + 道具。
%  规则文字只有一份（content:rule_section/4），终端 `rules` 命令用的是同一批
%  事实，所以两个界面不会各说各话。
api_rules(_Request) :-
    findall(_{ key: Key, title: Title, tagline: Tagline, items: Items },
            ( content:rule_section(Key, Title0, Tagline0, Raw),
              atom_string(Title0, Title),
              atom_string(Tagline0, Tagline),
              % 逐条渲染。注意不能写成 findall(... rule_item_(Raw,...) ...)：
              % Raw 是整段条目列表，那样只会产出「一条」记录。
              findall(_{ label: L, text: T },
                      ( member(Item, Raw), rule_item_(Item, L, T) ),
                      Items)
            ),
            Sections),
    reply_json(_{ ok: true, sections: Sections },
               [ header('Cache-Control'='no-store, no-cache, must-revalidate') ]).

%% rule_item_(+Item, -Label, -Text) is det.
%  条目是 Compound(标题, 正文) 就拆成两段，是 Atom 就只有正文（标题给空串）。
%
%  注意 `=..` 的陷阱：任何 Atom 都能拆成单元素列表（atom =.. [atom]），
%  所以只判 `Item =.. [_, L0, T0]` 会让普通 Atom 也"成功"，
%  拿到的 L0/T0 是整段列表的头尾。必须先确认列表长度是 2。
rule_item_(Item, Label, Text) :-
    (   compound_item_(Item, L0, T0)
    ->  to_text_(L0, Label), to_text_(T0, Text)
    ;   Label = '', to_text_(Item, Text)
    ).

compound_item_(Item, Label, Text) :-
    nonvar(Item),
    Item =.. [_, Label, Text].

%% to_text_(+Term, -Text) is det.
%  atom 直接转，其它（理论上不该出现）用 ~w 兜底 —— 宁可显示得难看一点，
%  也不要因为一个手滑写错的条目把整个规则页打成 500。
to_text_(Term, Text) :-
    (   atom(Term)
    ->  atom_string(Term, Text)
    ;   format(string(Text), "~w", [Term])
    ).

%% api_command(+Request) is det.
%  请求体 {"cmd": "go n"}。命令解析复用 midnight_archive 的解析器，
%  执行的输出被捕获成字符串返回给前端，同时附上新状态。
api_command(Request) :-
    catch(http_read_json_dict(Request, Dict), _, fail),
    !,
    (   get_dict(cmd, Dict, Raw),
        catch(atom_string(Raw, CmdAtom), _, fail)
    ->  run_command(CmdAtom)
    ;   ws_text(missing_cmd, Msg),
        reply_state(_{ok: false, output: Msg})
    ).
api_command(_Request) :-
    ws_text(bad_request, Msg),
    reply_json(_{ok: false, output: Msg}, [status(400)]).

run_command(CmdAtom) :-
    atom_string(CmdAtom, Line),
    (   catch(midnight_archive:parse_command_(Line, Command), _, fail)
    ->  % 只在「按下去之前」拍快照：这样回退一次正好回到上一步操作前。
        % 查询类命令（look / status / map …）不消耗回合、也不改状态，
        % 给它们压栈只会让「回退」变成连按好几下都没反应。
        (   consuming_command_(Command)
        ->  catch(history:snapshot, _, true)
        ;   true
        ),
        (   catch(with_output_to(string(Output),
                  midnight_archive:dispatch_(Command)),
                  Error,
                  ( print_message(error, Error), fail ))
        ->  reply_state(_{ ok: true
                        , command: CmdAtom
                        , output: Output
                        })
        ;   ws_text(exec_error, Fail),
            reply_state(_{ ok: false
                        , output: Fail
                        })
        )
    ;   ws_text(unknown_command, Unknown),
        reply_state(_{ ok: false
                    , output: Unknown
                    })
    ).

%% consuming_command_(+Command) is semidet.
%  只有会推进回合的命令才值得存快照。这张表必须与 player_actions 里
%  dispatch_/1 的执行分支保持一致。
consuming_command_(go(_)).
consuming_command_(take(_)).
consuming_command_(drop(_)).
consuming_command_(use(_)).
consuming_command_(unlock).
consuming_command_(escape).
consuming_command_(wait).

%% api_reset(+Request) is det.
%  POST 后重开一局。不传 seed 就随机挑一个（每局不同）；
%  传了就固定用那个，方便复现某次特定的局面。
api_reset(Request) :-
    (   catch(http_read_json_dict(Request, Dict0), _, fail)
    ->  Dict = Dict0
    ;   Dict = _{}
    ),
    (   get_dict(seed, Dict, Given),
        integer(Given),
        Given > 0
    ->  Seed = Given
    ;   random_between(1, 999983, Seed)
    ),
    set_random(seed(Seed)),
    retractall(current_seed_(_)),
    assertz(current_seed_(Seed)),
    midnight_archive:reset_game(v2_random),
    % 新的一局不能继承上一局的回退栈，否则按一下「回退」会跳回上一局。
    history:clear_history,
    % 开局先存一张底片，这样第一步操作之后也能退回到开局状态。
    catch(history:snapshot, _, true),
    reply_state(_{ ok: true, seed: Seed }).

%% api_undo(+Request) is det.
%  回退一步（演示用）。栈空时原样返回当前状态、不报错，但**不能**说「已回退一步」——
%  按钮那边已经按 canUndo 禁用了，这是第二道保险，话说实了才不会让人以为退过了。
api_undo(_Request) :-
    (   catch(history:can_undo, _, fail)
    ->  catch(history:undo, Error,
              ( print_message(error, Error), true )),
        ws_text(undo_done, Message)
    ;   ws_text(undo_empty, Message)
    ),
    reply_state(_{ ok: true, output: Message }).

%% api_lang(+Request) is det.
%  切换界面语言。文案本身由 content 模块负责，这里只管状态与回包；
%  set_lang/1 对非法值抛 domain_error，所以先自己判一遍，别把 400 变成 500。
api_lang(Request) :-
    catch(http_read_json_dict(Request, Dict), _, fail),
    !,
    (   get_dict(lang, Dict, Raw),
        % JSON 里的字符串读出来是 **string**（不是 atom），直接拿去做 `== en`
        % 永远不成立 —— 表现为「点按钮没反应」。所以先统一成 atom 再比。
        catch(to_atom_(Raw, Wanted), _, fail),
        ( Wanted == zh ; Wanted == en )
    ->  content:set_lang(Wanted),
        reply_state(_{ ok: true })
    ;   ws_text(bad_lang, Msg),
        reply_state(_{ ok: false, output: Msg })
    ).
api_lang(_Request) :-
    ws_text(bad_lang_request, Msg),
    reply_json(_{ok: false, output: Msg}, [status(400)]).

%% to_atom_(+Term, -Atom) is semidet.
%  JSON 的字符串值可能是 atom 或 string，取决于 json_read_dict 的选项。
%  两种都收，其它类型（数字、对象）一律失败，由调用方当成非法值处理。
to_atom_(V, A) :- atom(V), !, A = V.
to_atom_(V, A) :- string(V), !, atom_string(A, V).
to_atom_(V, A) :- number(V), !, number_string(A, V).

% ---------------------------------------------------------------------------
% 服务层自己的提示语
%
%   这些是「界面在说话」（回退提示、坏请求），不属于 content 的情节文本，
%   所以不放进 content.pl —— 那张表是给剧情用的，混进来会让人分不清
%   哪句是故事、哪句是错误提示。
% ---------------------------------------------------------------------------

ws_text(Key, Text) :- content:lang(en), !, ws_text_en(Key, Text).
ws_text(Key, Text) :- ws_text_zh(Key, Text).

ws_text_en(undo_done,       'Stepped back one move.').
ws_text_en(undo_empty,      'This is already the earliest step; there is nothing to undo.').
ws_text_en(missing_cmd,     'The cmd field is missing').
ws_text_en(bad_request,     'The body should look like {"cmd": "go n"}').
ws_text_en(exec_error,      'Something failed while executing; see the server log').
ws_text_en(unknown_command, 'Unrecognised command').
ws_text_en(bad_lang,        'lang must be zh or en').
ws_text_en(bad_lang_request, 'The body should look like {"lang": "en"}').
ws_text_en(status_running,  'Running').
ws_text_en(status_won,      'Escaped').
ws_text_en(status_lost,     'Failed').

ws_text_zh(undo_done,       '已回退一步。').
ws_text_zh(undo_empty,      '已经是最早的一步，没有可回退的了。').
ws_text_zh(missing_cmd,     '缺少 cmd 字段').
ws_text_zh(bad_request,     '请求格式应为 {"cmd": "go n"}').
ws_text_zh(exec_error,      '执行时出错，详见终端日志').
ws_text_zh(unknown_command, '无法识别的命令').
ws_text_zh(bad_lang,        'lang 只能是 zh 或 en').
ws_text_zh(bad_lang_request, '请求格式应为 {"lang": "en"}').
ws_text_zh(status_running,  '进行中').
ws_text_zh(status_won,      '已逃脱').
ws_text_zh(status_lost,     '已失败').

% ---------------------------------------------------------------------------
% 状态序列化
% ---------------------------------------------------------------------------

%% state_dict(-State) is det.
%  一次性把前端要用的东西都算好，前端不再自己推导规则。
state_dict(State) :-
    game_state:i_am_at(Room),
    % 当前界面语言：前端据此把按钮、标签也切过去（文案本身已在后端分派完了）
    content:lang(Lang),
    content:room_title(Room, RoomTitle),
    content:room_desc(Room, RoomDesc),
    game_state:lantern_energy(Lantern),
    world:lantern_capacity(LanternMax),
    game_state:turn(Turn),
    game_state:phase(Phase), content:phase_title(Phase, PhaseTitle),
    game_state:gate_state(Gate), content:gate_title(Gate, GateTitle),
    game_state:carrier_status(Carrier), content:carrier_title(Carrier, CarrierTitle),
    game_state:game_status(Status), status_title(Status, StatusTitle),
    game_state:inventory(Items),
    game_state:inventory_weight(Weight),
    world:inventory_capacity(Capacity),
    findall(_{id:I, title:T, weight:W},
            ( member(I, Items), content:item_title(I, T), world:item_weight(I, W) ),
            InventoryJson),
    findall(_{id:I, title:T},
            ( game_state:at(I, Room), content:item_title(I, T) ),
            GroundJson),
    % 星核在被谁拾走之前一直可见：地图上要能标出它在哪个房间。
    % 一旦进了玩家背包或盗影手上，这里就是 null，界面上不再显示。
    (   game_state:at(star_core, CoreRoom)
    ->  CoreRoomJson = CoreRoom
    ;   CoreRoomJson = null
    ),
    % 钥匙同样全程可见：它是胜利必需的两件东西之一，
    % 玩家不该靠逐间搜索去碰运气找它。拿到手后变 null。
    (   game_state:at(brass_key, KeyRoom)
    ->  KeyRoomJson = KeyRoom
    ;   KeyRoomJson = null
    ),
    findall(_{dir:D, dirTitle:DT, to:To, title:RT},
            ( world:path(Room, D, To),
              content:direction_title(D, DT),
              content:room_title(To, RT)
            ),
            ExitsJson),
    findall(_{id:Who, title:WhoTitle, room:R, roomTitle:RTitle, dead:Dead},
            ( game_state:adversary_at(Who, R),
              content:adversary_title(Who, WhoTitle),
              content:room_title(R, RTitle),
              (   Who == thief,
                  catch(npc_v2:thief_dead, _, fail)
              ->  Dead = true
              ;   Dead = false
              )
            ),
            AdversariesJson),
    % 盗影被「星核残响」震住的那一回合，界面上标出来
    (   catch(npc_v2:thief_stunned, _, fail)
    ->  ThiefStunned = true
    ;   ThiefStunned = false
    ),
    % 下一回合有穿堂风：界面上要先提示，玩家才好决定这回合停不停
    (   catch(player_actions:draft_incoming, _, fail)
    ->  DraftIncoming = true
    ;   DraftIncoming = false
    ),
    % 还有没有可回退的快照 —— 「回退」按钮据此禁用
    (   catch(history:can_undo, _, fail)
    ->  CanUndo = true
    ;   CanUndo = false
    ),
    % 诊断：盗影此刻的目标与计划首步。排查「盗影不动」时要看这个，
    % 它能区分「规划器给不出方向」和「它根本没被要求去取核」。
    thief_intent_(ThiefGoalText, ThiefNextText),
    findall(_{id:R, title:T, x:X, y:Y},
            ( world:room(R), content:room_title(R, T), room_pos(R, X, Y) ),
            RoomsJson),
    findall([A, B], ( world:path(A, _, B), A @< B ), LinksJson),
    world:canvas_size(CanvasW, CanvasH),
    (   game_state:game_status(lost),
        catch(game_state:loss_reason(Reason), _, fail),
        content:loss_title(Reason, LossTitle)
    ->  LossJson = _{reason: Reason, title: LossTitle}
    ;   LossJson = null
    ),
    (   current_seed_(Seed)
    ->  true
    ;   Seed = 0
    ),
    world:current_template(Template),
    content:map_title(Template, MapTitle),
    planner_json_(PlannerJson),
    State = _{ room: Room
             , roomTitle: RoomTitle
             , roomDesc: RoomDesc
             , seed: Seed
             , map: MapTitle
             , mapId: Template
             , lantern: Lantern
             , lanternMax: LanternMax
             , turn: Turn
             , phase: Phase
             , phaseTitle: PhaseTitle
             , gate: Gate
             , gateTitle: GateTitle
             , carrier: Carrier
             , carrierTitle: CarrierTitle
             , status: Status
             , statusTitle: StatusTitle
             , inventory: InventoryJson
             , weight: Weight
             , capacity: Capacity
             , ground: GroundJson
             , coreRoom: CoreRoomJson
             , keyRoom: KeyRoomJson
             , exits: ExitsJson
             , adversaries: AdversariesJson
             , thiefStunned: ThiefStunned
             , draftIncoming: DraftIncoming
             , canUndo: CanUndo
             , thiefGoal: ThiefGoalText
             , thiefNext: ThiefNextText
             , rooms: RoomsJson
             , links: LinksJson
             , canvasW: CanvasW
             , canvasH: CanvasH
             , loss: LossJson
             , lang: Lang
             , planner: PlannerJson
             }.

%% planner_json_(-Dict) is det.
%  规划器此刻是否可用，给界面显示一行状态。
%
%  加这一行是因为"对手在规划"和"对手在瞎走"在界面上原本完全无法区分：
%  planner_exe/1 失败时游戏不会报错，只会静默走 fallback_action，看起来
%  就是"AI 有点笨"。而 config.local.pl 被 .gitignore 排除，换台机器
%  （或助教评分环境）恰好是最容易找不到 pyperplan 的场景。
%
%  只读配置、不启动进程，可以放心在每次 /api/state 里带上。
planner_json_(Dict) :-
    (   config:planner_exe_report(Report),
        Report = planner(Source, Exe)
    ->  % 项目内路径显示成相对形式，避免把个人用户名写进界面。
    %  两边都要先化成绝对路径再比：project_root/1 在直接 consult 时是 '.'
    %  这样的相对值，config.local.pl 里写的却是绝对路径，不归一化就对不上。
        (   same_project_(Exe)
        ->  file_base_name(Exe, Base),
            atomic_list_concat(['./', Base], Shown)
        ;   Shown = Exe
        ),
        atom_string(Source, SourceStr),
        atom_string(Shown, ShownStr),
        Dict = _{ ok: true, source: SourceStr, path: ShownStr }
    ;   Dict = _{ ok: false, source: "not_found", path: "" }
    ).

%% same_project_(+Exe) is semidet.
%  Exe 是否落在项目目录内。落在里面的就不该把绝对路径露出到界面上。
%
%  两边都只用绝对路径化，不加 access(read)：project_root/1 是个目录，
%  带 access(read) 去解析它会直接失败，于是所有路径都被判成"项目外"。
same_project_(Exe) :-
    config:project_root(Root),
    catch(absolute_file_name(Exe, AbsExe, [expand(true)]), _, fail),
    catch(absolute_file_name(Root, AbsRoot, [expand(true)]), _, fail),
    atom_concat(AbsRoot, _, AbsExe).

%% thief_intent_(-GoalText, -NextText) is det.
%  盗影这一刻「目标是什么」「缓存计划里排着的下一步是什么」。
%  刻意不调用规划器：/api/state 每回合都会被拉一次，不能为了诊断多跑一遍 Pyperplan。
%  因此 NextText 反映的是「盗影上一回合自己算出来的计划」，不是重新求解的结果。
thief_intent_(GoalText, NextText) :-
    (   catch(npc_v2:thief_dead, _, fail)
    ->  GoalText = 'dead', NextText = ''
    ;   catch(npc_v2:thief_goal(Goal), _, fail)
    ->  (   Goal == []
        ->  GoalText = 'idle'
        ;   term_to_atom_(Goal, GoalText)
        ),
        (   catch(npc_v2:thief_pending_plan(Plan), _, fail)
        ->  (   Plan = [A|_]
            ->  term_to_atom_(A, NextText)
            ;   NextText = 'none'
            )
        ;   NextText = 'no_plan'
        )
    ;   GoalText = 'n/a', NextText = ''
    ).

term_to_atom_(Term, Text) :-
    format(string(Text), "~q", [Term]).

status_title(running, T) :- ws_text(status_running, T).
status_title(won,     T) :- ws_text(status_won, T).
status_title(lost,    T) :- ws_text(status_lost, T).
