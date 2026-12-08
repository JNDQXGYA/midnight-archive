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
 *              玩家先拿到星核之后改为「缠人」：跟住玩家，并在**玩家于它所在的
 *              房间里停下来做事**（拾取 / 使用道具 / 开锁 / 等待）的那一回合晃他
 *              一个回合（那一回合玩家动不了，但灯火照扣、对手照动）。
 *              仅仅从它身边跑过去不算 —— 它抓住的是「停下来的你」，见
 *              note_player_command/1。
 *              **这一手每局只有一次**：用掉之后它照样跟着你（挡住余下的残响、
 *              维持压迫感），却再也拖不住你的脚。原因见 maybe_grapple_/1 的注释。
 *      守夜人  全程只有一个差事：追捕「持有星核的人」，不区分身份。
 *              开局去闸门驻守；有人持核后转向追击（对盗影「刚夺核」那一回合
 *              迟钝一次，之后每回合按实时位置走最短路）。
 *              隔一回合行动（奇数回合走，偶数回合歇）—— **但抓捕判定每回合
 *              都做**：它站在你旁边歇着的那回合，你照样会被抓。
 *              与持核者同处一室 → 立即抓捕：
 *                  持核者是玩家 → 玩家判负（captured）
 *                  持核者是盗影 → 盗影出局，星核掉在原地，守夜人在原地
 *                                  **驻守 3 个回合**（看住赃物），之后回闸门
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
 *      - 抓捕判定：守夜人与持有者同室即判定（每回合判，不受隔回合影响）
 *      - 盗影出局后不再行动
 *      - 眩晕与残响：纯脚本层的计数标记，不进 PDDL
 */

:- module(npc_v2,
          [ enable/0
          , disable/0
          , enabled/0
          , reset_npc/0
          , npc_round/1
          , note_player_command/1
          , charm_used/0
          , ignores_player/0
          , thief_dead/0
          , stun_thief/0
          , thief_stunned/0
          , thief_stun_source/1
          , player_stunned/0
          , warden_guarding/0
          , grapple_effect/0
          , grappled_once/0
          , kill_thief_by_warden/0
          , thief_pending_plan/1
          , all_npc_facts/1
          , clear_npc_state/0
          , restore_npc_state/1
          ]).

:- use_module(library(lists)).
:- use_module(game_state).
:- use_module(world).
:- use_module(adversary_state).
:- use_module(planner_bridge).

:- dynamic enabled_/0.
:- dynamic thief_dead_/0.
% 眩晕剩余回合数（不是布尔）。残响与缠身都要求「连停两回合」，所以能记 2。
:- dynamic thief_stun_turns_/1.
% 这两回合是被什么弄得动不了的：echo（星核残响）| tangle（缠住你之后虚弱）。
% 界面文案必须按来源分开说 —— 对玩家这是两件完全不同的事，
% 一句「被残响震住」用在缠身的情况下就是错的。
:- dynamic thief_stun_source_/1.
:- dynamic echo_dropped_/0.
% 盗影这一局是否已经缠过人。缠人这一手一局只有一次，
% 快照据此决定输出 carrier_free 还是 carrier_free_used。
:- dynamic grappled_once_/0.
:- dynamic deposit_ready_/0.
:- dynamic ignores_player_/0.
:- dynamic last_goal_/2.
% 守夜人夺回星核后就地驻守到哪个回合（用「截止回合」而不是递减计数器：
% 它和隔回合行动、结算顺序都不耦合，玩家接下来三个回合都落在窗口内）
:- dynamic guard_until_/1.
% 玩家被盗影缠住的剩余回合数。1 表示这一回合动不了。
:- dynamic player_stun_turns_/1.
% 玩家这一回合有没有**停在盗影所在的房间里做事**；有就记下那间房。
% 只在「命令刚生效、对手还没动」的那一刻写入（见 note_player_command/1），
% 因为盗影随后会自己走一步 —— 等回合末再看同室不同室，就成了巧合而不是选择。
:- dynamic stay_with_thief_/1.
% 本回合开始时，盗影是否已经持核。
% 守夜人只用它做一件事：盗影「刚夺走星核」的那一回合还没反应过来（回闸门），
% 下一回合起才开始追。**追的位置永远是盗影此刻所在的房间**，不是上一回合的
% 旧位置 —— 早先存的是快照房间，结果守夜人总是朝着盗影刚离开的格子走，
% 看起来像在绕远路（见 v2_warden_chases_the_core_not_its_old_room 测试）。
:- dynamic thief_held_at_round_start_/0.

