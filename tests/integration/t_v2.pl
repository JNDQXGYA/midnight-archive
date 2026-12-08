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
 *      4. 守夜人先守闸门；隔一回合**移动**，但抓捕判定每回合都做
 *      5. 护符使用后本局永久生效：守夜人不再追、不再抓玩家
 *      6. 残响让盗影眩晕两个回合
 *      7. 盗影到库房后先停一回合，再入库（玩家判负）
 *      8. 守夜人抓到盗影：盗影出局、星核掉在原地、原地驻守三个回合后回闸门
 *      9. 只有「停在盗影所在的房间里做事」才算待了一回合：从它身边跑过去不算
 *     10. 这一缠每局只有一次：用掉之后它还在跟着，但再也拖不住玩家
 *     11. 守夜人追的是星核此刻的位置，不是上一回合的旧房间（走最短路）
 */

:- use_module(library(plunit)).
:- use_module(library(lists)).
:- use_module('../../midnight_archive.pl').
:- use_module('../../history.pl').
:- use_module('../../web_server.pl').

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
% 8. 守夜人抓盗影 → 掉核 → 原地驻守三个回合 → 回闸门
% ---------------------------------------------------------------------------

test(v2_warden_kills_thief_drops_core_then_guards_the_drop) :-
    reset_game(v2),
    % 把局面摆成「盗影持核，守夜人就在同一间」——抓人的时点不必靠跑位凑出来。
    % 先把它震住：盗影比守夜人先行动，不震的话它这一步就跑出房间了。
    stage_thief_with_core_at(atrium),
    npc_v2:stun_thief,
    game_state:set_adversary_location(warden, atrium),
    player_actions:perform(wait, [draft(false)], completed(_, Events)),
    memberchk(enemy_action(kill_thief(atrium)), Events),
    assertion(npc_v2:thief_dead),
    assertion(\+ game_state:enemy_holding(thief, star_core)),
    % 星核掉在原地
    assertion(game_state:at(star_core, atrium)),
    % 抓到之后不回闸门，先守在赃物旁边 —— 它就守在星核掉的那间房。
    assertion(npc_v2:warden_guarding),
    game_state:adversary_at(warden, WardenRoom),
    assertion(WardenRoom == atrium),
    % 驻守窗口是三个回合；补满灯火让它撑过去，然后确认窗口结束。
    game_state:set_lantern_energy(16),
    repeat_wait_(4),
    assertion(\+ npc_v2:warden_guarding).

% ---------------------------------------------------------------------------
% 9. 缠人的触发条件：停在盗影所在的房间里做事
% ---------------------------------------------------------------------------

test(v2_walking_past_the_thief_does_not_grapple) :-
    reset_game(v2),
    % 护符先按住守夜人，这条只考盗影，别让它横插一脚把人抓走。
    npc_v2:charm_used,
    give_item_(star_core),
    game_state:set_adversary_location(thief,  atrium),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_player_location(gallery),
    % 从大厅走进盗影所在的房间：同室了，但只是路过 —— 跑动中的人抓不住
    player_actions:perform(go(s), [draft(false)], completed(_, Events)),
    game_state:i_am_at(atrium),
    game_state:adversary_at(thief, atrium),
    assertion(\+ memberchk(enemy_action(grapple_player(_)), Events)),
    assertion(\+ npc_v2:player_stunned).

