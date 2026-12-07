/*  content_en.pl -- 英文文案。与 content_zh（即 content.pl 里原有的事实）一一对应。
 *
 *  为什么单独一个文件：
 *    1. 中文是主语言，content.pl 里的事实保持原样不动，只加一层语言分派；
 *       英文全部收在这里，改英文时不必在中文堆里翻。
 *    2. 谓词一律以 `_en` 结尾，不与 content.pl 的同名谓词冲突；
 *       content.pl 的覆盖子句用 `content_en:xxx_en(...)` 显式限定调用。
 *    3. 本模块**不调用 content 模块**：房间名、道具名都用自己的 `_en` 版本，
 *       否则 lang=en 时又绕回 content 的覆盖层，容易写成环形依赖。
 *
 *  覆盖度的要求：每个谓词都必须带兜底子句（与中文侧同形）。
 *    因为 content.pl 的覆盖子句是 `pred(...) :- lang(en), !, content_en:...`，
 *    一旦这里失败，cut 已经生效、回不到中文子句 —— 整个谓词就失败了。
 *    所以宁可兜底输出原始 term，也不能缺子句。
 *
 *  文案风格：与中文一致 —— 冷、克制、少形容词；事件描述用现在时。
 */

:- module(content_en,
          [ game_title_en/1
          , game_subtitle_en/1
          , room_title_en/2
          , room_desc_en/2
          , map_title_en/2
          , item_title_en/2
          , item_desc_en/2
          , adversary_title_en/2
          , phase_title_en/2
          , gate_title_en/2
          , carrier_title_en/2
          , loss_title_en/2
          , direction_title_en/2
          , action_title_en/2
          , reject_text_en/2
          , player_event_text_en/2
          , enemy_event_text_en/2
          , command_en/4
          , command_group_en/2
          , rule_section_en/4
          ]).

% ---------------------------------------------------------------------------
% 标题
% ---------------------------------------------------------------------------

game_title_en('The Star-Candle Archive: A Midnight Theft').

game_subtitle_en('Take the star core from the observatory, open the evacuation gate, and get out.').

% ---------------------------------------------------------------------------
% 房间
% ---------------------------------------------------------------------------

room_title_en(vault,          'Vault').
room_title_en(archive,        'Archive').
room_title_en(atrium,         'Atrium').
room_title_en(observatory,    'Observatory').
room_title_en(entrance,       'Entrance').
room_title_en(gallery,        'Gallery').
room_title_en(gatehouse,      'Gatehouse').
room_title_en(gallery_north,  'Exhibition Hall').
room_title_en(gallery_south,  'Painting Studio').
room_title_en(R, 'Unknown Room') :- \+ room_title_en_known_(R).

room_title_en_known_(vault).
room_title_en_known_(archive).
room_title_en_known_(atrium).
room_title_en_known_(observatory).
room_title_en_known_(entrance).
room_title_en_known_(gallery).
room_title_en_known_(gatehouse).
room_title_en_known_(gallery_north).
room_title_en_known_(gallery_south).

room_desc_en(entrance,
    'A threshold in the moonlight. The porter''s lamp still burns, but the porter is gone.').
room_desc_en(atrium,
    'A cold rotunda of marble and dust, four corridors breathing outward.').
room_desc_en(archive,
    'Shelves climb into the dark. There is a gap in the third row — something was taken from it minutes ago.').
room_desc_en(vault,
    'Beneath the archive, the place the archive keeps from itself. The air tastes of ore, and it is very quiet.').
room_desc_en(observatory,
    'A cracked dome open to the night. The cradle is still warm, and still holds a shape.').
room_desc_en(gallery,
    'Portraits of every warden who came before, all of them facing the same eastern door.').
room_desc_en(gatehouse,
    'The eastern gate. Daylight behind it — if you can make it open.').
room_desc_en(gallery_north,
    'Glass cases run to the far end, their labels bleached white by moonlight, and every case is empty.').
room_desc_en(gallery_south,
    'Easels still stand, turpentine still in the air. The wall is chalked with tally marks, the last stroke pointing toward the gatehouse.').
room_desc_en(_, 'Nothing here worth describing.').

% ---------------------------------------------------------------------------
% 地图
% ---------------------------------------------------------------------------