% ---------------------------------------------------------------------------
% 开关与每局重置
% ---------------------------------------------------------------------------

enable  :- retractall(enabled_), assertz(enabled_).
disable :- retractall(enabled_).
enabled :- enabled_.

reset_npc :-
    retractall(thief_dead_),
    retractall(thief_stun_turns_(_)),
    retractall(thief_stun_source_(_)),
    retractall(echo_dropped_),
    retractall(grappled_once_),
    retractall(deposit_ready_),
    retractall(ignores_player_),
    retractall(guard_until_(_)),
    retractall(player_stun_turns_(_)),
    retractall(stay_with_thief_(_)),
    retractall(thief_held_at_round_start_),
    retractall(last_goal_(_, _)).

thief_dead :- thief_dead_.
thief_stunned :- thief_stun_turns_(N), N > 0.
player_stunned :- player_stun_turns_(N), N > 0.
ignores_player :- ignores_player_.

%% warden_guarding is semidet.
%  守夜人正在星核掉落处驻守。用截止回合判断，不依赖任何递减计数，
%  所以它在隔回合休息的回合里照样算「在守」。
warden_guarding :-
    guard_until_(Until),
    game_state:turn(T),
    T =< Until.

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
    assertz(thief_stun_turns_(2)),
    set_thief_stun_source_(echo).

%% thief_stun_source(-Source) is semidet.
%  当前这两回合的定身来源：echo | tangle。没有定身时失败。
thief_stun_source(Source) :-
    thief_stun_turns_(N), N > 0,
    thief_stun_source_(Source).

set_thief_stun_source_(Source) :-
    retractall(thief_stun_source_(_)),
    assertz(thief_stun_source_(Source)).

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
    round_bookkeeping_(SocialEvents),
    append(ThiefEvents, WardenEvents, E0),
    append(E0, SocialEvents, Events).

%% snapshot_round_start is det.
%  记下「本回合开始时盗影是否已经持核」。
%  守夜人只对**刚刚发生的夺核**迟钝一回合（那一回合它还按原计划走），
%  从下一回合起就按盗影的**实时位置**重新规划 —— 每回合重新求一次最短路，
%  所以它不会朝着盗影刚离开的房间走。
snapshot_round_start :-
    retractall(thief_held_at_round_start_),
    (   thief_holds_core
    ->  assertz(thief_held_at_round_start_)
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
        % 事件里同时带上来源与**本回合消费前**的剩余回合数。
        % 界面据此区分「刚被震住，共两回合」和「第二回合，快醒了」：
        % Remaining >= 2 是前者，=:= 1 是后者。
        % 带数值而不是让文案层反查内部状态，是为了不把 content 耦合到本模块。
        (   thief_stun_source_(Src) -> true ; Src = tangle ),
        Events = [enemy_wait(thief_stunned(Src, Remaining))]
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
                % 这里原来写的是 catch(..., _, Ev0 = [])：异常被吞成
                % "这回合不动"，界面上看起来和设计好的"按兵不动"一模一样，
                % 日志里一个字都没有。改成把异常打出来，至少留一条线索。
                (   catch(adversary_state:turn_for(
                              Goal, [agent(thief), fallback_target(Target)], Ev0),
                          Err,
                          ( report_npc_error_(thief, Err), Ev0 = [] ))
                ->  true
                ;   Ev0 = []
                ),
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
%  星核在地上或自己手上 → 入库；玩家拿着 → 缠住他（grapple_player）。
%
%  缠人走 PDDL 动作 grapple_player：目标本身就是这个动作，规划器给出
%  「走过去 + grapple」的计划，执行层校验前置（同室 / 持核 / 本局还没缠过）。
%  carrier_free 被删掉后，这一手整局就不会再被规划出来。
%
%  **守夜人在场时不缠**：同室击杀是守夜人的活，盗影只在守夜人不在时才贴身。
%  两个对手的目标因此互斥，不会出现「同一回合既被缠又被抓」的叠压。
thief_goal([grapple_player(Room)]) :-
    player_holds_core,
    game_state:carrier_status(unmarked),
    game_state:i_am_at(Room),
    \+ warden_present_with_player,
    % 「玩家这一回合停在它房间做事」是回合内事实，PDDL 前置表达不了，
    % 由 note_player_command/1 记录的 stay_with_thief_/1 提供。
    % 少了这一条，玩家捡起星核的那一回合就会被缠 —— 而规则明确规定
    % 「拾取星核的那一回合不算」，先手抢核不该平白挨一次定身。
    stay_with_thief_(Room),
    !.
thief_goal([core_secured]) :-
    (   thief_holds_core
    ;   game_state:at(star_core, _)
    ),
    !.
thief_goal([thief_at(Room)]) :-
    game_state:i_am_at(Room),
    !.
thief_goal([]).

%% warden_present_with_player is semidet.
%  守夜人此刻与玩家同室。盗影据此让位：击杀归守夜人，缠人只在它不在时。
warden_present_with_player :-
    game_state:adversary_at(warden, Room),
    game_state:i_am_at(Room).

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
    ->  % 抓人判定跑两次：先判「玩家自己走进来 / 被缠住时本来就在同一间」，
        % 再判「守夜人这一步刚好踏进来」。
        %
        % 隔回合只限制**移动**，不限制抓捕 —— 否则它站在你旁边歇着的那一回合，
        % 你可以当它不存在，直接穿过去。判定必须每回合都做。
        catch_check(ArriveEvents),
        (   game_state:game_status(running)
        ->  warden_step_(StepEvents),
            catch_check(AfterEvents)
        ;   StepEvents = [],
            AfterEvents = []
        ),
        append(ArriveEvents, StepEvents, E0),
        append(E0, AfterEvents, Events)
    ;   Events = []
    ).