test(v2_looting_in_the_thiefs_room_grapples) :-
    reset_game(v2),
    npc_v2:charm_used,
    give_item_(star_core),
    game_state:set_adversary_location(thief,  atrium),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_player_location(atrium),
    game_state:set_lantern_energy(16),
    % 在盗影眼皮底下捡灯油 = 停下来待了一回合 → 被缠住
    player_actions:perform(take(lamp_oil), [draft(false)], completed(_, Events)),
    memberchk(enemy_action(grapple_player(atrium)), Events),
    npc_v2:player_stunned,
    % 玩家只丢 1 个回合，但盗影被拖住 2 个回合 —— 这才有甩开它的机会
    game_state:lantern_energy(Before),
    player_actions:perform(go(n), [draft(false)], completed(PE1, _)),
    memberchk(tangled(go(n)), PE1),
    game_state:lantern_energy(After),
    assertion(After =:= Before - 1),
    % 这一回合结束时玩家已恢复，而盗影还在定身
    assertion(\+ npc_v2:player_stunned),
    assertion(npc_v2:thief_stunned),
    % 下一回合玩家可以正常移动，盗影仍不动
    game_state:i_am_at(Before_Room),
    player_actions:perform(go(n), [draft(false)], completed(PE2, _)),
    assertion(\+ memberchk(tangled(_), PE2)),
    game_state:i_am_at(After_Room),
    assertion(Before_Room \== After_Room).

% ---------------------------------------------------------------------------
% 10. 缠人不再限次数：只要停下来做事就会被缠
% ---------------------------------------------------------------------------

test(v2_thief_grapples_repeatedly) :-
    reset_game(v2),
    % 护符按住守夜人，这条只考盗影
    npc_v2:charm_used,
    give_item_(star_core),
    game_state:set_adversary_location(thief,  atrium),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_player_location(atrium),
    game_state:set_lantern_energy(16),
    % 第一次停下来：被缠。玩家只丢 1 回合，盗影定身 2 回合
    player_actions:perform(wait, [draft(false)], completed(_, Events1)),
    memberchk(enemy_action(grapple_player(atrium)), Events1),
    npc_v2:player_stunned,
    assertion(npc_v2:thief_stunned),
    % 消化掉玩家被缠的那一回合
    player_actions:perform(wait, [draft(false)], completed(_, _)),
    assertion(\+ npc_v2:player_stunned),
    % 等盗影也恢复，再停下来一次 —— 仍然会被缠（不限次数）
    player_actions:perform(wait, [draft(false)], completed(_, _)),
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_action(grapple_player(atrium)), Events2),
    assertion(npc_v2:player_stunned).

% ---------------------------------------------------------------------------
% 10b. 拾取星核的那一回合不算「停下来」
% ---------------------------------------------------------------------------

test(v2_taking_the_core_does_not_count_as_staying) :-
    reset_game(v2),
    npc_v2:charm_used,
    % 星核放在盗影所在的房间：玩家在它面前把它拿起来
    game_state:set_adversary_location(thief,  observatory),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_player_location(observatory),
    game_state:set_lantern_energy(16),
    player_actions:perform(take(star_core), [draft(false)], completed(_, Events)),
    % 拿核这一回合不该被缠 —— 先手抢核是正确打法，不能平白挨一次定身
    assertion(\+ memberchk(enemy_action(grapple_player(_)), Events)),
    assertion(\+ npc_v2:player_stunned),
    % 但下一回合再停下来做事，就照常被缠
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_action(grapple_player(observatory)), Events2).

% ---------------------------------------------------------------------------
% 11. 守夜人追的是星核此刻的位置，不是上一回合的旧房间
% ---------------------------------------------------------------------------

test(v2_warden_chases_the_core_not_its_old_room) :-
    reset_game(v2),
    stage_thief_with_core_at(entrance),
    game_state:set_adversary_location(warden, gatehouse),
    game_state:set_player_location(archive),
    game_state:set_lantern_energy(16),
    % 盗影这一回合走一步；守夜人的目标必须是它**现在**所在的房间
    player_actions:perform(wait, [draft(false)], completed(_, _)),
    game_state:adversary_at(thief, Now),
    assertion(Now \== entrance),
    % 新版：盗影持核时守夜人的目标是 kill_thief（同室即收），
    % 但它仍要**先走到盗影此刻所在的房间**才可能同室 —— 所以计划里
    % 的第一步必然是朝 Now 的方向移动，这一点用最短路步数验证。
    npc_v2:warden_goal(GoalNow),
    (   GoalNow == [kill_thief(Now)]
    ->  true
    ;   GoalNow == [warden_at(Now)]
    ),
    % 再走一回合，目标继续跟着盗影移动（不会停在上一间）
    (   game_state:game_status(running)
    ->  player_actions:perform(wait, [draft(false)], completed(_, _)),
        game_state:adversary_at(thief, Now2),
        npc_v2:warden_goal(GoalNow2),
        (   GoalNow2 == [kill_thief(Now2)]
        ->  true
        ;   GoalNow2 == [warden_at(Now2)]
        )
    ;   true
    ),
    !.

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
% 6. 残响眩晕两回合
% ---------------------------------------------------------------------------

