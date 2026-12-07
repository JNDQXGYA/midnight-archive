/*  content.pl -- 剧情、房间与物品文本。负责人：丁。
 *
 *  分工边界：本文件只提供「给人看的文字」，不定义任何游戏状态、地图结构或规则。
 *      房间集合与连接关系  -> world.pl        （甲）
 *      物品重量与初始位置  -> world.pl        （甲）
 *      动态状态与规则      -> game_state.pl   （甲）
 *      玩家动作            -> player_actions.pl（甲）
 *
 *  因此本文件不出现 room/1、path/3、item_weight/2 这类结构谓词，
 *  以免与甲的模块重复定义。所有谓词均以 content 模块导出，
 *  ui.pl 通过 use_module(content) 使用。
 *
 *  另一项职责：把技术术语翻译成叙事语言。
 *  对手动作名（move_thief、grapple_player……）来自乙的 PDDL 领域，
 *  玩家看到的不应是 move_thief(vault,archive)，而是「盗影从库房潜行到档案室」。
 */

:- module(content,
          [ game_title/1
          , game_subtitle/1
          , room_title/2
          , room_desc/2
          , map_title/2
          , item_title/2
          , item_desc/2
          , adversary_title/2
          , phase_title/2
          , gate_title/2
          , carrier_title/2
          , loss_title/2
          , reject_text/2
          , direction_title/2
          , action_title/2
          , player_event_text/2
          , enemy_event_text/2
          , command/4
          , command_group/2
          , rule_section/4
          , lang/1
          , set_lang/1
          ]).

:- use_module(content_en).

% ---------------------------------------------------------------------------
% 语言
%
%   默认中文，英文文案全在 content_en.pl。每个「给人看的」谓词前面都有一行
%   英文覆盖子句，形如
%
%       room_title(R, T) :- lang(en), !, content_en:room_title_en(R, T).
%
%   靠的是子句顺序：lang(en) 成立就 cut 掉中文子句；不成立时 cut 不生效，
%   自然落回下面原有的中文事实/规则 —— 中文那一大段一行都没改。
%
%   用 cut 而不是 if-then-else：中文侧很多谓词有十几条并列子句，套一层 if
%   会把整段缩进一格，反而更难读。
%
%   英文侧必须写全兜底子句：这里的 cut 一旦生效，就回不到中文子句了，
%   英文谓词失败等于整个谓词失败（见 content_en.pl 的说明）。
% ---------------------------------------------------------------------------

:- dynamic lang_/1.

% 默认英文：网页给的是国际化的演示，一进来就是英文版；点右上角切中文。
% 中文侧的事实一行都没改，只是默认走哪个分支变了。
lang_(en).

lang(L) :- lang_(L).

set_lang(L) :-
    (   ( L == zh ; L == en )
    ->  retractall(lang_(_)),
        assertz(lang_(L))
    ;   throw(error(domain_error(ui_language, L), set_lang/1))
    ).


% ---------------------------------------------------------------------------
% 标题与开场
% ---------------------------------------------------------------------------

game_title(P1) :- lang(en), !, content_en:game_title_en(P1).

game_title('星烛档案馆：午夜失窃').

game_subtitle(P1) :- lang(en), !, content_en:game_subtitle_en(P1).

game_subtitle('取回天文台的星核，打开撤离闸门并逃出去。').

% ---------------------------------------------------------------------------
% 房间（7 个，与 world:room/1 一一对应）
% ---------------------------------------------------------------------------

room_title(P1, P2) :- lang(en), !, content_en:room_title_en(P1, P2).

room_title(vault,       '库房').
room_title(archive,     '档案室').
room_title(atrium,      '大厅').
room_title(observatory, '天文室').
room_title(entrance,    '入口').
room_title(gallery,     '长廊').
room_title(gatehouse,   '闸门').
% v2 新增的两间（原「北长廊 / 南长廊」，现为展览馆与画室）
room_title(gallery_north, '展览馆').
room_title(gallery_south, '画室').

