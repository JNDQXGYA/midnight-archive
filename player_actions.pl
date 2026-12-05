/*  player_actions.pl -- 玩家动作、回合消耗与终局判定。负责人：甲。
 *
 *  分工边界：本文件只改变真实知识库，不负责交互式输入。
 *  每个成功的消耗动作遵循同一顺序：
 *      修改玩家状态 -> 扣回合/灯火及随机穿堂风 -> 逃脱判定
 *      -> 检查灯火失败 -> 调用丙的真实对手回合 -> 检查星核入库/玩家被捕。
 *  逃脱排在灯火失败之前：踏出闸门的那一刻对局已经结束，最后一点灯火
 *  是付得起的门票，不能反过来判定玩家烧死在门口。
 *  被影子缠住的那一回合（npc_v2:player_stunned）命令被吞掉，但回合照常
 *  结算：扣灯火、抽穿堂风、跑对手回合 —— 只有「不消耗回合的拒绝」才会锁死玩家。
 *  非法命令不消耗回合；escape 成功后不再给对手额外行动。
 */

:- module(player_actions,
          [ perform/2
          , perform/3
          , draft_incoming/0
          , reset_draft/0
          , all_draft_facts/1
          , clear_draft_state/0
          , restore_draft_state/1
          ]).

:- use_module(library(lists)).
:- use_module(library(option)).
:- use_module(library(random), [random/1, random_between/3]).
:- use_module(world).
:- use_module(game_state).
:- use_module(adversary_state).
:- use_module(npc_v2).

% 下一回合会不会吹穿堂风。提前一回合决定，好让玩家看见预告 ——
% 见 draft_event_/2 的说明。
:- dynamic draft_pending_/0.

%% perform(+Command,-Outcome) is det.
%  Outcome = rejected(Reason) | completed(PlayerEvents,EnemyEvents)。
perform(Command, Outcome) :-
    perform(Command, [], Outcome).

%% perform(+Command,+Options,-Outcome) is det.
%  Options 中 draft(random|true|false) 用于确定性测试；正常游戏使用 random。
perform(Command, Options, Outcome) :-
    (   game_status(running)
    ->  perform_running_(Command, Options, Outcome)
    ;   Outcome = rejected(game_not_running)
    ).

perform_running_(Command, Options, Outcome) :-
    (   npc_v2:enabled,
        npc_v2:player_stunned
    ->  tangled_round_(Command, Options, Outcome)
    ;   action_round_(Command, Options, Outcome)
    ).

%% tangled_round_(+Command, +Options, -Outcome) is det.
%  被影子缠住的一回合：命令被吞掉，但**回合照常过去** —— 扣灯火、抽穿堂风、
%  照样跑对手回合。这里必须完整走一遍结算，不能只 reject：被拒的命令不消耗
%  回合，照那样写玩家会被永久卡住。
%
%  这一回合连 escape 也做不了（人都动不了，够不着门），所以没有逃脱分支。
tangled_round_(Command, Options, Outcome) :-
    spend_turn,
    draft_event_(Options, DraftEvents),
    PlayerEvents = [tangled(Command)|DraftEvents],
    lantern_energy(Energy),
    (   Energy =:= 0
    ->  set_loss(lantern_empty),
        Outcome = completed(PlayerEvents, [])
    ;   safe_adversary_turn_(EnemyEvents),
        check_adversary_loss_,
        Outcome = completed(PlayerEvents, EnemyEvents)
    ).

action_round_(Command, Options, Outcome) :-
    catch(apply_command_(Command, Events0),
          action_rejected(Reason),
          Failure = reason(Reason)),
    (   nonvar(Failure)
    ->  Failure = reason(Reason),
        Outcome = rejected(Reason)
    ;   spend_turn,
        draft_event_(Options, DraftEvents),
        append(Events0, DraftEvents, PlayerEvents),
        lantern_energy(Energy),
        (   Command == escape
        ->  % 逃脱优先于灯火判定。apply_command_/2 已经保证 escape 只在
            % 灯火 > 0 时成立，所以这里唯一要处理的情形是「带着最后 1 点
            % 灯火冲门」：扣完变 0，但人已经出去了，判胜而不是判烧死。
            set_won,
            Outcome = completed(PlayerEvents, [])
        ;   Energy =:= 0
        ->  set_loss(lantern_empty),
            Outcome = completed(PlayerEvents, [])
        ;   note_player_command_(Command),
            safe_adversary_turn_(EnemyEvents),
            check_adversary_loss_,
            Outcome = completed(PlayerEvents, EnemyEvents)
        )
    ).