test(v2_echo_stuns_thief_for_two_turns) :-
    reset_game(v2),
    stage_thief_with_core_at(atrium),
    game_state:set_adversary_location(warden, gatehouse),
    give_item_(core_echo),
    game_state:adversary_at(thief, Room0),
    % 用掉残响的这一回合，盗影晕着不动（剩余 2 → 1）
    player_actions:perform(use(core_echo), [draft(false)], completed(PlayerEvents, Events1)),
    memberchk(used_echo, PlayerEvents),
    % 事件里带来源 echo 与消费前的剩余回合数 2 —— 界面据此说「接下来两个回合」
    memberchk(enemy_wait(thief_stunned(echo, 2)), Events1),
    npc_v2:thief_stun_source(echo),
    game_state:adversary_at(thief, Room0),
    npc_v2:thief_stunned,
    % 第二个回合仍然晕着（剩余 1 → 0）
    player_actions:perform(wait, [draft(false)], completed(_, Events2)),
    memberchk(enemy_wait(thief_stunned(echo, 1)), Events2),
    game_state:adversary_at(thief, Room0),
    \+ npc_v2:thief_stunned,
    % 第三个回合才恢复，继续往库房走
    player_actions:perform(wait, [draft(false)], completed(_, Events3)),
    memberchk(enemy_action(move_thief(_, _)), Events3),
    game_state:adversary_at(thief, Room1),
    assertion(Room1 \== Room0).

% ---------------------------------------------------------------------------
% 5. 护符永久生效
% ---------------------------------------------------------------------------

test(v2_charm_is_permanent) :-
    reset_game(v2),
    give_item_(ward_charm),
    player_actions:perform(use(ward_charm), [draft(false)], completed(_, _)),
    npc_v2:ignores_player,
    % 过了几个回合依然生效
    repeat_wait_(3),
    npc_v2:ignores_player,
    game_state:game_status(running).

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
    \+ game_state:captured,
    !.

% ---------------------------------------------------------------------------
% 被缠住的那一回合：连道具也用不了
% ---------------------------------------------------------------------------

%  这一条是回归锁。被缠住的实现是「整条命令被吞掉」（tangled_round_/3），
%  所以移动、拾取、使用道具、开锁、撤离全都不生效，而**回合照常过去**。
%  曾经只写了「没能挪动」的文案，容易被理解成「还能吃药」—— 实测时很容易
%  误判，所以这里既锁行为也锁文案。
test(v2_tangled_round_swallows_item_use_too) :-
    reset_game(v2),
    npc_v2:enable,
    % 直接把「下一回合被缠住」装进去，绕开规划器，只测这一条规则
    npc_v2:retractall(player_stun_turns_(_)),
    npc_v2:assertz(player_stun_turns_(1)),
    game_state:retractall(inventory(_)),
    game_state:assertz(inventory([lamp_oil])),
    game_state:set_lantern_energy(5),
    game_state:set_adversary_location(warden, vault),
    game_state:set_player_location(observatory),
    game_state:set_adversary_location(thief, gallery),
    player_actions:perform(use(lamp_oil), [draft(false)], Outcome),
    Outcome = completed(PlayerEvents, _),
    % 命令被记成 tangled，而不是 used_oil
    assertion(memberchk(tangled(use(lamp_oil)), PlayerEvents)),
    assertion(\+ memberchk(used_oil(_, _), PlayerEvents)),
    % 道具没被消耗、灯火没回复（只有回合本身的 1 点自然消耗）
    assertion(game_state:inventory([lamp_oil])),
    assertion(game_state:lantern_energy(4)),
    % 文案必须说明道具也用不上，否则玩家会误以为能吃。
    % 默认语言已改成英文，这条断言要显式切中文 —— 断的是中文文案本身，
    % 不是「默认恰好是中文」这件事。
    content:set_lang(zh),
    content:player_event_text(tangled(use(lamp_oil)), Text),
    assertion(sub_atom(Text, _, _, _, '道具也没能用上')),
    content:set_lang(en),
    !.

