/*  npc_v2.pl -- 每个对手各自执行的新玩法（实验分支）。负责人：丁。
 *
 *  与 v1 的区别只有一个，但很关键：**不再是「两个对手共享一条联合计划、
 *  每回合推进一步」**，而是每个对手各有各的目标、各有各的计划缓存，
 *  每回合各自走一步。盗影和守夜人因此可以同时推进，不会再出现
 *  「盗影站在星核旁等守夜人走完四步」这种队首阻塞。
 *
 *  职责（v2）：
 *      盗影    开局直奔星核所在房间 → 取核 → 送到库房 → 在库房停一回合
 *              → secure_core 入库（玩家判负）
 *      守夜人  开局去闸门驻守；盗影夺核后**慢一回合**才转向追击
 *              隔一回合行动（奇数回合动，偶数回合歇）
 *              抓到玩家 → 玩家判负（captured）
 *              抓到盗影 → 盗影出局，星核掉在原地
 *              抓到之后回到闸门
 *      护符    使用后本局永久生效：守夜人不再把玩家当目标（仍会追盗影）
 *      残响    盗影夺走星核时原地留下一件「星核残响」；玩家当场引动它，
 *              盗影接下来两个回合眩晕不动
 *      选路    等步数路线里，盗影优先走离守夜人更远的那条（见 safer_route_/3）
 *
 *  实现上全部复用丙的 PDDL 管线：adversary_state:turn_for/3 把「某个对手的
 *  目标」交给同一个求解器，得到只含该对手动作的计划；缓存键里带目标哈希，
 *  所以两个对手的计划互不干扰。
 *
 *  只有四件事是脚本层的（PDDL 里没有对应动作）：
 *      - 库房「停一回合」：盗影到达库房且持核时，本回合记为等待
 *      - 抓捕判定：守夜人走到持有者所在房间即判定
 *      - 盗影出局后不再行动
 *      - 眩晕与残响：纯脚本层的计数标记，不进 PDDL
 */

:- module(npc_v2,
          [ enable/0
          , disable/0
          , enabled/0
          , reset_npc/0
          , npc_round/1
          , charm_used/0
          , ignores_player/0
          , thief_dead/0
          , stun_thief/0
          , thief_stunned/0
          , warden_returning/0
          , thief_pending_plan/1
          ]).

:- use_module(library(lists)).
:- use_module(game_state).
:- use_module(world).
:- use_module(adversary_state).
:- use_module(planner_bridge).

:- dynamic enabled_/0.
:- dynamic thief_dead_/0.
% 眩晕剩余回合数（不是布尔）。残响一次震两回合，所以这里要能记 2。
:- dynamic thief_stun_turns_/1.
:- dynamic echo_dropped_/0.
:- dynamic deposit_ready_/0.
:- dynamic ignores_player_/0.
:- dynamic last_goal_/2.
% 守夜人刚抓完人，还要走完「回闸门」这一段
:- dynamic warden_returning_/0.
% 本回合开始时，盗影是否已经持核、站在哪个房间。
% 只在「盗影持核」时才有事实；它既是「核已被拿起」的开关，
% 也保存了上一回合末的位置 —— 守夜人据此做出慢一回合的反应。
:- dynamic round_start_thief_room_/1.

% ---------------------------------------------------------------------------
% 开关与每局重置
% ---------------------------------------------------------------------------

enable  :- retractall(enabled_), assertz(enabled_).
disable :- retractall(enabled_).
enabled :- enabled_.

reset_npc :-
    retractall(thief_dead_),
    retractall(thief_stun_turns_(_)),
    retractall(echo_dropped_),
    retractall(deposit_ready_),
    retractall(ignores_player_),
    retractall(warden_returning_),
    retractall(round_start_thief_room_(_)),
    retractall(last_goal_(_, _)).

thief_dead :- thief_dead_.
thief_stunned :- thief_stun_turns_(N), N > 0.
ignores_player :- ignores_player_.
warden_returning :- warden_returning_.