%% note_player_command_(+Command) is det.
%  把「这一回合玩家做了什么」告诉盗影层，**必须在对手行动之前**报：
%  盗影随后会自己走一步，等回合末再比位置就测不出玩家是不是停下来过。
%  只在命令真正生效之后调用 —— 被拒的命令不消耗回合，也不该被算作停留。
note_player_command_(Command) :-
    (   npc_v2:enabled
    ->  npc_v2:note_player_command(Command)
    ;   true
    ).

% ---------------------------------------------------------------------------
% 玩家命令：所有失败都显式说明原因，不留下部分状态变化
% ---------------------------------------------------------------------------

apply_command_(go(Direction), [moved(From, To)]) :-
    !,
    (   memberchk(Direction, [n, s, e, w])
    ->  true
    ;   reject_(unknown_direction(Direction))
    ),
    i_am_at(From),
    (   path(From, Direction, To)
    ->  set_player_location(To)
    ;   reject_(no_path(Direction))
    ).

%% 星核残响是「立等可用」的地面奇物，不进背包：一碰就散，只能当场引动。
apply_command_(take(core_echo), _) :-
    !,
    reject_(echo_cannot_be_taken).
apply_command_(take(Item), [took(Item)]) :-
    !,
    (   item_weight(Item, _)
    ->  true
    ;   reject_(unknown_item(Item))
    ),
    i_am_at(Room),
    (   at(Item, Room)
    ->  true
    ;   reject_(item_not_here(Item))
    ),
    (   can_carry(Item)
    ->  true
    ;   inventory_weight(Current),
        item_weight(Item, Weight),
        inventory_capacity(Capacity),
        reject_(capacity_exceeded(Current, Weight, Capacity))
    ),
    (   take_item(Item)
    ->  true
    ;   reject_(state_changed(Item))
    ).

apply_command_(drop(Item), [dropped(Item)]) :-
    !,
    (   Item == star_core
    ->  reject_(core_cannot_be_dropped)
    ;   inventory(Items),
        memberchk(Item, Items)
    ->  true
    ;   reject_(not_holding(Item))
    ),
    (   drop_item(Item)
    ->  true
    ;   reject_(state_changed(Item))
    ).

apply_command_(unlock, [unlocked]) :-
    !,
    exit_location(Exit),
    i_am_at(Room),
    (   Room == Exit
    ->  true
    ;   reject_(not_at_exit)
    ),
    inventory(Items),
    (   memberchk(brass_key, Items)
    ->  true
    ;   reject_(need_brass_key)
    ),
    gate_state(Gate),
    (   Gate == open
    ->  reject_(gate_already_open)
    ;   set_gate_state(open)
    ).

apply_command_(use(brass_key), Events) :-
    !,
    apply_command_(unlock, Events).
apply_command_(use(lamp_oil), [used_oil(Old, New)]) :-
    !,
    require_holding_(lamp_oil),
    lantern_energy(Old),
    lantern_capacity(Capacity),
    (   Old < Capacity
    ->  true
    ;   reject_(lantern_full)
    ),
    consume_item(lamp_oil),
    % 每瓶灯油回 4-6 点（随机）：固定回 4 点时上限 16 永远填不满，
    % 摇到 6 才有机会顶格，让「什么时候喝」这件事有一点赌的成分。
    oil_gain_(Gain),
    New is min(Capacity, Old + Gain),
    set_lantern_energy(New).
apply_command_(use(ward_charm), [used_charm]) :-
    !,
    require_holding_(ward_charm),
    % v1 需要先被标记才有意义；v2 没有标记，护符直接让守夜人不再把玩家当目标。
    (   npc_v2:enabled
    ->  true
    ;   carrier_status(Status),
        (   Status == marked
        ->  true
        ;   reject_(carrier_not_marked)
        )
    ),
    consume_item(ward_charm),
    (   npc_v2:enabled
    ->  npc_v2:charm_used
    ;   set_carrier_status(unmarked)
    ).
apply_command_(use(core_echo), [used_echo]) :-
    !,
    i_am_at(Room),
    (   at(core_echo, Room)
    ->  % 站在残响旁边就能直接引动，不必先 take 进背包。
        % 它是一次性的：引动后原地不再留下任何东西。
        retract(at(core_echo, Room)),
        bump_world_version
    ;   inventory(Items),
        memberchk(core_echo, Items)
    ->  consume_item(core_echo)
    ;   reject_(item_not_here(core_echo))
    ),
    % 残响只对盗影生效：让它连晕两个回合，给守夜人贴上来的时间。
    npc_v2:stun_thief.
apply_command_(use(Item), _) :-
    !,
    reject_(not_usable(Item)).

apply_command_(escape, [escaped]) :-
    !,
    exit_location(Exit),
    i_am_at(Room),
    (   Room == Exit -> true ; reject_(not_at_exit) ),
    inventory(Items),
    (   memberchk(star_core, Items) -> true ; reject_(need_star_core) ),
    (   gate_state(open) -> true ; reject_(gate_not_open) ),
    (   lantern_energy(Energy), Energy > 0
    ->  true
    ;   reject_(lantern_empty)
    ).

