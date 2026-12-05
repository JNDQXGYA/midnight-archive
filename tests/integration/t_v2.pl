/*  t_v2.pl -- v2 玩法端到端测试（单一种子、单一地图）。负责人：丁。
 *
 *  运行（项目根目录，需能调用 Pyperplan 2.1）：
 *      swipl -q -g "run_tests, halt" tests/integration/t_v2.pl
 *
 *  按需求「只用单一种子、单一地图测试」：全部用例都跑在 t_v2 这张九房间固定图上，
 *  穿堂风用 draft(false) 关掉（需要真随机的只有可复现性那一项，固定种子 42）。
 *
 *  覆盖的 v2 规则：
 *      1. 九房间 + 展览馆/画室 + 三瓶灯油；入口在地图最边缘，玩家在入口出生
 *      2. 两个对手各自执行（同一回合各走一步，不再队首阻塞）
 *      3. 盗影直奔星核；夺核时原地留下「星核残响」
 *      4. 守夜人先守闸门；隔一回合行动，且对盗影夺核慢一回合反应
 *      5. 护符使用后本局永久生效：守夜人不再追、不再抓玩家
 *      6. 残响让盗影眩晕一回合
 *      7. 盗影到库房后先停一回合，再入库（玩家判负）
 *      8. 守夜人抓到盗影：盗影出局、星核掉在原地、随后守夜人回闸门
 */

:- use_module(library(plunit)).
:- use_module(library(lists)).
:- use_module('../../midnight_archive.pl').

:- initialization(require_planner_, main).

require_planner_ :-
    (   config:planner_exe(_)
    ->  true
    ;   format(user_error, "~nERROR: pyperplan not found; v2 tests did not run.~n", []),
        format(user_error, "Set PYPERPLAN_EXE or configure config.local.pl first.~n", []),
        halt(2)
    ).

:- begin_tests(v2).

% ---------------------------------------------------------------------------
% 1. 地图
% ---------------------------------------------------------------------------

test(v2_map_has_nine_rooms_two_galleries_three_oils) :-
    reset_game(v2),
    world:all_locations(Rooms),
    length(Rooms, 9),
    memberchk(gallery_north, Rooms),
    memberchk(gallery_south, Rooms),
    findall(R, game_state:at(lamp_oil, R), Oils),
    length(Oils, 3),
    % 入口固定在地图最边缘（左上角），玩家在入口出生，星核固定在天文室
    world:room_pos(entrance, EX, EY),
    findall(X, world:room_pos(_, X, _), Xs), min_list(Xs, MinX),
    EX =:= MinX,
    EY =:= 60,
    game_state:i_am_at(entrance),
    game_state:at(star_core, observatory),
    world:current_template(t_v2).

% ---------------------------------------------------------------------------
% 2. 各自执行 + 4. 隔一回合行动
% ---------------------------------------------------------------------------

test(v2_each_adversary_acts_on_its_own) :-
    reset_game(v2),
    game_state:adversary_at(thief, Thief0),
    game_state:adversary_at(warden, Warden0),
    % 奇数回合：两个对手同一回合各走一步
    player_actions:perform(wait, [draft(false)], completed(_, Events1)),
    memberchk(enemy_action(move_thief(_, _)), Events1),
    memberchk(enemy_action(move_warden(_, _)), Events1),
    game_state:adversary_at(thief, Thief1), Thief1 \== Thief0,
    game_state:adversary_at(warden, Warden1), Warden1 \== Warden0,
    % 偶数回合：盗影照常行动，守夜人歇着
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_action(move_thief(_, _)), Events2),
    memberchk(enemy_wait(warden_rest), Events2),
    game_state:adversary_at(warden, Warden1).

% ---------------------------------------------------------------------------
% 3. 盗影夺核 + 残响
% ---------------------------------------------------------------------------

test(v2_thief_goes_straight_for_the_core_and_leaves_an_echo) :-
    reset_game(v2),
    % 玩家原地等 5 回合：盗影 4 步走到天文室，第 5 回合夺核
    repeat_wait_(4),
    player_actions:perform(wait, [draft(false)], completed(_, Events)),
    memberchk(enemy_action(take_core(observatory)), Events),
    memberchk(enemy_action(core_echo_left(observatory)), Events),
    game_state:at(core_echo, observatory),
    game_state:enemy_holding(thief, star_core),
    \+ game_state:at(star_core, _).

% ---------------------------------------------------------------------------
% 8. 守夜人抓盗影 → 掉核 → 回闸门
% ---------------------------------------------------------------------------

test(v2_warden_kills_thief_drops_core_then_returns_to_gate) :-
    reset_game(v2),
    repeat_wait_(7),
    npc_v2:thief_dead,
    \+ game_state:enemy_holding(thief, star_core),
    game_state:at(star_core, DropRoom),
    assertion(DropRoom \== observatory),
    % 抓到之后不再追玩家，回闸门驻守。
    % 灯火只有 12，撑不到它自己走回去，所以先补满再让它走。
    game_state:set_lantern_energy(12),
    repeat_wait_(6),
    game_state:game_status(running),
    game_state:adversary_at(warden, gatehouse),
    \+ npc_v2:warden_returning.

% ---------------------------------------------------------------------------
% 7. 库房停一回合再入库（把局面直接摆好，单独验证这条规则）
% ---------------------------------------------------------------------------