%% warden_step_(-Events) is det.
%  守夜人这一回合「走不走」。三条分支按优先级：
%      驻守中   → 不动。它刚夺回星核，正看着赃物，走了就等于把核送给你。
%      奇数回合 → 按目标走一步
%      偶数回合 → 歇
warden_step_(Events) :-
    (   warden_guarding
    ->  Events = [enemy_wait(warden_guarding)]
    ;   warden_acts_now
    ->  warden_goal(Goal),
        switch_goal(warden, Goal),
        fallback_target_(warden, Goal, Target),
        (   catch(adversary_state:turn_for(Goal, [agent(warden), fallback_target(Target)], Ev0),
                  Err,
                  ( report_npc_error_(warden, Err), Ev0 = [] ))
        ->  true
        ;   Ev0 = []
        ),
        quiet_when_idle(Ev0, Events)
    ;   Events = [enemy_wait(warden_rest)]
    ).

%% report_npc_error_(+Agent,+Error) is det.
%  对手这一回合的求解抛了异常 —— 打一条 warning 到 stderr 再照常降级。
%  不改成抛出去是因为"对手不动"本身是合法结果，不该中断玩家这一回合；
%  但也绝不能像以前那样完全静默：排查 `unknown predicate` 这类问题时，
%  唯一的线索就是这一行。
report_npc_error_(Agent, Error) :-
    catch(print_message(warning, format('npc(~w) turn failed: ~q', [Agent, Error])),
          _, true).

%% warden_acts_now is semidet.
%  守夜人隔一回合行动 —— 奇数回合动，偶数回合歇。
%  歇的那一回合既不移动也不抓人，玩家可以趁它歇着穿过它身边。
%  它同时还对盗影「刚刚夺核」那一回合迟钝（见 snapshot_round_start/0），
%  两者叠加的效果是：盗影夺核后，它至少还要两个回合才真正追上来 ——
%  但一旦开始追，每回合都按盗影的实时位置走最短路。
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
goal_room_([grapple_player(Room)], Room) :- !.
goal_room_([kill_carrier(Room)], Room) :- !.
goal_room_([kill_thief(Room)], Room) :- !.
goal_room_(_, none).