map_title_en(t_grid,   'Twin Corridor').
map_title_en(t_stair,  'Stepped Corridor').
map_title_en(t_lshape, 'Bent Corridor').
map_title_en(t_ring,   'Loop').
map_title_en(t_tower,  'Tower').
map_title_en(t_cross,  'Crossroads').
map_title_en(t_zigzag, 'Zigzag').
map_title_en(t_v2,     'Full Grid').
map_title_en(t_v2b,    'Cloister').
map_title_en(t_v2c,    'I-Beam').
map_title_en(t_v2d,    'Ring Gallery').
map_title_en(t_v2e,    'Terrace').
map_title_en(t_v2f,    'Lightwell').
map_title_en(t_v2g,    'Wing').
map_title_en(t_v2h,    'T-Notch').
map_title_en(_,        'Unnamed Layout').

% ---------------------------------------------------------------------------
% 物品
% ---------------------------------------------------------------------------

item_title_en(brass_key,  'Key').
item_title_en(lamp_oil,   'Lamp Oil').
item_title_en(ward_charm, 'Ward Charm').
item_title_en(star_core,  'Star Core').
item_title_en(core_echo,  'Star-Core Echo').
item_title_en(I, 'Unknown Item') :- \+ item_title_en_known_(I).

item_title_en_known_(brass_key).
item_title_en_known_(lamp_oil).
item_title_en_known_(ward_charm).
item_title_en_known_(star_core).
item_title_en_known_(core_echo).

item_desc_en(brass_key,  'Cold, heavy, made for exactly one lock.').
item_desc_en(lamp_oil,   'Restores 4-6 lantern points. Consumed on use.').
item_desc_en(ward_charm, 'Burns the mark off your body. Consumed on use.').
item_desc_en(star_core,  'The reason you came. Once you lift it, you cannot set it down.').
item_desc_en(core_echo,  'The aftershock of a stolen core. Invoke it where it lies and the Thief is stunned for two rounds; it cannot be taken or carried.').
item_desc_en(_, '').

% ---------------------------------------------------------------------------
% 对手与状态标签
% ---------------------------------------------------------------------------

adversary_title_en(thief,  'Thief').
adversary_title_en(warden, 'Warden').

phase_title_en(race,    'Race - the core is unclaimed').
phase_title_en(recover, 'Recovery - they know you are carrying it').

gate_title_en(locked, 'Locked').
gate_title_en(open,   'Open').

carrier_title_en(unmarked, 'Unmarked').
carrier_title_en(marked,   'Marked - the Warden can find you').

loss_title_en(lantern_empty, 'The lantern went out, and the archive kept you').
loss_title_en(core_secured,  'The Thief put the star core back in the vault').
loss_title_en(captured,      'The Warden caught you').
loss_title_en(none,          '-').

direction_title_en(n, 'north').
direction_title_en(s, 'south').
direction_title_en(e, 'east').
direction_title_en(w, 'west').
% 兜底必须带 \+，否则对 n/s/e/w 也能成立（第二个参数直接回吐方向名），
% 调用方 forall/findall 时会得到「east」和「e」两个答案 —— 出口列表当场重影。
direction_title_en(D, D) :- \+ direction_title_en_known_(D).

direction_title_en_known_(n).
direction_title_en_known_(s).
direction_title_en_known_(e).
direction_title_en_known_(w).

% ---------------------------------------------------------------------------
% PDDL 动作名 -> 英文短标签
% ---------------------------------------------------------------------------

action_title_en(move_thief,     'Thief moves').
action_title_en(take_core,      'Seize core').
action_title_en(secure_core,    'Vault the core').
action_title_en(grapple_player, 'Grapple the carrier').
action_title_en(guard_gate,     'Guard the gate').
action_title_en(guard_core,     'Guard the loot').
action_title_en(kill_thief,     'Take down the Thief').
action_title_en(grapple,        'Grapple').
action_title_en(kill_carrier,   'Take down the carrier').
action_title_en(move_warden,    'Warden moves').
% 同 direction_title_en：兜底不加 \+ 会让已登记的动作名回溯出第二个答案
action_title_en(F, F) :- \+ action_title_en_known_(F).

action_title_en_known_(move_thief).
action_title_en_known_(take_core).
action_title_en_known_(secure_core).
action_title_en_known_(grapple_player).
action_title_en_known_(guard_gate).
action_title_en_known_(guard_core).
action_title_en_known_(kill_thief).
action_title_en_known_(grapple).
action_title_en_known_(kill_carrier).
action_title_en_known_(move_warden).