room_desc(P1, P2) :- lang(en), !, content_en:room_desc_en(P1, P2).

room_desc(entrance,
    '月光下的门槛。门房的灯还亮着，人却不在。').
room_desc(atrium,
    '大理石与尘土的冷圆厅，四条走廊向外呼吸。').
room_desc(archive,
    '书架爬进黑暗。第三排有一道空，刚被取走什么。').
room_desc(vault,
    '档案室之下，档案馆对自己保密的地方。空气里有矿石味，很静。').
room_desc(observatory,
    '裂开的穹顶敞向夜空。托架还留着余温，和一个形状。').
room_desc(gallery,
    '历任看守的画像，全都朝着同一扇东门。').
room_desc(gatehouse,
    '东侧的闸门。门后有日光——如果你能让它开。').
room_desc(gallery_north,
    '玻璃展柜一路排到尽头，标签被月光晒得发白，柜里却空了。').
room_desc(gallery_south,
    '画架还支着，松节油的气味没散。墙上用粉笔写满了正字，最后一笔朝着闸门那边。').

% ---------------------------------------------------------------------------
% 地图（按「门是怎么开的」命名；终端横幅与网页状态栏显示这个名字）
%   v1 七套模板沿用旧图，名字只是方便人认；
%   v2 六张九房间图是 reset_game(v2_random) 会抽到的那几张：
%   全格网 / 回廊是九宫格；阶梯 / 天井 / 翼廊 / 凸字是不规则轮廓。
% ---------------------------------------------------------------------------

map_title(P1, P2) :- lang(en), !, content_en:map_title_en(P1, P2).

map_title(t_grid,    '双排通廊').
map_title(t_stair,   '阶梯廊').
map_title(t_lshape,  '折角廊').
map_title(t_ring,    '回环').
map_title(t_tower,   '塔楼').
map_title(t_cross,   '十字廊').
map_title(t_zigzag,  '锯齿廊').
map_title(t_v2,      '全格网').
map_title(t_v2b,     '回廊').
map_title(t_v2c,     '工字').
map_title(t_v2d,     '环廊').
map_title(t_v2e,     '阶梯').
map_title(t_v2f,     '天井').
map_title(t_v2g,     '翼廊').
map_title(t_v2h,     '凸字').
map_title(Template,  '未命名布局') :- \+ maps_known_(Template).

maps_known_(t_grid).
maps_known_(t_stair).
maps_known_(t_lshape).
maps_known_(t_ring).
maps_known_(t_tower).
maps_known_(t_cross).
maps_known_(t_zigzag).
maps_known_(t_v2).
maps_known_(t_v2b).
maps_known_(t_v2c).
maps_known_(t_v2d).
maps_known_(t_v2e).
maps_known_(t_v2f).
maps_known_(t_v2g).
maps_known_(t_v2h).

% ---------------------------------------------------------------------------
% 物品（v1 四件 + v2 的星核残响）
% ---------------------------------------------------------------------------

item_title(P1, P2) :- lang(en), !, content_en:item_title_en(P1, P2).

item_title(brass_key,  '钥匙').
item_title(lamp_oil,   '灯油').
item_title(ward_charm, '护符').
item_title(star_core,  '星核').
item_title(core_echo,  '星核残响').

item_desc(P1, P2) :- lang(en), !, content_en:item_desc_en(P1, P2).

item_desc(brass_key,  '冰凉，沉重，只配一把锁。').
item_desc(lamp_oil,   '恢复 4-6 点灯火。使用后消耗。').
item_desc(ward_charm, '烧掉落在你身上的印记。使用后消耗。').
item_desc(star_core,  '你来的理由。一旦拿起，就放不下。').
item_desc(core_echo,  '星核被夺走时留下的余震。就着它当场引动，盗影会连晕两个回合；它拿不走，也带不走。').

% ---------------------------------------------------------------------------
% 对手
% ---------------------------------------------------------------------------