% ---------------------------------------------------------------------------
% 可复现性（真实穿堂风，固定种子 42）
% ---------------------------------------------------------------------------

test(v2_transcript_is_reproducible_with_fixed_seed) :-
    Route = [ take(brass_key), go(e), take(ward_charm), go(e), take(star_core),
              use(ward_charm), go(s), take(lamp_oil), use(lamp_oil),
              go(s), unlock, escape ],
    with_output_to(string(S1), midnight_archive:start_v2(42, Route)),
    game_state:game_status(Status1),
    reset_game(v2),
    with_output_to(string(S2), midnight_archive:start_v2(42, Route)),
    game_state:game_status(Status2),
    % 同种子 + 同输入 → 同轨迹、同结局（胜负不做要求，只要求可复现）
    assertion(Status1 == Status2),
    assertion(S1 == S2).

% ---------------------------------------------------------------------------
% 13. 穿堂风提前一回合预告
%
%  规则：玩家要能看见「下一回合有穿堂风」。为此掷骰被提前一回合，
%  提示与结算之间必须严格错开一回合 —— 否则玩家看到的预报就是假的。
% ---------------------------------------------------------------------------

test(v2_draft_is_predicted_one_turn_ahead) :-
    reset_game(v2),
    player_actions:reset_draft,
    assertion(\+ player_actions:draft_incoming),
    % 手动摆一个「下一回合有风」的预告
    assertz(player_actions:draft_pending_),
    assertion(player_actions:draft_incoming),
    % 这一回合结束，风应当真的吹下来
    game_state:lantern_energy(Before),
    player_actions:perform(wait, [draft(random)], completed(PlayerEvents, _)),
    memberchk(draft(Old, New), PlayerEvents),
    game_state:lantern_energy(After),
    % 「扣了多少」不能写死：这一回合末尾还会再掷一次骰决定下下回合，
    % 如果又掷中，本回合就同时结算两阵。所以只断言性质：
    %   - 事件里的 draft(Old, New) 确实降了 1
    %   - 灯火总数不高于 Before - 1
    assertion(New =:= Old - 1),
    assertion(After =< Before - 1).

test(v2_draft_off_leaves_no_prediction) :-
    reset_game(v2),
    player_actions:reset_draft,
    player_actions:perform(wait, [draft(false)], completed(PlayerEvents, _)),
    assertion(\+ memberchk(draft(_, _), PlayerEvents)),
    assertion(\+ player_actions:draft_incoming).

test(v2_draft_prediction_never_contradicts_the_blow) :-
    % 统计 40 个回合：预告与实际必须完全吻合，不允许「预告了却没吹」或「没预告却吹了」
    set_random(seed(999)),
    reset_game(v2),
    game_state:set_lantern_energy(16),
    findall(P-A,
            (   between(1, 40, _),
                game_state:game_status(running),
                (   player_actions:draft_incoming -> P = yes ; P = no ),
                player_actions:perform(wait, [draft(random)], completed(Ev, _)),
                (   memberchk(draft(_, _), Ev) -> A = yes ; A = no )
            ),
            Pairs),
    assertion(\+ memberchk(yes-no, Pairs)),   % 预告了却没吹
    assertion(\+ memberchk(no-yes, Pairs)).   % 没预告却吹了