%% warden_goal(-Goal) is det.
%  守夜人只有一个差事：站到「持有星核的人」所在的那间房。不区分是玩家还是
%  盗影 —— 变化的是 Room 的来源，不是规则本身。分支按优先级：
%
%    星核还躺在某个房间（core_on_floor，开局或盗影被抓后掉落）
%        → 回闸门驻守。这是它的岗位，不是「谁近就打谁」；掉落时的看管由
%          warden_guard_until_ 那三个回合单独负责（见 warden_step_/1）。
%
%    盗影持有星核，且它在上回合就已经拿着（thief_held_at_round_start_）
%        → 追盗影**此刻**所在的房间。每回合重新规划，走的始终是最短路。
%          只对「刚刚夺核」那一回合迟钝：那一回合它还在按原计划走，
%          下一回合起就按实时位置追。早先这里存的是回合开始的快照房间，
%          结果它总是朝盗影刚离开的格子走，看起来像绕远路。
%
%    玩家持有星核（player_holds_core）
%        → 立刻追玩家。玩家拿核是当着守夜人的面发生的，不需要迟钝；
%          被护符豁免时（本局永久）才不追。
%
%  抓到盗影之后不在这里处理：驻守由 warden_guarding/0 单独拦一道（见 warden_step_/1），
%  驻守结束后星核在地上、人不在闸门，第 1 条自然把它送回闸门。
warden_goal([kill_carrier(Room)]) :-
    \+ ignores_player_,
    player_holds_core,
    game_state:i_am_at(Room),
    !.
warden_goal([kill_thief(Room)]) :-
    thief_holds_core,
    game_state:adversary_at(thief, Room),
    !.
% 驻守闸门：目标是「站到闸门」，不是动作名 guard_gate。
% guard_gate 没有效果（原地不动就是它的全部含义），拿它当目标会让规划器
% 永远找不到解 —— 目标必须是一个能被动作效果制造出来的事实。
% 「到闸门」由 move_warden 制造；到达之后每回合不再移动，就是驻守。
warden_goal([warden_at(Room)]) :-
    core_on_floor,
    warden_not_at_gate,
    world:exit_location(Room),
    !.
% 击杀盗影后就地驻守：同样不能用 guard_core 当目标，用「留在原地」表达 ——
% 它已经在赃物旁边，目标就是当前房间，规划器给出空计划，脚本层的
% guard_until_ 计数器负责这三回合不动。
warden_goal([warden_at(Room)]) :-
    thief_dead_,
    core_on_floor,
    game_state:adversary_at(warden, Room),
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
%  守夜人与「持有星核的人」同处一室即判定，**不需要等回合，也不区分身份**。
%  玩家先手，所以只有玩家停在原地、或自己走进守夜人房间时才会被抓住。
%  隔回合限制的是移动，不是这条判定：它歇着的那一回合照样抓人。
%
%  抓到盗影之后守夜人不回闸门，而是在原地驻守三个回合 —— 星核就掉在那儿，
%  它是在看住赃物。玩家想拿，就得走进它的房间，那正是被抓的距离。
catch_check(Events) :-
    game_state:game_status(running),
    game_state:adversary_at(warden, Room),
    (   \+ ignores_player_, player_holds_core, game_state:i_am_at(Room)
    ->  game_state:set_loss(captured),
        Events = [enemy_action(catch_player(Room))]
    ;   thief_holds_core, thief_at_room(Room)
    ->  kill_thief(Room),
        start_guarding_,
        Events = [enemy_action(kill_thief(Room))]
    ;   Events = []
    ).

%% start_guarding_ is det.
%  夺回星核后就地驻守到 T+3：玩家接下来的三个回合都在窗口内，第四回合才
%  能靠近那颗核。用它换掉「直接回闸门」，是为了不让「等守夜人替我把盗影
%  清掉」变成白捡 —— 你得在原地陪着烧三个回合的灯火。
start_guarding_ :-
    game_state:turn(T),
    Until is T + 3,
    retractall(guard_until_(_)),
    assertz(guard_until_(Until)).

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

% ---------------------------------------------------------------------------
% 盗影缠人：玩家在它所在的房间里停下来做事 → 晃玩家一个回合
% ---------------------------------------------------------------------------