adversary_title(P1, P2) :- lang(en), !, content_en:adversary_title_en(P1, P2).

adversary_title(thief,  '盗影').
adversary_title(warden, '守夜人').

% ---------------------------------------------------------------------------
% 状态标签
% ---------------------------------------------------------------------------

phase_title(P1, P2) :- lang(en), !, content_en:phase_title_en(P1, P2).

phase_title(race,    '争夺 · 星核还无人认领').
phase_title(recover, '追索 · 他们知道你带着它').

gate_title(P1, P2) :- lang(en), !, content_en:gate_title_en(P1, P2).

gate_title(locked, '上锁').
gate_title(open,   '已打开').

carrier_title(P1, P2) :- lang(en), !, content_en:carrier_title_en(P1, P2).

carrier_title(unmarked, '未标记').
carrier_title(marked,   '已被标记 · 守夜人能找到你').

loss_title(P1, P2) :- lang(en), !, content_en:loss_title_en(P1, P2).

loss_title(lantern_empty, '灯火熄灭，档案馆留下了你').
loss_title(core_secured,  '星核被盗影送回了库房').
loss_title(captured,      '守夜人抓住了你').
loss_title(none,          '—').

% ---------------------------------------------------------------------------
% 动作被拒绝的原因 -> 中文
%   原因项来自 player_actions.pl 的 reject_/1（见该文件 apply_command_/2）。
%   非法命令不消耗回合，所以这套文案要写得让人一看就知道该怎么改。
% ---------------------------------------------------------------------------

reject_text(P1, P2) :- lang(en), !, content_en:reject_text_en(P1, P2).

reject_text(game_not_running, '游戏已经结束了').
reject_text(unknown_direction(D), Text) :-
    format(atom(Text), '没有「~w」这个方向，可用 n / s / e / w', [D]).
reject_text(no_path(D), Text) :-
    direction_title(D, DirName),
    format(atom(Text), '~w边没有路', [DirName]).
reject_text(unknown_item(I), Text) :-
    format(atom(Text), '没有「~w」这件物品', [I]).
reject_text(item_not_here(I), Text) :-
    item_title(I, Name),
    format(atom(Text), '这里没有~w', [Name]).
reject_text(capacity_exceeded(Current, Weight, Capacity), Text) :-
    format(atom(Text), '背不动：已带 ~w，这件 ~w，上限 ~w', [Current, Weight, Capacity]).
reject_text(state_changed(I), Text) :-
    item_title(I, Name),
    format(atom(Text), '~w的状态刚刚变了，请重试', [Name]).
reject_text(core_cannot_be_dropped, '星核一旦拿起就放不下').
reject_text(echo_cannot_be_taken, '残响一碰就散，拿不走：站在它旁边直接 use core_echo').
reject_text(not_holding(I), Text) :-
    item_title(I, Name),
    format(atom(Text), '你身上没有~w', [Name]).
reject_text(not_at_exit, '你必须站在闸门处').
reject_text(need_brass_key, '你需要钥匙').
reject_text(gate_already_open, '闸门已经开了').
reject_text(lantern_full, '灯火已经满了').
reject_text(carrier_not_marked, '你身上没有标记').
reject_text(not_usable(I), Text) :-
    item_title(I, Name),
    format(atom(Text), '~w不能这样使用', [Name]).
reject_text(need_star_core, '你还没有拿到星核').
reject_text(gate_not_open, '闸门还锁着，先用 unlock 打开').
reject_text(lantern_empty, '灯火已尽').
reject_text(unknown_action(C), Text) :-
    format(atom(Text), '无法识别「~w」，输入 instructions 查看命令', [C]).
reject_text(Reason, Text) :-
    format(atom(Text), '~w', [Reason]).

direction_title(P1, P2) :- lang(en), !, content_en:direction_title_en(P1, P2).

direction_title(n, '北').
direction_title(s, '南').
direction_title(e, '东').
direction_title(w, '西').