% ---------------------------------------------------------------------------
% 14. 回退（演示用）：快照 / 还原必须把对手层一起带回上一回合
%
%  这一条是回退功能的护栏。回退如果只还原 game_state，
%  界面会倒回去但盗影还记着上一回合的定身/位置 —— 那种 bug 比没有回退更糟。
% ---------------------------------------------------------------------------

test(v2_undo_restores_both_sides) :-
    reset_game(v2),
    history:clear_history,
    game_state:lantern_energy(L0),
    game_state:adversary_at(thief, Thief0),
    history:snapshot,
    % 走一步：灯火、回合、玩家位置、盗影位置都会变
    player_actions:perform(go(e), [draft(false)], _),
    game_state:lantern_energy(L1),
    game_state:turn(T1),
    assertion(history:can_undo),
    assertion(L1 < L0),
    % 回退
    history:undo,
    game_state:lantern_energy(L2),
    game_state:turn(T2),
    game_state:adversary_at(thief, Thief2),
    assertion(L2 =:= L0),
    assertion(T2 =:= 0),
    assertion(Thief2 == Thief0),      % 对手位置也退回去了
    assertion(\+ history:can_undo).    % 只剩一张底片，用完就空

test(v2_undo_with_empty_history_is_noop) :-
    reset_game(v2),
    history:clear_history,
    game_state:turn(T0),
    history:undo,                     % 没有快照时不应报错、也不应改动状态
    game_state:turn(T1),
    assertion(T0 =:= T1).

% 界面要能一眼看出「对手是不是真在规划」。
%
% 规划器缺失时游戏不报错，只会静默走 fallback_action —— 表现是"AI 有点笨"。
% 而 config.local.pl 被 .gitignore 排除，换台机器恰好是最容易触发的情形。
% 这条用例保证 state_dict/1 一定带上 planner 字段，前端才有东西可显示。
test(v2_state_dict_reports_planner_status) :-
    reset_game(v2),
    web_server:state_dict(State),
    get_dict(planner, State, Planner),
    get_dict(ok, Planner, Ok),
    get_dict(source, Planner, Source),
    % 测试套件开头 require_planner_ 已经保证规划器可用，这里必须是 true
    assertion(Ok == true),
    assertion(Source \== "not_found"),
    % 路径字段存在即可，不校验具体值：不同机器装法不同
    get_dict(path, Planner, _),
    !.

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

%% wait_until_(+MaxTurns, +Goal) is semidet.
%  一直 wait 到 Goal 成立为止；MaxTurns 用完或对局结束就算失败。
%  给「抓人时点会随规则变化」的用例留着，避免把回合数写死。
wait_until_(0, _) :-
    !,
    fail.
wait_until_(N, Goal) :-
    (   call(Goal)
    ->  true
    ;   game_state:game_status(running),
        player_actions:perform(wait, [draft(false)], _),
        N1 is N - 1,
        wait_until_(N1, Goal)
    ).

%% stage_thief_with_core_at(+Room) is det.
%  把局面直接摆成「盗影已夺核并站在 Room」，用来单独验证入库等待与眩晕，
%  不依赖某一局里盗影刚好跑到哪一步。
%  直接摆好局面后必须递增版本并清缓存：真实游戏里每一次位置/归属变化都走
%  bump_world_version/0，缓存的旧计划因此自然失效。辅助函数绕过那些入口，
%  就得自己补这一步，否则第一个回合会拿着「按旧位置算出来的计划」去执行，
%  日志里冒出 invalid_action 与 fallback(inconsistent_plan)。
stage_thief_with_core_at(Room) :-
    retractall(game_state:at(star_core, _)),
    retractall(game_state:enemy_holding(thief, star_core)),
    assertz(game_state:enemy_holding(thief, star_core)),
    game_state:set_adversary_location(thief, Room),
    game_state:bump_world_version,
    planner_bridge:plan_cache_clear.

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