%% charm_used is det.
%  护符：本局永久不再被守夜人当作目标。
charm_used :-
    retractall(ignores_player_),
    assertz(ignores_player_).

%% stun_thief is det.
%  玩家引动「星核残响」：盗影接下来的两个回合都不动。
%  用计数器而不是布尔，是因为两回合要跨两次 thief_turn 递减。
stun_thief :-
    retractall(thief_stun_turns_(_)),
    assertz(thief_stun_turns_(2)).

% ---------------------------------------------------------------------------
% 一个对手轮：盗影先动，守夜人后动
% ---------------------------------------------------------------------------

%% npc_round(-Events) is det.
%  和 v1 的 adversary_turn/1 同签名，perform/2 直接换调用即可。
npc_round(Events) :-
    snapshot_round_start,
    thief_turn(ThiefEvents),
    (   game_state:game_status(running)
    ->  warden_turn(WardenEvents)
    ;   WardenEvents = []
    ),
    arrive_at_gate_,
    append(ThiefEvents, WardenEvents, Events).

%% snapshot_round_start is det.
%  在盗影动作之前拍一张快照：盗影此刻是否已经持核、站在哪个房间。
%  守夜人的目标判定只读这张快照，所以它在盗影「刚夺走星核」的那一回合
%  仍然按「核还在原处」行事（继续回闸门），要到下一回合才改口追击 ——
%  这是有意的迟钝：守夜人不是全知的裁判，它的反应慢一回合。
snapshot_round_start :-
    retractall(round_start_thief_room_(_)),
    (   thief_holds_core,
        game_state:adversary_at(thief, Room)
    ->  assertz(round_start_thief_room_(Room))
    ;   true
    ).

%% arrive_at_gate_ is det.
%  守夜人走回闸门后，「回闸门」这件事就完成了，下一回合重新按局面决定目标
%  （如果玩家又拿着星核出现在它面前，它会重新开始追）。
arrive_at_gate_ :-
    (   warden_returning_,
        game_state:adversary_at(warden, Room),
        world:exit_location(Room)
    ->  retractall(warden_returning_)
    ;   true
    ).

% ---------------------------------------------------------------------------
% 盗影
% ---------------------------------------------------------------------------

%% thief_turn(-Events) is det.
thief_turn(Events) :-
    (   thief_dead_
    ->  Events = []
    ;   thief_stun_turns_(Remaining), Remaining > 0
    ->  % 被「星核残响」震着：这一回合什么都不做，剩余回合数减一。
        % 震两回合意味着它要连丢两次行动，守夜人因此有机会贴上来。
        Left is Remaining - 1,
        retractall(thief_stun_turns_(_)),
        (   Left > 0
        ->  assertz(thief_stun_turns_(Left))
        ;   true
        ),
        Events = [enemy_wait(thief_stunned)]
    ;   game_state:game_status(running)
    ->  house_keeping,
        (   settling_deposit
        ->  assertz(deposit_ready_),
            Events = [enemy_wait(settling_deposit)]
        ;   thief_goal(Goal),
            (   Goal == []
            ->  Events = []
            ;   switch_goal(thief, Goal),
                fallback_target_(thief, Goal, Target),
                catch(adversary_state:turn_for(Goal, [fallback_target(Target)], Ev0),
                      _, Ev0 = []),
                quiet_when_idle(Ev0, Ev1),
                safer_route_(Ev1, Target, Ev2),
                maybe_drop_echo_(Ev2, Events)
            )
        )
    ;   Events = []
    ).

