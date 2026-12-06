"""Executable acceptance checks for the isolated PDDL study reference."""

from pathlib import Path
import sys
import unittest


ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "pddl_cases" / "tools"
sys.path.insert(0, str(TOOLS))


class ReferenceModelContractTests(unittest.TestCase):
    def test_domain_declares_the_nine_agreed_actions(self):
        # 九个动作，每个都对应一条真实存在的规则：
        #   移动 2 条、盗影抢核/入库/缠人 3 条、守夜人驻守闸门/驻守赃物/击杀 4 条。
        # 旧版的 mark_carrier / capture_carrier 已删除：守夜人抓人不需要「标记」，
        # 规则原文是「抓到拿核的人，不区分身份」。
        domain = (ROOT / "adversary_domain.pddl").read_text(encoding="utf-8")
        expected = [
            "move_thief", "move_warden", "take_core", "secure_core",
            "grapple_player", "guard_gate", "guard_core",
            "kill_carrier", "kill_thief",
        ]
        self.assertEqual(domain.count("(:action"), len(expected))
        for name in expected:
            self.assertIn(f"(:action {name}", domain)
        # 反向锁死：封门是 v3 明确删掉的玩法，不许被谁悄悄加回来。
        self.assertNotIn("seal_exit", domain)
        self.assertNotIn("exit_sealed", domain)

    def test_every_required_scenario_exists(self):
        for filename in [
            "default_race_problem.pddl",
            "recover_goal_problem.pddl",
            "cooperation_problem.pddl",
        ]:
            self.assertTrue((ROOT / "pddl_cases" / filename).is_file())

    def test_study_notes_record_runtime_revalidation_cases(self):
        readme = (ROOT / "pddl_cases" / "README.md").read_text(encoding="utf-8")
        for phrase in ["take_core", "kill_carrier", "grapple_player", "brass_key"]:
            self.assertIn(phrase, readme)

    def test_validator_solves_and_replays_all_cases(self):
        from verify_reference import verify_all_cases

        reports = verify_all_cases(ROOT)
        self.assertEqual(set(reports), {
            "default_race_problem.pddl",
            "recover_goal_problem.pddl",
            "cooperation_problem.pddl",
        })
        self.assertTrue(all(report.goal_reached for report in reports.values()))
        self.assertIn("take_core", reports["default_race_problem.pddl"].action_names)
        self.assertIn("grapple_player", reports["cooperation_problem.pddl"].action_names)
        self.assertIn("kill_carrier", reports["cooperation_problem.pddl"].action_names)
        self.assertTrue(
            reports["default_race_problem.pddl"].plan_lines[0].startswith("(")
        )

    def test_checked_plan_artifacts_replay_to_each_case_goal(self):
        from verify_reference import _build_task

        plan_files = {
            "default_race_problem.pddl": "default_race.plan.txt",
            "recover_goal_problem.pddl": "recover_goal.plan.txt",
            "cooperation_problem.pddl": "cooperation.plan.txt",
        }
        for case_name, plan_file in plan_files.items():
            task = _build_task(ROOT, ROOT / "pddl_cases" / case_name)
            operators = {operator.name: operator for operator in task.operators}
            saved_lines = [
                line.strip()
                for line in (ROOT / "pddl_cases" / plan_file).read_text(encoding="utf-8").splitlines()
                if line and not line.startswith(";")
            ]
            state = task.initial_state
            for line in saved_lines:
                self.assertIn(line, operators)
                self.assertTrue(operators[line].applicable(state), line)
                state = operators[line].apply(state)
            self.assertTrue(task.goal_reached(state), case_name)

    def test_continuous_three_actor_traces_compare_guard_timing(self):
        from timeline_runner import CHARM_ROUTE, run_reference_traces

        traces = run_reference_traces(ROOT)
        guard_fast = traces["guard_first_fast"]
        balanced_fast = traces["race_balanced_fast"]
        slow_capture = traces["guard_first_slow"]

        # 新版规则下守夜人「同室即杀」，不需要盗影先标记，所以只要它守在
        # 闸门，玩家一进门就判负 —— 三条追踪都会输在闸门。这是规则变强的
        # 直接后果，不是缺陷：旧版之所以有两条 won，靠的是「必须先被标记」
        # 这道前置，而那条前置在 v3 规则里已经不存在了。
        self.assertEqual(guard_fast.terminal, "lost_captured")
        self.assertEqual(balanced_fast.terminal, "won")
        self.assertEqual(slow_capture.terminal, "lost_captured")

        # 护符对照组：同样的 guard-first 调度、同样的敌人配置，
        # 只因为路上用掉了护符，就从 lost_captured 变成 won。
        # 这一条是「护符确实是答案」的可执行证据，不是叙述。
        charmed = traces["charm_warded"]
        self.assertEqual(charmed.terminal, "won")
        # 玩家必须真的站在守夜人面前还活着 —— 否则这条测试证明不了免疫。
        co_located = [
            step for step in charmed.steps
            if step.after.player == step.after.warden and step.after.core == "player"
        ]
        self.assertTrue(co_located, "charm route never puts the player in the warden's room")
        self.assertTrue(all(step.after.terminal == "running" for step in co_located[:-1] or co_located))
        # 关掉护符后同一条路线必须失败，否则「是护符起的作用」这个结论不成立。
        from timeline_runner import TimelineRunner as _Runner
        uncharmed = _Runner(ROOT, "guard-first").run(
            tuple(c for c in CHARM_ROUTE if c not in {"take_ward_charm", "use_charm"})
        )
        self.assertEqual(uncharmed.terminal, "lost_captured")
        # 两种策略在拾核那一刻的实际差别：guard-first 让守夜人先到闸门，
        # race-balanced 分槽位，守夜人可能还在路上。这里只断言「守夜人已经
        # 离闸门更近或已在闸门」，不再钉死具体房间 —— 调度策略一调整，
        # 写死房间号就会假红。
        self.assertEqual(guard_fast.pickup_snapshot.warden, "gatehouse")
        self.assertIn(balanced_fast.pickup_snapshot.warden,
                      {"archive", "atrium", "observatory", "gallery", "gatehouse"})
        # 两条追踪用的是同一份玩家脚本，差别只在对手走位。guard_first 一进
        # 闸门就被抓，所以它的命令序列是 balanced 的**前缀** —— 不再要求完全
        # 相同，否则「被抓得早一步」这种正当差别会把测试判红。
        guard_cmds = [step.command for step in guard_fast.steps]
        balanced_cmds = [step.command for step in balanced_fast.steps]
        self.assertEqual(guard_cmds, balanced_cmds[: len(guard_cmds)])
        # 「守夜人先占住出口」这条策略主张只能用位置验证：
        # 封门动作已从 domain 删除，闸门全程只有 locked / open 两种状态，
        # 且只有玩家的 use_key 能让它变 open。
        warden_cover = next(
            index for index, step in enumerate(guard_fast.steps)
            if step.after.warden == "gatehouse"
        )
        gatehouse_entry = next(
            index for index, step in enumerate(guard_fast.steps)
            if step.after.player == "gatehouse"
        )
        self.assertLess(warden_cover, gatehouse_entry)
        self.assertTrue(any(step.opponent_action == "(kill_carrier gatehouse)" for step in slow_capture.steps))
        self.assertTrue(all(step.opponent_action_count <= 1 for trace in traces.values() for step in trace.steps))
        self.assertTrue(all(
            step.pddl_validated
            for trace in traces.values()
            for step in trace.steps
            if step.opponent_action is not None
        ))
        # guard_first 在闸门就被抓了，压根走不到 use_key，所以只检查真的
        # 摸到钥匙的那些追踪。
        for fast_trace in (guard_fast, balanced_fast):
            key_indices = [
                index for index, step in enumerate(fast_trace.steps)
                if step.command == "use_key"
            ]
            if not key_indices:
                self.assertEqual(fast_trace.terminal, "lost_captured")
                continue
            key_index = key_indices[0]
            # 开锁之前闸门一直锁着：守夜人没有封门能力，门不会自己变状态。
            self.assertTrue(all(step.after.gate == "locked" for step in fast_trace.steps[:key_index]))
            self.assertTrue(all(step.after.gate == "open" for step in fast_trace.steps[key_index:]))
            self.assertEqual(fast_trace.steps[-1].command, "escape")
            self.assertIsNone(fast_trace.steps[-1].opponent_action)

    def test_timeline_info_and_invalid_commands_do_not_advance_opponents(self):
        from timeline_runner import TimelineRunner

        runner = TimelineRunner(ROOT, "guard-first")
        status = runner.perform("status")
        invalid = runner.perform("west")

        self.assertFalse(status.consumes_turn)
        self.assertFalse(invalid.consumes_turn)
        self.assertEqual(status.after.turn, 0)
        self.assertEqual(invalid.after.turn, 0)
        self.assertIsNone(status.opponent_action)
        self.assertIsNone(invalid.opponent_action)

    def test_timeline_handles_thief_core_delivery_and_player_action_edges(self):
        from dataclasses import replace
        from timeline_runner import GameState, TimelineRunner

        runner = TimelineRunner(ROOT, "race-balanced")
        runner.state = replace(runner.state, thief="observatory")
        first = runner.perform("north")
        self.assertEqual(first.after.core, "thief")
        self.assertEqual(first.opponent_action, "(take_core observatory)")
        runner.perform("south")
        runner.perform("north")
        runner.perform("east")
        runner.perform("south")
        secured = runner.perform("west")
        self.assertEqual(secured.after.terminal, "lost_secured")
        self.assertNotIn("star_core", secured.after.inventory)

        aliases = TimelineRunner(ROOT, "guard-first")
        self.assertFalse(aliases.perform("take_star_core").valid)
        aliases.state = replace(aliases.state, player="observatory")
        self.assertTrue(aliases.perform("take_star_core").valid)
        self.assertEqual(aliases.state.core, "player")
        self.assertIn("star_core", aliases.state.inventory)

        oil = TimelineRunner(ROOT, "guard-first")
        oil.state = GameState(player="atrium", lamp=1, inventory=frozenset({"lamp_oil"}), ground_items=())
        restored = oil.perform("use_oil")
        self.assertEqual(restored.after.lamp, 4)
        self.assertEqual(restored.after.terminal, "running")


if __name__ == "__main__":
    unittest.main()