% ---------------------------------------------------------------------------
% 命令被拒绝
% ---------------------------------------------------------------------------

reject_text_en(game_not_running, 'The game is already over.').
reject_text_en(unknown_direction(D), Text) :-
    format(atom(Text), 'There is no direction "~w". Use n / s / e / w.', [D]).
reject_text_en(no_path(D), Text) :-
    direction_title_en(D, DirName),
    format(atom(Text), 'There is no way out to the ~w.', [DirName]).
reject_text_en(unknown_item(I), Text) :-
    format(atom(Text), 'There is no item called "~w".', [I]).
reject_text_en(item_not_here(I), Text) :-
    item_title_en(I, Name),
    format(atom(Text), 'There is no ~w here.', [Name]).
reject_text_en(capacity_exceeded(Current, Weight, Capacity), Text) :-
    format(atom(Text), 'Too heavy: carrying ~w, this one is ~w, the limit is ~w.',
           [Current, Weight, Capacity]).
reject_text_en(state_changed(I), Text) :-
    item_title_en(I, Name),
    format(atom(Text), 'The ~w just changed state. Try again.', [Name]).
reject_text_en(core_cannot_be_dropped, 'Once lifted, the star core cannot be set down.').
reject_text_en(echo_cannot_be_taken,
               'The echo scatters at a touch; use core_echo while you are standing here.').
reject_text_en(not_holding(I), Text) :-
    item_title_en(I, Name),
    format(atom(Text), 'You are not carrying the ~w.', [Name]).
reject_text_en(not_at_exit, 'You have to be at the gatehouse.').
reject_text_en(need_brass_key, 'You need the key.').
reject_text_en(gate_already_open, 'The gate is already open.').
reject_text_en(gate_not_open, 'The gate is still locked - unlock it first.').
reject_text_en(lantern_full, 'The lantern is already full.').
reject_text_en(lantern_empty, 'The lantern is out.').
reject_text_en(carrier_not_marked, 'You are carrying no mark.').
reject_text_en(not_usable(I), Text) :-
    item_title_en(I, Name),
    format(atom(Text), 'The ~w cannot be used that way.', [Name]).
reject_text_en(need_star_core, 'You do not have the star core yet.').
reject_text_en(unknown_action(C), Text) :-
    format(atom(Text), 'Unrecognised command "~w". Type instructions for the list.', [C]).
reject_text_en(Reason, Text) :-
    format(atom(Text), '~w', [Reason]).

% ---------------------------------------------------------------------------
% 玩家事件
% ---------------------------------------------------------------------------

player_event_text_en(moved(From, To), Text) :-
    room_title_en(From, A), room_title_en(To, B),
    format(atom(Text), 'You walk from ~w to ~w.', [A, B]).

player_event_text_en(took(Item), Text) :-
    item_title_en(Item, Name),
    format(atom(Text), 'You take the ~w.', [Name]).

player_event_text_en(dropped(Item), Text) :-
    item_title_en(Item, Name),
    format(atom(Text), 'You set down the ~w.', [Name]).

player_event_text_en(unlocked, 'The key turns, and the evacuation gate swings open.').

player_event_text_en(used_oil(Old, New), Text) :-
    format(atom(Text), 'The oil brings the lantern from ~w back to ~w.', [Old, New]).

player_event_text_en(used_charm, 'The charm burns away, and the mark on you is gone.').

player_event_text_en(used_echo,
                     '! The echo bursts in your palm; the Thief is stunned for two rounds.').

player_event_text_en(escaped, 'You step out of the archive with the star core.').

player_event_text_en(tangled(Command), Text) :-
    tangled_suffix_en(Command, Suffix),
    format(atom(Text), '! A shadow coils around your ankles - you do not move a single step this round~w.', [Suffix]).

player_event_text_en(waited, 'You hold your breath for a round.').

player_event_text_en(draft(Old, New), Text) :-
    format(atom(Text), '! A draught cuts through, and the lantern falls from ~w to ~w.', [Old, New]).

player_event_text_en(Event, Text) :-
    format(atom(Text), '~w', [Event]).

tangled_suffix_en(use(_),    ', and the item in your hand goes unused').
tangled_suffix_en(take(_),   ', and what you reached for stays where it is').
tangled_suffix_en(drop(_),   ', and nothing leaves your hands').
tangled_suffix_en(unlock,    ', and the door stays shut').
tangled_suffix_en(escape,    ', and the gate is further away than ever').
tangled_suffix_en(_, '').