%% safer_route_(+Events0, +Target, -Events) is det.
%  规划器只保证「步数最少」，不关心路上有没有守夜人。等长路线里如果有一条
%  明显离守夜人更远，就让盗影走那一条 —— 它不该从守夜人鼻子底下穿过长廊。
%
%  做法上是「先按计划走，再纠正落点」：因为 turn_for/3 已经把动作写回真实状态了，
%  所以这里不重算计划，而是直接把盗影摆到更安全的邻室，并清掉计划缓存，
%  让下一回合重新求解（否则缓存里还排着「从原落点出发」的后续步，会立即失效）。
safer_route_(Events0, Target, Events) :-
    (   memberchk(enemy_action(move_thief(From, To)), Events0),
        game_state:adversary_at(warden, Warden),
        safer_neighbour_(From, To, Target, Warden, Better)
    ->  game_state:set_adversary_location(thief, Better),
        planner_bridge:plan_cache_clear,
        replace_move_(Events0, To, Better, Events)
    ;   Events = Events0
    ).

%% safer_neighbour_(+From, +To, +Target, +Warden, -Better) is semidet.
%  在 From 的邻居里找一间：到 Target 的步数与 To 相同，但离守夜人更远。
%  有多间满足时取「离守夜人最远」的那间。
safer_neighbour_(From, To, Target, Warden, Better) :-
    world:shortest(To, Target, DistTo),
    world:shortest(To, Warden, WardenTo),
    findall(WardenC-C,
            (   world:path(From, _, C),
                C \== To,
                catch(world:shortest(C, Target, DistC), _, fail),
                DistC =:= DistTo,
                catch(world:shortest(C, Warden, WardenC), _, fail),
                WardenC > WardenTo
            ),
            Candidates),
    Candidates \== [],
    sort(0, @>=, Candidates, [_-Better|_]).

%% replace_move_(+Events0, +OldTo, +NewTo, -Events) is det.
%  只替换第一条走到 OldTo 的移动，其余事件保持原顺序。
replace_move_([enemy_action(move_thief(A, OldTo))|Rest], OldTo, NewTo,
              [enemy_action(move_thief(A, NewTo))|Rest]) :-
    !.
replace_move_([Event|Rest0], OldTo, NewTo, [Event|Rest]) :-
    !,
    replace_move_(Rest0, OldTo, NewTo, Rest).
replace_move_([], _, _, []).

%% maybe_drop_echo_(+Events0, -Events) is det.
%  盗影夺走星核的那一刻，原地留下一团「星核残响」。玩家站在残响所在房间
%  直接 use core_echo 就能引动（它进不了背包），让盗影连晕两回合 ——
%  这是玩家把星核夺回来的唯一手段。
maybe_drop_echo_(Events0, Events) :-
    (   memberchk(enemy_action(take_core(Room)), Events0),
        \+ echo_dropped_
    ->  assertz(echo_dropped_),
        (   game_state:at(core_echo, _)
        ->  true
        ;   assertz(game_state:at(core_echo, Room))
        ),
        append(Events0, [enemy_action(core_echo_left(Room))], Events)
    ;   Events = Events0
    ).

% 不在库房或没持核时，清掉「已停过一回合」的标记
house_keeping :-
    (   thief_holds_core,
        game_state:adversary_at(thief, Room),
        world:vault_location(Vault),
        Room == Vault
    ->  true
    ;   retractall(deposit_ready_)
    ).

%% settling_deposit is semidet.
%  刚把星核背到库房：必须先停一回合，下一回合才允许入库。
settling_deposit :-
    \+ deposit_ready_,
    thief_holds_core,
    game_state:adversary_at(thief, Room),
    world:vault_location(Vault),
    Room == Vault.

%% thief_goal(-Goal) is det.
%  星核在地上或自己手上 → 入库；玩家拿着 → 跟住玩家（拿不回来，只是施压）。
thief_goal([core_secured]) :-
    (   thief_holds_core
    ;   game_state:at(star_core, _)
    ),
    !.
thief_goal([thief_at(Room)]) :-
    game_state:i_am_at(Room),
    !.
thief_goal([]).

thief_holds_core :-
    game_state:enemy_holding(thief, star_core).