% ---------------------------------------------------------------------------
% 规则页（网页右上角「查看规则」/ 终端 rules 命令共用这一份数据）
%
%  这里只放**文字**，不放规则判定 —— 真正的规则在 npc_v2 / player_actions /
%  world 里。所以改玩法时必须顺手回来对一遍这张表，否则界面会开始说假话。
%  （启动横幅文案早就这么漂过一次，见 web_server:start_web/1 的说明。）
%
%  rule_section(+Who, -标题, -一句话定位, -条目列表)
%      条目是 Atom 或 Compound/2：Compound(标题, 正文) 会渲染成两段，
%      单独一个 Atom 则渲染成一条要点。
% ---------------------------------------------------------------------------

rule_section(P1, P2, P3, P4) :- lang(en), !, content_en:rule_section_en(P1, P2, P3, P4).

rule_section(player, '你',
             '带着星核从闸门逃出去。',
             [ '取到「星核」与「钥匙」，走到闸门 unlock，再 escape。'
             , '拿起星核那一刻，守夜人的追捕对象就变成了你本人。'
             , '灯火是唯一的生命线：每回合消耗 1 点，到 0 就判负。'
             , 储备(来源,
                    '初始 12 点，上限 16。地图上有三瓶灯油，每瓶随机回复 4-6 点。')
             , 储备(背包,
                    '容量 4：灯油、护符、钥匙各占 1，星核占 2 —— 拿着星核时只能再带两样。')
             , 储备(胜利,
                    '持星核 + 闸门已开 + 站在闸门，输入 escape。')
             , 储备(失败,
                    '灯火耗尽 / 与守夜人同处一室被抓 / 盗影把星核送进库房。')
             ]).
rule_section(thief, '盗影',
             '偷核回库；拿不到就改行缠住你。',
             [ '一开始它和星核各在一处，直奔天文室去抢那颗星核。'
             , '抢到之后送去库房：到了先进库房停一回合，下一回合才真正入库 —— 入库即你判负。'
             , 若玩家先拿到星核(改行,
                    '它立刻放下本职工作，改成只做一件事：跟着你。')
             , 缠人(触发,
                    '它在场、它能动、你手上拿着星核，而且你在它所在的房间里停下来做事（拾取、使用道具、开锁、等待）。')
             , 缠人(不算,
                    '从它身边跑过去不算 —— 它抓的是停下来的你。')
             , 缠人(结算,
                    '下一个回合你动不了，但回合照常过去 —— 灯火照扣、守夜人照样行动。它自己也会被拖住两个回合。')
             , 缠人(不限次数,
                    '只要你在它所在的房间里停下来做事，它就会再缠一次 —— 没有次数上限。')
             , 缠人(抢核例外,
                    '把星核拿起来的那一回合不算「停下来」，先手抢核不会挨这一次定身。')
             , 残响(产生,
                    '星核被它夺走时，原地留下一件「星核残响」。')
             , 残响(使用,
                    '站在残响的房间里直接 use core_echo，不必先拾取。盗影连晕两个回合，且它拿不走这件东西。')
             ]).

rule_section(warden, '守夜人',
             '全程只有一个差事：抓住拿着星核的人。',
             [ '不区分身份 —— 谁拿着星核，它就追谁。'
             , 节奏(隔一回合,
                    '行动缓慢，却是能力强大的看守者：隔一个回合才移动一次（奇数回合走、偶数回合歇），速度只有其他人的一半。')
             , 节奏(抓捕不歇,
                    '判定每回合都做：它站在那儿歇着的那一回合，你走进它的房间照样被抓。')
             , 阶段(星核还在地上,
                    '回到闸门驻守。路上不顺路追人、不抄近道。')
             , 阶段(有人拿了星核,
                    '立刻转向追捕。对盗影的反应慢一个回合（它只用回合开始时的信息判断），对你则不迟钝。')
             , 结算(抓到玩家,
                    '对局立刻结束，你被判负。')
             , 结算(抓到盗影,
                    '星核掉在原地、盗影出局，它则守在赃物旁三个回合看住星核，之后回闸门。')
             ]).