% ---------------------------------------------------------------------------
% 对手事件
% ---------------------------------------------------------------------------

enemy_event_text_en(enemy_action(move_thief(From, To)), Text) :-
    room_title_en(From, A), room_title_en(To, B),
    format(atom(Text), 'The Thief slips from ~w to ~w.', [A, B]).

enemy_event_text_en(enemy_action(move_warden(From, To)), Text) :-
    room_title_en(From, A), room_title_en(To, B),
    format(atom(Text), 'The Warden walks from ~w to ~w.', [A, B]).

enemy_event_text_en(enemy_action(take_core(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The Thief seizes the star core in ~w before you get there.', [Where]).

enemy_event_text_en(enemy_action(secure_core(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The Thief locks the star core away in ~w.', [Where]).

enemy_event_text_en(enemy_action(kill_thief(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The Warden corners the Thief in ~w and pins it down; the star core falls where it stood.', [Where]).

enemy_event_text_en(enemy_action(core_echo_left(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The instant the core is torn away, a Star-Core Echo is left behind in ~w.', [Where]).

enemy_event_text_en(enemy_action(catch_player(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The Warden catches you in ~w.', [Where]).

enemy_event_text_en(enemy_action(kill_carrier(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), 'The Warden catches you in ~w.', [Where]).

enemy_event_text_en(enemy_action(grapple_player(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), '! While you stop in ~w, the Thief coils around you from behind - you lose your next round, and it needs two rounds to recover.', [Where]).

enemy_event_text_en(enemy_action(grapple(Place)), Text) :-
    room_title_en(Place, Where),
    format(atom(Text), '! While you stop in ~w, the Thief comes up and coils around you - you lose your next round (it needs two to recover), and it has marked you for the Warden.', [Where]).

enemy_event_text_en(invalid_action(Action), Text) :-
    action_text_en(Action, Label),
    format(atom(Text), 'The planned "~w" is no longer legal here; the old plan is void.', [Label]).

enemy_event_text_en(replan(Reason), Text) :-
    replan_text_en(Reason, Why),
    format(atom(Text), 'The opponent replans: ~w', [Why]).

enemy_event_text_en(fallback(Reason), Text) :-
    fallback_text_en(Reason, Why),
    format(atom(Text), 'The planner is unavailable, so the opponent falls back to deterministic behaviour: ~w', [Why]).

enemy_event_text_en(enemy_wait(Reason), Text) :-
    wait_text_en(Reason, Why),
    format(atom(Text), '~w', [Why]).

enemy_event_text_en(game_message(Message), Text) :-
    format(atom(Text), '~w', [Message]).

enemy_event_text_en(Event, Text) :-
    format(atom(Text), '~w', [Event]).

action_text_en(Action, Label) :-
    (   compound(Action),
        Action =.. [Functor|Args],
        action_title_en(Functor, Title)
    ->  atomic_list_concat(Args, ',', Joined),
        format(atom(Label), '~w(~w)', [Title, Joined])
    ;   format(atom(Label), '~w', [Action])
    ).

replan_text_en(player_took_core,
               'The player holds the star core, so the goal changes from "vault it first" to "seal the exit and capture".').
replan_text_en(world_changed, 'The world state changed.').
replan_text_en(plan_exhausted, 'The previous plan ran to its end.').
replan_text_en(plan_invalid, 'The previous plan is no longer valid.').
replan_text_en(no_plan_for_grapple,
               'The planner produced no grapple action, so it was resolved by the deterministic rules.').
replan_text_en(no_plan_for_captured,
               'The planner produced no capture action, so it was resolved by the deterministic rules.').
replan_text_en(Reason, Text) :-
    format(atom(Text), '~w.', [Reason]).

fallback_text_en(no_solution, 'The planner reports that this state has no solution.').
fallback_text_en(no_planner, 'Pyperplan is not installed on this machine, so the opponents cannot plan.').
fallback_text_en(planner_error(Reason), Text) :-
    planner_error_text_en(Reason, Text).
fallback_text_en(planner_error(Status, Message), Text) :-
    format(atom(Text), 'Planner error (~w): ~w.', [Status, Message]).
fallback_text_en(Reason, Text) :-
    format(atom(Text), '~w.', [Reason]).

planner_error_text_en(no_planner, 'Pyperplan is not installed on this machine, so the opponents cannot plan').
planner_error_text_en(Other, Text) :-
    format(atom(Text), 'Planner error: ~w', [Other]).

wait_text_en(no_legal_action, 'No legal action is available.').
wait_text_en(adversary_failed, 'The opponent turn failed.').
wait_text_en(adversary_runtime_error, 'The opponent turn hit a runtime error.').
wait_text_en(goal_reached, 'Already at the target; holding position.').
wait_text_en(settling_deposit,
             'The Thief pauses in the vault, about to put the core back on its shelf.').
wait_text_en(thief_stunned(echo, Remaining), Text) :-
    (   Remaining >= 2
    ->  Text = '! The Thief is stunned by the star-core echo; it cannot move for the next two rounds.'
    ;   Text = '! The Thief is still stunned by the echo; it cannot move this round.'
    ).
wait_text_en(thief_stunned(tangle, _Remaining),
             '! The Thief spent itself grappling you, and could not move this round.').
wait_text_en(thief_stunned(_Source, _Remaining),
             '! The Thief could not move this round.').
wait_text_en(warden_rest, 'The Warden rests this round - it only moves every other round.').
wait_text_en(warden_guarding, 'The Warden stays beside the star core - it is standing guard.').
wait_text_en(npc_runtime_error, 'The opponent turn hit a runtime error.').
wait_text_en(Reason, Text) :-
    format(atom(Text), '~w.', [Reason]).

% ---------------------------------------------------------------------------
% 命令表（语法不翻：命令本身就是英文）
% ---------------------------------------------------------------------------

command_en(move, 'n / s / e / w', 'Move one room north / south / east / west', yes).
command_en(move, 'go n',          'Same as above, long form',                    yes).

command_en(look, 'look',      'Describe the current room',                        no).
command_en(look, 'map',       'Draw the archive floor plan',                      no).
command_en(look, 'status',    'Show the full status panel',                       no).
command_en(look, 'inventory', 'Show your pack and carried weight',                no).
command_en(look, 'rules',     'Rules: your objective and how the opponents act',  no).

command_en(item, 'take ITEM',      'Pick up an item in this room',                    yes).
command_en(item, 'drop ITEM',      'Set an item down (the star core cannot be dropped)', yes).
command_en(item, 'use lamp_oil',   'Restore 4-6 lantern points (max 16)',            yes).
command_en(item, 'use ward_charm', 'Burn off the tracking mark',                     yes).
command_en(item, 'use core_echo',  'Invoke the echo here; the Thief is stunned for two rounds', yes).

command_en(goal, 'unlock', 'Open the gate with the key',                              yes).
command_en(goal, 'escape', 'Leave through the gate, holding the core, once it is open', yes).
command_en(goal, 'wait',   'Wait one round in place',                                 yes).

command_en(help, 'instructions / help', 'Show this command list', no).
command_en(help, 'quit / halt',         'Quit the game',          no).

command_group_en(move, 'Movement').
command_group_en(look, 'Inspect (costs no round)').
command_group_en(item, 'Items').
command_group_en(goal, 'Objective').
command_group_en(help, 'Other').

% ---------------------------------------------------------------------------
% 规则页
% ---------------------------------------------------------------------------

rule_section_en(player, 'You',
                'Carry the star core out through the gate.',
                [ 'Take the star core and the key, walk to the gatehouse, unlock, then escape.'
                , 'The moment you lift the star core, you become the one the Warden hunts.'
                , 'The lantern is your only lifeline: it burns 1 point per round, and at 0 you lose.'
                , stock('Sources',
                        'You start with 12 points, capped at 16. Three flasks of lamp oil lie on the map, each restoring 4-6.')
                , stock('Pack',
                        'Capacity 4: oil, charm and key weigh 1 each, the star core weighs 2 - with the core in hand you can carry only two more things.')
                , stock('Victory',
                        'Hold the core + gate already open + stand at the gatehouse, then type escape.')
                , stock('Defeat',
                        'Lantern at 0 / caught in the same room as the Warden / the Thief gets the core into the vault.')
                ]).

rule_section_en(thief, 'Thief',
                'Steal the core back to the vault; if it cannot, it settles for pinning you down.',
                [ 'It starts away from the core and heads straight for the observatory to take it.'
                , 'Once it has the core it carries it to the vault: it stops there for one round, and only enters on the next - once inside, you lose.'
                , switch('Hijacked',
                         'If you take the core first, it drops everything else and does one thing only: follow you.')
                , tangle('Trigger',
                         'It is present, it can move, you are holding the star core, and you stop in its room to do something (take, use, unlock, wait).')
                , tangle('Does not count',
                         'Running past it does not count - it grabs the you that stops.')
                , tangle('Resolution',
                         'Your next round is lost, but the round still passes - the lantern still burns, the Warden still acts. It is held up for two rounds as well.')
                , tangle('No limit',
                         'Every time you stop in its room to do something, it coils again - there is no limit.')
                , tangle('Grabbing the core',
                         'The round you lift the core does not count as "stopping", so grabbing it first never costs you this stun.')
                , echo('Origin',
                       'When it tears the core away, a Star-Core Echo is left where the core had been.')
                , echo('Use',
                       'Stand in that room and type use core_echo - no need to pick it up. The Thief is stunned for two rounds, and it cannot carry the echo away.')
                ]).

rule_section_en(warden, 'Warden',
                'One duty, all night: catch whoever is holding the star core.',
                [ 'It does not care who you are - whoever holds the star core is its quarry.'
                , pace('Every other round',
                       'Slow, but a powerful keeper: it moves only every other round (moves on odd rounds, rests on even ones), half the speed of everyone else.')
                , pace('Capture never rests',
                       'The capture check runs every round: even on the round it stands still, walking into its room gets you caught.')
                , stage('Core still on the floor',
                        'It returns to hold the gate. It does not chase on the way and does not take shortcuts.')
                , stage('Core taken by someone',
                        'It turns straight to the hunt. It reacts one round late to the Thief (it judges only on information from the start of the round), but not to you.')
                , resolution('Caught you',
                              'The game ends at once, and you lose.')
                , resolution('Caught the Thief',
                              'The star core drops where it stood and the Thief is out; it then guards the loot for three rounds before returning to the gate.')
                ]).

rule_section_en(items, 'Items',
                'Five things, each with its own moment.',
                [ 'Star Core (weight 2) - the treasure above all treasures, and the goal of this expedition. From the moment you lift it, the Warden sees only you; it is warm in the hand, like a star that refuses to go out.'
                , 'Key (weight 1) - opens the gate, and costs nothing beyond the round. The brass has been polished by countless hands, and it answers only to the last one to hold it.'
                , 'Lamp Oil (weight 1, three flasks) - restores 4-6 lantern points; at 16 you cannot drink more. The wick shivers, and the dark steps back half a pace.'
                , 'Ward Charm (weight 1) - permanent for the rest of the run: the Warden no longer counts you as a target (it still hunts the Thief). Worn at the chest, and even footsteps bend around you.'
                , 'Star-Core Echo (weight 0, cannot be picked up) - can only be invoked where it lies, stunning the Thief for two rounds. The echo the core leaves behind cuts deeper than the core itself.'
                ]).

rule_section_en(extra, 'Fine Print',
                'Every run reshuffles the map and the objects; only the broad shape stays.',
                [ layout('Rooms',
                         'Nine rooms: Entrance, Gallery, Observatory, Vault, Atrium, Exhibition Hall, Painting Studio, Archive, Gatehouse. The connections are reshuffled every run across six layout templates, so there is no fixed route to memorise.')
                , layout('Fixed and random',
                         'You always start at the Entrance and the star core is always in the Observatory; the key, the charm and the three flasks are placed at random each run.')
                , risk('Draught',
                         'Each round there is a 10% chance of a draught, which takes 1 extra lantern point on top of the normal burn - that round costs 2. It is announced one round in advance.')
                , opponent('Thief perception',
                           'The Thief can barely sense where the Warden is: it will only shift one room among equally short routes, and never takes a longer path to avoid it. So now and then it walks straight into the Warden with the core in its arms.')
                ]).

rule_section_en(notes, 'Tips',
                'Hints from the author.',
                [ 'Before you take the star core you are free; after it, every step closes the distance to the Warden.'
                , 'The Thief keeps pace with you, so it is usually right beside you at the gate - unlocking will almost certainly earn you one tangle. (Unless the Thief is already dead.)'
                , 'At the gate you need unlock then escape back to back, so keep 1 extra point of lantern in reserve.'
                , 'The echo holds the Thief for two rounds; it is the only way to make the Warden catch up with it. Time your use of the echo and you are one enemy lighter.'
                , 'Once the charm is spent the Warden stops hunting you for the rest of the run, but it is still there, and still hunts the Thief.'
                ]).