%% thief_pending_plan(-Plan) is semidet.
%  只读：盗影缓存里还排着的计划（不含已经执行掉的步骤）。
%  给诊断用 —— /api/state 要回答「它下一步打算去哪」，但不能再跑一次规划器：
%  规划缓存是按 (版本, 目标哈希) 分键的，这里按盗影当前的目标去取。
thief_pending_plan(Plan) :-
    catch(npc_v2:thief_goal(Goal), _, fail),
    Goal \== [],
    catch(game_state:world_version(Version), _, fail),
    catch(planner_bridge:plan_goal_key(spec(x, x, [], [], Goal), Key), _, fail),
    planner_bridge:plan_cache_lookup(Version, Key, Plan).

% ---------------------------------------------------------------------------
% 守夜人
% ---------------------------------------------------------------------------

warden_turn(Events) :-
    (   game_state:game_status(running)
    ->  (   warden_acts_now
        ->  warden_goal(Goal),
            switch_goal(warden, Goal),
            fallback_target_(warden, Goal, Target),
            (   catch(adversary_state:turn_for(Goal, [fallback_target(Target)], Ev0),
                      _, Ev0 = [])
            ->  true
            ;   Ev0 = []
            ),
            quiet_when_idle(Ev0, PlanEvents),
            catch_check(CatchEvents),
            append(PlanEvents, CatchEvents, Events)
        ;   Events = [enemy_wait(warden_rest)]
        )
    ;   Events = []
    ).

%% warden_acts_now is semidet.
%  守夜人隔一回合行动 —— 奇数回合动，偶数回合歇。
%  歇的那一回合既不移动也不抓人，玩家可以趁它歇着穿过它身边。
%  它同时还对盗影夺核慢一回合反应（见 snapshot_round_start/0），
%  两者叠加的效果是：盗影夺核后，守夜人至少还要两个回合才会转向。
warden_acts_now :-
    game_state:turn(Turn),
    Turn mod 2 =:= 1.

%% fallback_target_(+Agent, +Goal, -Room) is det.
%  规划器不可用时的确定性回退：朝目标房间走。目标里没有房间时，
%  盗影回库房或去星核所在处，守夜人回闸门。
fallback_target_(thief, Goal, Room) :-
    (   goal_room_(Goal, R), R \== none
    ->  Room = R
    ;   thief_holds_core
    ->  world:vault_location(Room)
    ;   game_state:at(star_core, Room)
    ->  true
    ;   game_state:i_am_at(Room)
    ).
fallback_target_(warden, Goal, Room) :-
    (   goal_room_(Goal, R), R \== none
    ->  Room = R
    ;   world:exit_location(Room)
    ).

goal_room_([thief_at(Room)], Room) :- !.
goal_room_([warden_at(Room)], Room) :- !.
goal_room_(_, none).

%% warden_goal(-Goal) is det.
%  守夜人的行动分两种状态，切换条件只有一个：**星核有没有被拿起**。
%
%    星核还在原处（core_on_floor）
%        → 只做一件事：走回闸门驻守。无论它复活在哪、离闸门多远，
%          都一步步走过去，路上不顺路追人、不抄近道。
%          「驻守」是它的岗位，不是「谁近就打谁」。
%
%    星核已被盗影拿起（round_start_thief_room_）
%        → 解除驻守，转入追捕。注意判定读的是**本回合开始时**的快照，
%          所以盗影夺核的那一回合它还在回闸门的路上，下一回合才转向 ——
%          追的也是盗影「上一回合末」所在的房间，永远慢一步。
%
%    玩家自己拿起星核（player_holds_core）
%        → 立刻追玩家。玩家拿核是当着守夜人的面发生的，不需要迟钝；
%          没有被护符豁免时才追（护符生效后本局永久忽略玩家）。
%
%  抓完人（抓到盗影）之后再回闸门，回到驻守状态。
warden_goal([warden_at(Room)]) :-
    warden_returning_,
    world:exit_location(Room),
    !.