rule_section(items, '道具一览',
             '五样东西，各有各的时机。',
             [ '星核（重 2）—— 至高无上的宝物，本次行动的目标。拿起它的那一刻起，守夜人眼里就只有你；它握在手里发烫，像一颗不肯熄的星。'
             , '钥匙（重 1）—— 开闸门用的，不占回合之外的额外代价。钥匙被无数只手磨得发亮，只认最后握住它的那一个。'
             , '灯油（重 1，三瓶）—— 使用后随机回复 4-6 点灯火，满 16 就喝不下。灯芯一抖，黑夜便退开半步。'
             , '护符（重 1）—— 使用后本局永久生效：守夜人不再把你当目标（仍会追盗影）。贴在胸口，连脚步声都会从你身边绕开。'
             , '星核残响（重 0，不可拾取）—— 只能就地引动，让盗影连晕两个回合。星核留下的回声，比星核本身更刺人。'
             ]).

rule_section(extra, '额外细节说明',
             '每局的地图与物件都重新洗牌，只有大格局不变。',
             [ 分布(房间,
                    '九间房间：入口、长廊、天文室、库房、大厅、展览馆、画室、档案室、闸门。房间之间的连接每局重排，共六种布局模板，所以你记不住一条固定路线。')
             , 分布(固定与随机,
                    '玩家永远从入口出发，星核永远在天文室；钥匙、护符和三瓶灯油的位置每局重新随机。')
             , 风险(穿堂风,
                    '每回合有 10% 的概率起一阵穿堂风，在正常消耗之外再扣 1 点灯火 —— 那一回合要付 2 点。它会提前一回合在界面上预警。')
             , 对手(盗影的感知,
                    '盗影几乎感知不到守夜人的位置：它只肯在步数相同的备选路线里挪一步躲开，绝不为绕路多走一回合。所以它有时会抱着星核，和守夜人正好撞个满怀。')
             ]).

rule_section(notes, 'Tips',
             '作者给玩家的提示。',
             [ '拿星核之前你是自由的；拿了之后，每一步都在缩短与守夜人的距离。'
             , '盗影和你同速，所以到闸门时它多半就在旁边 —— 开锁那一刻几乎必然被缠一次。（除非盗影已死亡）'
             , '在闸门口要连续完成 unlock 和 escape 两个动作，记得多留 1 回合灯火。'
             , '残响能让盗影停两回合，这是让守夜人趁机贴上来的唯一手段。把握好使用残响的时机，能让你少一个敌人。'
             , '护符用掉之后守夜人本局都不再追你，但它仍在场、仍会追盗影。'
             ]).

% ---------------------------------------------------------------------------
% PDDL 动作名 -> 中文（供事件描述与报告引用）
% ---------------------------------------------------------------------------

action_title(P1, P2) :- lang(en), !, content_en:action_title_en(P1, P2).

action_title(move_thief,       '盗影移动').
action_title(move_warden,      '守夜人移动').
action_title(take_core,        '夺取星核').
action_title(secure_core,      '星核入库').
action_title(grapple_player,   '缠住携带者').
action_title(guard_gate,       '驻守闸门').
action_title(guard_core,       '驻守赃物').
action_title(kill_thief,       '击杀盗影').
action_title(grapple,          '贴身缠住').
action_title(kill_carrier,     '击杀携带者').

% ---------------------------------------------------------------------------
% 玩家事件 -> 叙事文本
%   事件项来自 player_actions:perform/3 的 completed(PlayerEvents, _)。
% ---------------------------------------------------------------------------

player_event_text(P1, P2) :- lang(en), !, content_en:player_event_text_en(P1, P2).

player_event_text(moved(From, To), Text) :-
    room_title(From, A), room_title(To, B),
    format(atom(Text), '你从~w走到~w。', [A, B]).

player_event_text(took(Item), Text) :-
    item_title(Item, Name),
    format(atom(Text), '你取得~w。', [Name]).