%% note_player_command(+Command) is det.
%  玩家层在「命令已经生效、对手还没动」的那一刻调一次，把这一回合玩家做了
%  什么告诉盗影层。它只记录一件事实：玩家是否**停在盗影所在的房间里做事**。
%
%  为什么必须在这一刻判定，而不是等回合末：
%  盗影随后会自己走一步，等 round_bookkeeping_ 再比位置，它可能已经离开了，
%  也可能刚从隔壁走进来 —— 那样「同室」就是个和玩家行为无关的巧合。
%  玩家「停下来」这件事只发生在命令生效的那一瞬间，所以也只有那一刻能测准。
%
%  算「停下来」的只有不改变所在房间的命令：
%      take(_) / use(_) / unlock / wait
%  go / escape 不算 —— 从盗影身边跑过去，它抓不住你。
%
%  **例外：拾取星核的那一回合不算。** 拿起星核是这一局里最关键的一步，
%  它本身已经要付一回合灯火；再叠一次定身会让「先手抢核」这个正确打法
%  直接变成吃亏。所以要排除掉「本回合刚把 star_core 收进背包」的情况。
%
%  另外两条否决：盗影已经被残响震住（它自顾不暇），玩家手上没有星核（它不追你）。
note_player_command(Command) :-
    retractall(stay_with_thief_(_)),
    (   stationary_command_(Command),
        \+ just_took_core_(Command),
        \+ thief_dead_,
        \+ thief_stunned,
        player_holds_core,
        thief_at_room(Room),
        game_state:i_am_at(Room)
    ->  assertz(stay_with_thief_(Room))
    ;   true
    ).

%% just_took_core_(+Command) is semidet.
%  本回合的命令是不是「把星核拿起来」。
%  不必去比对背包前后的差异：命令本身就是最可靠的信号 ——
%  玩家这一回合只有一条命令，take(star_core) 就是拿起星核的那一步。
just_took_core_(take(star_core)).

stationary_command_(take(_)).
stationary_command_(use(_)).
stationary_command_(unlock).
stationary_command_(wait).

%% round_bookkeeping_(-Events) is det.
%  每回合末尾结算一次「盗影贴人」。
%
%  规则：
%      玩家在盗影所在的房间里做了不移动的事 → 记下那间房（见 note_player_command/1）
%      回合末仍有这个记录               → 玩家下一回合被缠住
%                                        （整局只允许发生一次，见 maybe_grapple_/1）
%
%  眩晕那一回合不结算：把残留的记录清掉，只负责把眩晕计数减一。否则眩晕期间
%  玩家动不了、位置不变，会被立刻判成「又待了一回合」，锁死在原地。
round_bookkeeping_(Events) :-
    (   player_stunned
    ->  retractall(stay_with_thief_(_)),
        consume_player_stun_,
        Events = []
    ;   maybe_grapple_(Events)
    ).

%% maybe_grapple_(-Events) is det.
%  玩家这一回合是否「停在盗影房间里做了事」？是就缠住他一次。
%
%  **不再限制次数**：只要条件满足就能反复缠。早先限制成「每局一次」，
%  是因为盗影与玩家同速、一旦贴上就永远同室，反复触发会把玩家锁死在
%  闸门口。现在同速问题由另外两条规则化解：
%    - 拾取星核的那一回合不计入（见 note_player_command/1），
%      开局抢核不会平白挨一次定身；
%    - 缠住期间玩家不动，因此不会在眩晕中再次被判「停下来」。
%  于是「反复被缠」变成一种持续压力，而不是一次性的意外。
%
% 眩晕时长 1 回合：被盗影缠住之后，你丢一次行动。
%
% 关键是**盗影也会被拖住两个回合**（见下面的 tangle 结算）：
% 它贴住你的代价是自己的速度也降下来，否则同速追击下它会永远贴着你，
% 玩家连一次「拉开门」的空隙都没有。
maybe_grapple_(Events) :-
    (   stay_with_thief_(Room)
    ->  retractall(stay_with_thief_(_)),
        (   game_state:game_status(running),
            % 已经晕着就不再叠（否则每次结算都重置，会无限延长）
            \+ player_stunned
        ->  assertz(player_stun_turns_(1)),
            tangle_thief_(2),
            Events = [enemy_action(grapple_player(Room))]
        ;   Events = []
        )
    ;   Events = []
    ).

%% grapple_effect is det.
%  PDDL 动作 grapple_player 真正落地时调用（由 adversary_state:add_atom_/1 接）。
%  与脚本层 maybe_grapple_/1 走同一套计数：玩家定身 1 回合、盗影虚弱 2 回合。
%  两条触发路径共用这里，避免「规划器触发一次、脚本层又触发一次」把定身叠成两回合。
grapple_effect :-
    assertz(grappled_once_),
    (   \+ player_stunned
    ->  assertz(player_stun_turns_(1))
    ;   true
    ),
    tangle_thief_(2).

