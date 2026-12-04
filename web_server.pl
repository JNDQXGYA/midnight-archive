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

% 当前这一局用的随机种子。每局重开时换一个，随状态一起发给前端，
% 这样玩家看到「这局输了」时能记下种子，用 start(Seed, [...]) 复现。
:- dynamic current_seed_/1.

% ---------------------------------------------------------------------------
% 路由
% ---------------------------------------------------------------------------

:- http_handler(root(api/state),   api_state,   []).
:- http_handler(root(api/command), api_command, []).
:- http_handler(root(api/reset),   api_reset,   []).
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
    random_between(1, 999983, Seed),
    set_random(seed(Seed)),
    retractall(current_seed_(_)),
    assertz(current_seed_(Seed)),
    midnight_archive:reset_game(random),
    catch(http_server(http_dispatch, [port(Port)]), Error,
          (   print_message(error, Error),
              format("端口 ~w 可能已被占用，换个端口试试：start_web(9000).~n", [Port]),
              fail
          )),
    format("~n  Web UI 已启动：http://localhost:~w/~n", [Port]),
    format("  本局种子：~w（想复现就在终端跑 start(~w, [...])）~n", [Seed, Seed]),
    format("  在浏览器中打开上面的地址；要停止服务请执行 stop_web.~n~n", []).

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

%% api_command(+Request) is det.
%  请求体 {"cmd": "go n"}。命令解析复用 midnight_archive 的解析器，
%  执行的输出被捕获成字符串返回给前端，同时附上新状态。
api_command(Request) :-
    catch(http_read_json_dict(Request, Dict), _, fail),
    !,
    (   get_dict(cmd, Dict, Raw),
        catch(atom_string(Raw, CmdAtom), _, fail)
    ->  run_command(CmdAtom)
    ;   reply_state(_{ok: false, output: '缺少 cmd 字段'})
    ).
api_command(_Request) :-
    reply_json(_{ok: false, output: '请求格式应为 {"cmd": "go n"}'}, [status(400)]).

run_command(CmdAtom) :-
    atom_string(CmdAtom, Line),
    (   catch(midnight_archive:parse_command_(Line, Command), _, fail)
    ->  (   catch(with_output_to(string(Output),
                  midnight_archive:dispatch_(Command)),
                  Error,
                  ( print_message(error, Error), fail ))
        ->  reply_state(_{ ok: true
                        , command: CmdAtom
                        , output: Output
                        })
        ;   reply_state(_{ ok: false
                        , output: '执行时出错，详见终端日志'
                        })
        )
    ;   reply_state(_{ ok: false
                    , output: '无法识别的命令'
                    })
    ).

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
    midnight_archive:reset_game(random),
    reply_state(_{ ok: true, seed: Seed }).

% ---------------------------------------------------------------------------
% 状态序列化
% ---------------------------------------------------------------------------

%% state_dict(-State) is det.
%  一次性把前端要用的东西都算好，前端不再自己推导规则。
state_dict(State) :-
    game_state:i_am_at(Room),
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
    findall(_{dir:D, dirTitle:DT, to:To, title:RT},
            ( world:path(Room, D, To),
              content:direction_title(D, DT),
              content:room_title(To, RT)
            ),
            ExitsJson),
    findall(_{id:Who, title:WhoTitle, room:R, roomTitle:RTitle},
            ( game_state:adversary_at(Who, R),
              content:adversary_title(Who, WhoTitle),
              content:room_title(R, RTitle)
            ),
            AdversariesJson),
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
    State = _{ room: Room
             , roomTitle: RoomTitle
             , roomDesc: RoomDesc
             , seed: Seed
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
             , exits: ExitsJson
             , adversaries: AdversariesJson
             , rooms: RoomsJson
             , links: LinksJson
             , canvasW: CanvasW
             , canvasH: CanvasH
             , loss: LossJson
             }.

status_title(running, '进行中').
status_title(won,     '已逃脱').
status_title(lost,    '已失败').