player_event_text(dropped(Item), Text) :-
    item_title(Item, Name),
    format(atom(Text), '你放下了~w。', [Name]).

player_event_text(unlocked, '钥匙转动，撤离闸门开了。').

player_event_text(used_oil(Old, New), Text) :-
    format(atom(Text), '灯油让灯火从 ~w 回到 ~w。', [Old, New]).

player_event_text(used_charm, '护符烧尽，身上的印记消失了。').

player_event_text(used_echo, '◤ 残响在你掌心炸开，盗影被震得连停两个回合。').

player_event_text(escaped, '你带着星核跨出档案馆。').

% 被缠住是一整回合失去行动：不能移动，也**不能使用道具**（灯油、护符、残响都不行）。
% 文案必须把这层说清楚 —— 只说「没能挪动」会让玩家以为还能吃药，
% 实测时很容易误判成「道具能用」。
player_event_text(tangled(Command), Text) :-
    tangled_suffix_(Command, Suffix),
    format(atom(Text), '◤ 影子缠住了你的脚踝，这一回合你一步也没能挪动~w。', [Suffix]).



player_event_text(waited, '你屏息等了一回合。').

player_event_text(draft(Old, New), Text) :-
    format(atom(Text), '穿堂风骤然吹过，灯火从 ~w 降到 ~w。', [Old, New]).

player_event_text(Event, Text) :-
    format(atom(Text), '~w', [Event]).

tangled_suffix_(use(_), '，手上的道具也没能用上').
tangled_suffix_(take(_), '，想拿的东西也没能拿到').
tangled_suffix_(drop(_), '，想放下的东西也没能放下').
tangled_suffix_(unlock, '，门也没能打开').
tangled_suffix_(escape, '，更够不着那扇门').
tangled_suffix_(_, '').

% ---------------------------------------------------------------------------
% 对手事件 -> 叙事文本
%
%   六个事件项由丙的 adversary_execution.pl 输出（见 INTERFACE.md 第 4 节）。
%   enemy_action/1 内部是乙的 PDDL 动作，参数是房间名，这里逐个翻译。
% ---------------------------------------------------------------------------

enemy_event_text(P1, P2) :- lang(en), !, content_en:enemy_event_text_en(P1, P2).

enemy_event_text(enemy_action(move_thief(From, To)), Text) :-
    room_title(From, A), room_title(To, B),
    format(atom(Text), '盗影从~w潜行到~w。', [A, B]).

enemy_event_text(enemy_action(move_warden(From, To)), Text) :-
    room_title(From, A), room_title(To, B),
    format(atom(Text), '守夜人从~w走到~w。', [A, B]).