test(v2_thief_waits_one_turn_in_vault_before_depositing) :-
    reset_game(v2),
    stage_thief_with_core_at(vault),
    game_state:set_adversary_location(warden, gatehouse),
    % 第一回合：停在库房，不入库
    player_actions:perform(wait, [draft(false)], completed(_, Events1)),
    memberchk(enemy_wait(settling_deposit), Events1),
    \+ game_state:core_secured,
    game_state:game_status(running),
    % 第二回合：入库，玩家判负
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_action(secure_core(vault)), Events2),
    game_state:core_secured,
    game_state:game_status(lost),
    game_state:loss_reason(core_secured).

% ---------------------------------------------------------------------------
% 6. 残响眩晕一回合
% ---------------------------------------------------------------------------

test(v2_echo_stuns_thief_for_exactly_one_turn) :-
    reset_game(v2),
    stage_thief_with_core_at(atrium),
    game_state:set_adversary_location(warden, gatehouse),
    give_item_(core_echo),
    game_state:adversary_at(thief, Room0),
    % 用掉残响的这一回合，盗影晕着不动
    player_actions:perform(use(core_echo), [draft(false)], completed(PlayerEvents, Events1)),
    memberchk(used_echo, PlayerEvents),
    memberchk(enemy_wait(thief_stunned), Events1),
    game_state:adversary_at(thief, Room0),
    \+ npc_v2:thief_stunned,
    % 下一回合恢复正常，继续往库房走
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_action(move_thief(_, _)), Events2),
    game_state:adversary_at(thief, Room1),
    assertion(Room1 \== Room0).

% ---------------------------------------------------------------------------
% 5. 护符永久生效 + 端到端胜利
% ---------------------------------------------------------------------------

test(v2_charm_is_permanent_and_route_wins) :-
    reset_game(v2),
    Route = [ take(brass_key), go(e), take(ward_charm), go(e), take(star_core),
              use(ward_charm), go(s), go(s), unlock, escape ],
    run_route_(Route),
    npc_v2:ignores_player,
    game_state:game_status(won),
    \+ game_state:captured,
    \+ game_state:core_secured.

test(v2_charm_keeps_warden_from_catching_player_in_its_room) :-
    reset_game(v2),
    % 玩家拿着星核站在守夜人面前：没护符会被抓，有护符不会
    give_item_(star_core),
    game_state:set_adversary_location(warden, atrium),
    game_state:set_player_location(atrium),
    player_actions:perform(wait, [draft(false)], completed(_, Events0)),
    memberchk(enemy_action(catch_player(atrium)), Events0),
    game_state:game_status(lost),
    game_state:loss_reason(captured),
    % 同一局面 + 护符：守夜人不动手
    reset_game(v2),
    give_item_(star_core),
    give_item_(ward_charm),
    game_state:set_adversary_location(warden, atrium),
    game_state:set_player_location(atrium),
    player_actions:perform(use(ward_charm), [draft(false)], completed(_, _)),
    game_state:game_status(running),
    \+ game_state:captured.

% ---------------------------------------------------------------------------
% 可复现性（真实穿堂风，固定种子 42）
% ---------------------------------------------------------------------------

test(v2_transcript_is_reproducible_with_fixed_seed) :-
    Route = [ take(brass_key), go(e), take(ward_charm), go(e), take(star_core),
              use(ward_charm), go(s), take(lamp_oil), use(lamp_oil),
              go(s), unlock, escape ],
    with_output_to(string(S1), midnight_archive:start_v2(42, Route)),
    game_state:game_status(won),
    reset_game(v2),
    with_output_to(string(S2), midnight_archive:start_v2(42, Route)),
    game_state:game_status(won),
    assertion(S1 == S2).

:- end_tests(v2).

% ---------------------------------------------------------------------------
% 辅助
% ---------------------------------------------------------------------------

run_route_([]).
run_route_([Command|Rest]) :-
    player_actions:perform(Command, [draft(false)], Outcome),
    assertion(Outcome = completed(_, _)),
    run_route_(Rest).

repeat_wait_(0) :- !.
repeat_wait_(N) :-
    player_actions:perform(wait, [draft(false)], Outcome),
    assertion(Outcome = completed(_, _)),
    N1 is N - 1,
    repeat_wait_(N1).

%% stage_thief_with_core_at(+Room) is det.
%  把局面直接摆成「盗影已夺核并站在 Room」，用来单独验证入库等待与眩晕，
%  不依赖某一局里盗影刚好跑到哪一步。
stage_thief_with_core_at(Room) :-
    retractall(game_state:at(star_core, _)),
    retractall(game_state:enemy_holding(thief, star_core)),
    assertz(game_state:enemy_holding(thief, star_core)),
    game_state:set_adversary_location(thief, Room).

%% give_item_(+Item) is det.
%  直接把物品塞进玩家背包（星核会顺带切到 recover 阶段）。
give_item_(Item) :-
    game_state:inventory(Items0),
    retractall(game_state:inventory(_)),
    assertz(game_state:inventory([Item|Items0])),
    (   Item == star_core
    ->  game_state:set_phase(recover)
    ;   true
    ).

% 与较新版本 PLUnit 的 assertion/1 等价；失败会直接让当前测试失败。
assertion(Goal) :-
    call(Goal).