apply_command_(wait, [waited]) :-
    !.
apply_command_(Command, _) :-
    reject_(unknown_action(Command)).

require_holding_(Item) :-
    inventory(Items),
    (   memberchk(Item, Items)
    ->  true
    ;   reject_(not_holding(Item))
    ).

%% oil_gain_(-Gain) is det.
%  一瓶灯油的回复量，4 到 6 点等概率。
oil_gain_(Gain) :-
    random_between(4, 6, Gain).

reject_(Reason) :-
    throw(action_rejected(Reason)).

% ---------------------------------------------------------------------------
% 回合、随机事件与对手
% ---------------------------------------------------------------------------

%% draft_probability(-P) is det.
%  每回合触发穿堂风的概率。抽成具名事实，调难度时只改这一处。
%  0.10 约为原先 0.20 的一半：平均十回合才被风抽走 1 点灯火，
%  灯火因此更多用来限制「走远路」，而不是惩罚运气。
draft_probability(0.10).

%% draft_event_(+Options, -Events) is det.
%  穿堂风：**提前一回合**决定，下一回合才真的吹。
%
%  为什么不能当场掷骰：玩家需要看到「下一回合有穿堂风」这条预告，
%  否则它只是一个看不见的运气惩罚 —— 而这游戏里每一格灯火都要算计。
%  改成预判之后，玩家可以据此决定「这回合要不要多停一步」。
%
%  实现上只有一处状态：draft_pending_/0。本回合没有待吹的风时掷一次骰，
%  中了就记下；下回合消费它并在同一回合重新掷下一次。这样「有风」和
%  「没风」严格交替地按概率出现，且永远是提前一回合告知。
%
%  Options 仍保留 draft(true/false) 用于测试确定化：
%      draft(false)  彻底关闭（不掷骰、不预告）
%      draft(true)   每一步都吹（用于验证结算顺序）
%      draft(random) 按 draft_probability/1 掷骰（默认）
draft_event_(Options, Events) :-
    option(draft(Mode), Options, random),
    (   Mode == false
    ->  Events = []
    ;   Mode == true
    ->  add_draft_(Events)
    ;   Mode == random
    ->  consume_pending_draft_(Events),
        schedule_next_draft_
    ;   throw(error(domain_error(draft_mode, Mode), perform/3))
    ).

%% consume_pending_draft_(-Events) is det.
%  上一回合预告过的风，这一回合结算。
consume_pending_draft_(Events) :-
    (   draft_pending_
    ->  retractall(draft_pending_),
        add_draft_(Events)
    ;   Events = []
    ).

%% schedule_next_draft_ is det.
%  决定下一回合吹不吹。掷骰只在这里发生，所以预告永远比实际早一回合。
schedule_next_draft_ :-
    random(R),
    draft_probability(P),
    (   R < P
    ->  assertz(draft_pending_)
    ;   true
    ).

%% draft_incoming is semidet.
%  下一回合有穿堂风 —— 界面据此提示玩家。
draft_incoming :-
    draft_pending_.

%% reset_draft is det.
%  每局重开时清掉待吹的风。不这么做的话，上一局攒下的 pending 会带进新局。
reset_draft :-
    retractall(draft_pending_).

add_draft_([draft(Old, New)]) :-
    lantern_energy(Old),
    New is max(0, Old - 1),
    set_lantern_energy(New).

% v2：两个对手各自执行（各自一条计划，各走一步）；v1：旧的联合计划。
safe_adversary_turn_(Events) :-
    (   npc_v2:enabled
    ->  catch(npc_v2:npc_round(Events), Error0,
              ( print_message(error, Error0),
                Events = [enemy_wait(npc_runtime_error)] ))
    ;   catch(adversary_state:adversary_turn(Events), Error, true)
    ->  (   nonvar(Error)
        ->  print_message(error, Error),
            Events = [enemy_wait(adversary_runtime_error)]
        ;   true
        )
    ;   Events = [enemy_wait(adversary_failed)]
    ).

check_adversary_loss_ :-
    (   core_secured
    ->  set_loss(core_secured)
    ;   captured
    ->  set_loss(captured)
    ;   true
    ).


%% all_draft_facts(-Facts) is det.
all_draft_facts(Facts) :-
    ( draft_pending_ -> Facts = [draft_pending] ; Facts = [] ).

%% clear_draft_state is det.
clear_draft_state :-
    retractall(draft_pending_).

%% restore_draft_state(+Facts) is det.
restore_draft_state(Facts) :-
    clear_draft_state,
    forall(member(F, Facts),
           ( F == draft_pending -> assertz(draft_pending_) ; true )).