%% grappled_once is semidet.
%  本局盗影是否已经缠过人。快照据此决定是否还输出 carrier_free。
grappled_once :-
    grappled_once_.

%% kill_thief_by_warden is det.
%  PDDL 动作 kill_thief 落地时调用：盗影出局、星核掉在它倒下的房间，
%  守夜人就地驻守三个回合。房间从当前状态读，不需要调用方传参。
kill_thief_by_warden :-
    game_state:adversary_at(thief, Room),
    kill_thief(Room),
    start_guarding_.

%% tangle_thief_(+Turns) is det.
%  与「星核残响」共用同一个计数器：两者都是「盗影接下来几回合不动」，
%  取较长的那一个（残响本来就要求玩家付出一次道具，不该被缠人冲短）。
tangle_thief_(Turns) :-
    (   thief_stun_turns_(Old), Old >= Turns
    ->  % 已经有更长的定身（例如玩家先用了残响）。保留原有的来源 ——
        % 残响是玩家主动付了道具换来的，不该被缠身改写成「虚弱」。
        true
    ;   retractall(thief_stun_turns_(_)),
        assertz(thief_stun_turns_(Turns)),
        set_thief_stun_source_(tangle)
    ).

consume_player_stun_ :-
    (   retract(player_stun_turns_(N))
    ->  Left is N - 1,
        (   Left > 0
        ->  assertz(player_stun_turns_(Left))
        ;   true
        )
    ;   true
    ).


% ---------------------------------------------------------------------------
% 快照支持（给 history.pl 用）
%  回退必须连对手层的私有状态一起还原，否则界面倒了、对手还记着上一回合。
% ---------------------------------------------------------------------------

%% all_npc_facts(-Facts) is det.
all_npc_facts(Facts) :-
    findall(F, npc_fact_(F), Facts).

npc_fact_(thief_dead)          :- thief_dead_.
npc_fact_(thief_stun(N))       :- thief_stun_turns_(N).
npc_fact_(thief_stun_src(S))   :- thief_stun_source_(S).
npc_fact_(echo_dropped)        :- echo_dropped_.
npc_fact_(deposit_ready)       :- deposit_ready_.
npc_fact_(ignores_player)      :- ignores_player_.
npc_fact_(last_goal(A, G))     :- last_goal_(A, G).
npc_fact_(guard_until(T))      :- guard_until_(T).
npc_fact_(player_stun(N))      :- player_stun_turns_(N).
npc_fact_(stay_with_thief(R))  :- stay_with_thief_(R).
npc_fact_(thief_held_at_start) :- thief_held_at_round_start_.

%% clear_npc_state is det.
clear_npc_state :-
    retractall(thief_dead_),
    retractall(thief_stun_turns_(_)),
    retractall(thief_stun_source_(_)),
    retractall(echo_dropped_),
    retractall(grappled_once_),
    retractall(deposit_ready_),
    retractall(ignores_player_),
    retractall(last_goal_(_, _)),
    retractall(guard_until_(_)),
    retractall(player_stun_turns_(_)),
    retractall(stay_with_thief_(_)),
    retractall(thief_held_at_round_start_).

%% restore_npc_state(+Facts) is det.
restore_npc_state(Facts) :-
    clear_npc_state,
    forall(member(F, Facts), assert_npc_fact_(F)).

assert_npc_fact_(thief_dead)          :- assertz(thief_dead_).
assert_npc_fact_(thief_stun(N))       :- assertz(thief_stun_turns_(N)).
assert_npc_fact_(thief_stun_src(S))   :- assertz(thief_stun_source_(S)).
assert_npc_fact_(echo_dropped)        :- assertz(echo_dropped_).
assert_npc_fact_(deposit_ready)       :- assertz(deposit_ready_).
assert_npc_fact_(ignores_player)      :- assertz(ignores_player_).
assert_npc_fact_(last_goal(A, G))     :- assertz(last_goal_(A, G)).
assert_npc_fact_(guard_until(T))      :- assertz(guard_until_(T)).
assert_npc_fact_(player_stun(N))      :- assertz(player_stun_turns_(N)).
assert_npc_fact_(stay_with_thief(R))  :- assertz(stay_with_thief_(R)).
assert_npc_fact_(thief_held_at_start) :- assertz(thief_held_at_round_start_).