warden_goal([warden_at(Room)]) :-
    core_on_floor,
    warden_not_at_gate,
    world:exit_location(Room),
    !.
warden_goal([warden_at(Room)]) :-
    round_start_thief_room_(Room),
    !.
warden_goal([warden_at(Room)]) :-
    \+ ignores_player_,
    player_holds_core,
    game_state:i_am_at(Room),
    !.
warden_goal([warden_at(Room)]) :-
    world:exit_location(Room).

%% warden_not_at_gate is semidet.
%  已经站在闸门就不再往闸门排一步，省掉每回合一条没有信息量的
%  「已到达目标」提示。它仍然会抓人（catch_check 独立于计划）。
warden_not_at_gate :-
    game_state:adversary_at(warden, Here),
    world:exit_location(Exit),
    Here \== Exit.

%% core_on_floor is semidet.
%  星核还躺在某个房间里：既不在玩家背包，也不在盗影手上。
%  这是守夜人「继续驻守闸门」的唯一条件。
core_on_floor :-
    game_state:at(star_core, _),
    \+ thief_holds_core,
    \+ player_holds_core.

%% switch_goal(+Agent, +Goal) is det.
%  目标一变，上一段目标留下的计划就作废。缓存键只有 (version, goal)，
%  不清的话会命中另一条目标分支存下的旧计划，执行时必然非法。
switch_goal(Agent, Goal) :-
    (   last_goal_(Agent, Old)
    ->  (   Old == Goal
        ->  true
        ;   retractall(last_goal_(Agent, _)),
            assertz(last_goal_(Agent, Goal)),
            planner_bridge:plan_cache_clear
        )
    ;   assertz(last_goal_(Agent, Goal))
    ).

%% quiet_when_idle(+In, -Out) is det.
%  plan([]) 会报「已经站在目标位置」，但守夜人守在闸门、盗影贴着你的时候
%  每回合都刷一行没有信息量，这里直接吞掉。
quiet_when_idle(In, Out) :-
    exclude(==(enemy_wait(goal_reached)), In, Out).

player_holds_core :-
    game_state:inventory(Items),
    memberchk(star_core, Items).

%% catch_check(-Events) is det.
%  守夜人走到持有者所在房间即判定抓捕。玩家先手，所以只有玩家停在原地、
%  或自己走进守夜人房间时才会被抓住。
%  抓到人或抓到盗影之后都进入「回闸门」状态，闸门就在该房间算作已经回去，
%  状态随即清掉（否则它会为了「回」一趟原地空等一回合）。
catch_check(Events) :-
    game_state:game_status(running),
    game_state:adversary_at(warden, Room),
    (   \+ ignores_player_, player_holds_core, game_state:i_am_at(Room)
    ->  game_state:set_loss(captured),
        Events = [enemy_action(catch_player(Room))]
    ;   thief_holds_core, thief_at_room(Room)
    ->  kill_thief(Room),
        begin_return_(Room),
        Events = [enemy_action(kill_thief(Room))]
    ;   Events = []
    ).

begin_return_(Room) :-
    retractall(warden_returning_),
    world:exit_location(Exit),
    (   Room == Exit
    ->  true
    ;   assertz(warden_returning_)
    ).

%% kill_thief(+Room) is det.
%  盗影出局，星核掉在它倒下的房间；玩家可以再去捡。
kill_thief(Room) :-
    (   retract(game_state:enemy_holding(thief, star_core))
    ->  true
    ;   true
    ),
    retractall(deposit_ready_),
    retractall(thief_stun_turns_(_)),
    (   game_state:at(star_core, _)
    ->  true
    ;   assertz(game_state:at(star_core, Room))
    ),
    assertz(thief_dead_).

thief_at_room(Room) :-
    \+ thief_dead_,
    game_state:adversary_at(thief, Room).