enemy_event_text(enemy_action(take_core(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '盗影在~w抢先夺走了星核。', [Where]).

enemy_event_text(enemy_action(secure_core(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '盗影把星核锁进了~w。', [Where]).

enemy_event_text(enemy_action(kill_thief(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '守夜人在~w堵住盗影，把它按倒在地；星核脱手落在原地。', [Where]).

enemy_event_text(enemy_action(core_echo_left(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '星核被夺走的瞬间，~w里留下了一团「星核残响」。', [Where]).

enemy_event_text(enemy_action(catch_player(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '守夜人在~w抓住了你。', [Where]).

% PDDL 动作 kill_carrier：守夜人与持核的玩家同室，直接收网。
% 与 catch_player 是同一件事的两种说法 —— 前者来自规划器的计划，
% 后者来自脚本层的回合前判定，措辞保持一致。
enemy_event_text(enemy_action(kill_carrier(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '守夜人在~w抓住了你。', [Where]).

enemy_event_text(enemy_action(grapple_player(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '◤ 你停在~w的工夫，盗影从背后缠住了你 —— 你下一回合动不了，它自己也要缓两个回合。', [Where]).

enemy_event_text(enemy_action(grapple_player(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '◤ 你停在~w的工夫，盗影贴上来缠住了你 —— 你下一回合动不了，它自己也要缓两个回合。', [Where]).

enemy_event_text(enemy_action(grapple(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '◤ 你停在~w的工夫，盗影贴上来缠住了你 —— 你下一回合动不了（它也要缓两个回合），而且它已经把你标给了守夜人。', [Where]).

enemy_event_text(enemy_action(kill_thief(Place)), Text) :-
    room_title(Place, Where),
    format(atom(Text), '守夜人在~w把盗影按住了，星核掉在地上。', [Where]).

enemy_event_text(invalid_action(Action), Text) :-
    action_text(Action, Label),
    format(atom(Text), '计划中的「~w」在当前局面已不合法，旧计划作废。', [Label]).

enemy_event_text(replan(Reason), Text) :-
    replan_text(Reason, Why),
    format(atom(Text), '对手重新规划：~w', [Why]).

enemy_event_text(fallback(Reason), Text) :-
    fallback_text(Reason, Why),
    format(atom(Text), '规划不可用，对手改为确定性回退：~w', [Why]).

enemy_event_text(enemy_wait(Reason), Text) :-
    wait_text(Reason, Why),
    % 「对手本回合按兵不动：」这个前缀已经删掉：wait_text/2 每一条本身
    % 都写清了原因（虚弱、驻守、已到目标），再加一层前缀只是重复。
    format(atom(Text), '~w', [Why]).

enemy_event_text(game_message(Message), Text) :-
    format(atom(Text), '~w', [Message]).

enemy_event_text(Event, Text) :-
    format(atom(Text), '~w', [Event]).

% 动作项 -> 「动作名(参数)」的短标签
% action_title 放进条件里：遇到未登记的 functor 时退回原始 term，而不是让整条
% invalid_action 事件翻译失败。
action_text(Action, Label) :-
    (   compound(Action),
        Action =.. [Functor|Args],
        action_title(Functor, Title)
    ->  atomic_list_concat(Args, ',', Joined),
        format(atom(Label), '~w(~w)', [Title, Joined])
    ;   format(atom(Label), '~w', [Action])
    ).

replan_text(player_took_core,
    '玩家已经取得星核，目标由「抢先入库」改为「封锁并抓捕」。').
replan_text(world_changed, '世界状态发生变化。').
replan_text(plan_exhausted, '原计划已经走完。').
replan_text(plan_invalid, '原计划失效。').
replan_text(no_plan_for_grapple, '规划器没能给出贴身动作，已按确定性语义结算。').
replan_text(no_plan_for_captured, '规划器没能给出收网动作，已按确定性语义结算。').
replan_text(Reason, Text) :-
    format(atom(Text), '~w。', [Reason]).

fallback_text(no_solution, '规划器报告该局面无解。').
fallback_text(no_planner, '本机找不到 Pyperplan，对手无法规划。').
fallback_text(planner_error(Reason), Text) :-
    planner_error_text(Reason, Text).
fallback_text(planner_error(Status, Message), Text) :-
    format(atom(Text), '规划器出错（~w）：~w。', [Status, Message]).
fallback_text(Reason, Text) :-
    format(atom(Text), '~w。', [Reason]).

planner_error_text(no_planner, '本机找不到 Pyperplan，对手无法规划').
planner_error_text(Other, Text) :-
    format(atom(Text), '规划器出错：~w', [Other]).

wait_text(no_legal_action, '当前没有合法动作。').
wait_text(adversary_failed, '对手回合执行失败。').
wait_text(adversary_runtime_error, '对手回合出现运行时错误。').
wait_text(goal_reached, '已经站在目标位置，原地待命。').
wait_text(settling_deposit, '盗影在库房停了一回合，正准备把星核放回架上。').
% 盗影这一回合不动有两种来源：缠住你之后自己变虚弱（两回合），
% 或者被你用星核残响震住（两回合）。两者对玩家是同一件事，文案统一成
% 「虚弱」。不写具体原因，是因为原来那句只会说「被残响震住」，
% 而绝大多数情况下它其实是被缠人拖住的 —— 那会给出错误的解释。
% 盗影这一回合不动有两种来源，必须分开说 —— 对玩家是两件完全不同的事：
%
%   echo    你引动了星核残响，把它震住。第一回合交代「共两回合」，
%           第二回合改成「还剩这一回合」，让玩家知道它快醒了。
%   tangle  它缠住你之后自己也没力气了。不提残响，否则玩家会误以为
%           自己用过道具。
%
% 这里的区分靠事件里携带的来源与剩余回合数（enemy_wait(thief_stunned(Source, Remaining))）。
% 不反查对手模块的内部状态 —— 文案层只读事件本身携带的信息。
%
% 注意 Remaining 是**本回合消费之前**的值：
%   Remaining >= 2 → 这是刚被震住的第一回合，告诉玩家总共两回合
%   Remaining =:= 1 → 第二回合，改口成「仍然不能动」，让玩家知道它快醒了
wait_text(thief_stunned(echo, Remaining), Text) :-
    (   Remaining >= 2
    ->  Text = '◤ 盗影被星核残响震住，接下来两个回合不能动。'
    ;   Text = '◤ 盗影被星核残响震住，这一回合仍然不能动。'
    ).
wait_text(thief_stunned(tangle, _Remaining), '◤ 盗影缠住你后变得虚弱，这一回合没能动。').
% 兜底：来源未知时不要瞎猜具体原因
wait_text(thief_stunned(_Source, _Remaining), '◤ 盗影这一回合没能动。').
wait_text(warden_rest, '守夜人这一回合歇着（它隔一回合行动）。').
wait_text(warden_guarding, '守夜人站在星核旁边没走 —— 它就守在那儿。').
wait_text(npc_runtime_error, '对手回合出现运行时错误。').
wait_text(Reason, Text) :-
    format(atom(Text), '~w。', [Reason]).

% ---------------------------------------------------------------------------
% 命令表
%
%   四列：分组、玩家实际敲的语法、说明、是否消耗回合。
%   语法必须与 midnight_archive:words_command_/2 的解析规则一致：
%     go n|s|e|w  或单独 n/s/e/w；take/drop/use + 物品；其余为单词命令。
%
%   命令若有增减，只改这里；ui:show_instructions/0 只负责排版。
% ---------------------------------------------------------------------------

command(P1, P2, P3, P4) :- lang(en), !, content_en:command_en(P1, P2, P3, P4).

command(move, 'n / s / e / w',        '向北 / 南 / 东 / 西移动一格', yes).
command(move, 'go n',                 '同上，完整写法',              yes).

command(look, 'look',                 '查看当前房间',                no).
command(look, 'map',                  '画出档案馆平面图',            no).
command(look, 'status',               '查看完整状态',                no).
command(look, 'inventory',            '查看背包与负重',              no).
command(look, 'rules',                '玩法规则：目标与两个对手的行为', no).

command(item, 'take ITEM',            '拾取本房间的物品',            yes).
command(item, 'drop ITEM',            '放下物品（星核不能放下）',    yes).
command(item, 'use lamp_oil',         '恢复 4-6 点灯火（上限 16）',  yes).
command(item, 'use ward_charm',       '清除追踪标记',                yes).
command(item, 'use core_echo',        '在本房间引动残响，让盗影眩晕两回合', yes).

command(goal, 'unlock',               '在闸门用钥匙开门',            yes).
command(goal, 'escape',               '持星核、门开后在闸门撤离',    yes).
command(goal, 'wait',                 '原地等待一回合',              yes).

command(help, 'instructions / help',  '显示本命令表',                no).
command(help, 'quit / halt',          '退出游戏',                    no).

command_group(P1, P2) :- lang(en), !, content_en:command_group_en(P1, P2).

command_group(move, '移动').
command_group(look, '查看（不消耗回合）').
command_group(item, '物品').
command_group(goal, '目标').
command_group(help, '其他').
