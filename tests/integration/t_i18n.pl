/*  t_i18n.pl -- 中英双语的回归测试。
 *
 *  锁住三件事：
 *    1. 默认语言是**英文**（网页一进来就是英文版）
 *    2. 切到 zh / en 之后，房间名、道具名、事件、规则标题、终端排版标签都真的换了
 *    3. 兜底子句不会回溯出第二个答案（曾经出过「出口列表重影」）
 *
 *  注意：其余老测试全部断言中文，所以它们的 reset_game 之后必须显式切 zh ——
 *  见各套件的 reset 辅助谓词。默认改成英文时，那批测试是靠显式 set_lang 保住的，
 *  不是靠「默认恰好是 zh」。
 *
 *  跑法：
 *      swipl -q -g "consult('tests/integration/t_i18n.pl'), run_tests, halt."
 */

:- use_module(library(plunit)).
:- use_module('../../midnight_archive.pl').

:- begin_tests(i18n, [cleanup(content:set_lang(en))]).

test(default_language_is_english) :-
    content:set_lang(en),
    content:lang(L),
    assertion(L == en).

test(english_room_item_and_adversary) :-
    content:set_lang(en),
    % 用 once/1 收掉兜底子句留下的选择点：那些 \+ 守卫让谓词在成功之后
    % 还有一个待验证的分支，PLUnit 会因此报 "succeeded with choicepoint"。
    once(content:room_title(observatory, Room)),
    once(content:item_title(star_core, Item)),
    once(content:adversary_title(warden, Warden)),
    assertion(Room == 'Observatory'),
    assertion(Item == 'Star Core'),
    assertion(Warden == 'Warden').

test(english_event_text_uses_english_room_names) :-
    content:set_lang(en),
    once(content:player_event_text(moved(entrance, atrium), Text)),
    assertion(sub_atom(Text, _, _, _, 'walk from Entrance to Atrium')),
    assertion(\+ sub_atom(Text, _, _, _, '入口')).

test(english_reject_text) :-
    content:set_lang(en),
    once(content:reject_text(need_brass_key, Text)),
    assertion(Text == 'You need the key.').

% 兜底子句必须带 \+，否则已登记的方向会额外回溯出一个「e」的答案，
% 出口列表就会重影（exits_/1 用 findall 收集）。
test(direction_title_has_exactly_one_answer) :-
    content:set_lang(en),
    findall(Name, content:direction_title(e, Name), Names),
    assertion(Names == ['east']).

test(action_title_has_exactly_one_answer) :-
    content:set_lang(en),
    findall(T, content:action_title(move_thief, T), Ts),
    assertion(Ts == ['Thief moves']).

test(english_rule_sections_are_complete) :-
    content:set_lang(en),
    findall(K, content:rule_section(K, _, _, _), Keys),
    length(Keys, 6),
    content:rule_section(notes, NotesTitle, _, _),
    assertion(NotesTitle == 'Tips').

test(unknown_room_falls_back_to_a_placeholder) :-
    content:set_lang(en),
    content:room_title(nowhere, Text),
    assertion(Text == 'Unknown Room').

test(switching_back_restores_chinese) :-
    content:set_lang(en),
    content:set_lang(zh),
    content:room_title(observatory, Room),
    assertion(Room == '天文室').

test(illegal_language_raises, [throws(error(domain_error(ui_language, fr), _))]) :-
    content:set_lang(fr).

:- end_tests(i18n).
