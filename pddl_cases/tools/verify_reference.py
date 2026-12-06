"""Solve and replay the PDDL study cases with Pyperplan 2.1."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from pyperplan.grounding import ground
from pyperplan.planner import _parse
from pyperplan.search import breadth_first_search
from pyperplan.task import Task


CASE_NAMES = (
    "default_race_problem.pddl",
    "recover_goal_problem.pddl",
    "cooperation_problem.pddl",
)


@dataclass(frozen=True)
class CaseReport:
    plan_lines: tuple[str, ...]
    goal_reached: bool

    @property
    def action_names(self) -> tuple[str, ...]:
        return tuple(_action_name(line) for line in self.plan_lines)


def _build_task(root: Path, problem_path: Path):
    problem = _parse(root / "adversary_domain.pddl", problem_path)
    return ground(
        problem,
        remove_statics_from_initial_state=False,
        remove_irrelevant_operators=False,
    )


def _action_name(operator_name: str) -> str:
    return operator_name.removeprefix("(").split()[0]


def _find_operator(task, name: str):
    return next((operator for operator in task.operators if operator.name == name), None)


def _replay(task, plan: Iterable):
    state = task.initial_state
    for operator in plan:
        if not operator.applicable(state):
            raise AssertionError(f"Planner emitted an inapplicable operator: {operator.name}")
        state = operator.apply(state)
    return state


def _assert_runtime_revalidation(root: Path) -> None:
    default_task = _build_task(root, root / "adversary_problem.pddl")
    recover_task = _build_task(root, root / "pddl_cases" / "recover_goal_problem.pddl")
    stale_take = _find_operator(default_task, "(take_core observatory)")
    if stale_take is None:
        raise AssertionError("take_core must be groundable for the default snapshot")

    reached_observatory = set(default_task.initial_state)
    for operator_name in (
        "(move_thief vault archive)",
        "(move_thief archive atrium)",
        "(move_thief atrium observatory)",
        "(move_warden archive atrium)",
        "(move_warden atrium observatory)",
        "(move_warden observatory gallery)",
        "(move_warden gallery gatehouse)",
    ):
        operator = _find_operator(default_task, operator_name)
        if operator is None or not operator.applicable(reached_observatory):
            raise AssertionError(f"could not reach take_core state with {operator_name}")
        reached_observatory = operator.apply(reached_observatory)
    reached_observatory.discard("(player_at entrance)")
    reached_observatory.add("(player_at observatory)")
    if not stale_take.applicable(reached_observatory):
        raise AssertionError("take_core was not legal in its reachable race state")

    player_took_core = set(reached_observatory)
    player_took_core.discard("(core_at observatory)")
    player_took_core.discard("(phase_race)")
    player_took_core.add("(phase_recover)")
    player_took_core.add("(player_has_core)")
    if stale_take.applicable(player_took_core):
        raise AssertionError("take_core remained legal after the player owns the core")

    if frozenset(player_took_core) != recover_task.initial_state:
        raise AssertionError("player pickup snapshot does not match the recover fixture")
    if any(_action_name(operator.name) == "take_core" for operator in recover_task.operators):
        raise AssertionError("take_core was available in a freshly generated recover problem")

    wrong_vault = _find_operator(default_task, "(secure_core observatory)")
    if wrong_vault is not None:
        raise AssertionError("secure_core was groundable outside the vault")

    impossible_move = _find_operator(default_task, "(move_thief vault gatehouse)")
    if impossible_move is not None:
        raise AssertionError("a move without a map link was grounded")

    left_vault = _find_operator(default_task, "(move_thief vault archive)")
    if left_vault is None:
        raise AssertionError("expected map move was not groundable")
    displaced_thief = set(default_task.initial_state)
    displaced_thief.discard("(thief_at vault)")
    displaced_thief.add("(thief_at archive)")
    if left_vault.applicable(displaced_thief):
        raise AssertionError("a move was legal from a stale actor location")

    cooperation_task = _build_task(root, root / "pddl_cases" / "cooperation_problem.pddl")
    cooperation_plan = breadth_first_search(cooperation_task)
    if cooperation_plan is None:
        raise AssertionError("cooperation case has no plan")

    # 协作链：盗影先缠住持核的玩家（grapple_player），守夜人随后击杀（kill_carrier）。
    # 两者分属不同执行者，却出现在同一条计划里 —— 这就是「协作」的可验证形式。
    names = [_action_name(o.name) for o in cooperation_plan]
    grapple_index = names.index("grapple_player")
    kill_index = names.index("kill_carrier")
    if grapple_index > kill_index:
        raise AssertionError("the thief must grapple before the warden can kill")

    # 截到击杀之前：验证的是「这一步此刻可执行」，把 kill 自己放进去再判就晚了。
    state_after_grapple = _replay(cooperation_task, cooperation_plan[:kill_index])
    kill = cooperation_plan[kill_index]
    if not kill.applicable(state_after_grapple):
        raise AssertionError("planned kill is unexpectedly illegal")

    # 击杀不依赖闸门：封门动作根本不存在于这套 domain 里，
    # kill_carrier 只读「同室 + 他拿着核」。这条是反向锁死的 ——
    # 谁把 seal_exit / exit_sealed 加回来，这里会先红。
    unsealed = set(state_after_grapple)
    unsealed.discard("(exit_sealed)")
    unsealed.add("(exit_unsealed)")
    if not kill.applicable(unsealed):
        raise AssertionError("kill legality must not depend on the exit gate")

    # 缠人这一手一局只有一次：carrier_free 被用掉后，grapple_player 不再可用。
    used_up = set(cooperation_task.initial_state)
    used_up.discard("(carrier_free)")
    grapple_op = _find_operator(cooperation_task, "(grapple_player observatory)")
    if grapple_op is not None and grapple_op.applicable(used_up):
        raise AssertionError("grapple stayed legal after carrier_free was consumed")

    # 重规划：把 carrier_free 拿掉后重新求解，计划里应只剩守夜人那条线。
    refreshed_task = Task(
        cooperation_task.name,
        cooperation_task.facts,
        frozenset(used_up),
        cooperation_task.goals - {"(thief_weary)"},
        cooperation_task.operators,
    )
    refreshed_plan = breadth_first_search(refreshed_task)
    if refreshed_plan is None:
        raise AssertionError("replanning failed after the grapple was consumed")
    refreshed_names = {_action_name(o.name) for o in refreshed_plan}
    if "grapple_player" in refreshed_names:
        raise AssertionError("a consumed grapple reappeared in the fresh plan")


def verify_all_cases(root: Path) -> dict[str, CaseReport]:
    reports: dict[str, CaseReport] = {}
    all_actions: set[str] = set()

    for case_name in CASE_NAMES:
        task = _build_task(root, root / "pddl_cases" / case_name)
        plan = breadth_first_search(task)
        if plan is None:
            raise AssertionError(f"Pyperplan found no plan for {case_name}")
        final_state = _replay(task, plan)
        plan_lines = tuple(operator.name for operator in plan)
        action_names = tuple(_action_name(line) for line in plan_lines)
        if not task.goal_reached(final_state):
            raise AssertionError(f"replay did not reach the goal for {case_name}")
        reports[case_name] = CaseReport(plan_lines, True)
        all_actions.update(action_names)

    required_actions = {
        "move_thief", "move_warden", "take_core", "secure_core",
        "grapple_player", "kill_carrier",
    }
    if not required_actions <= all_actions:
        raise AssertionError(f"missing action coverage: {required_actions - all_actions}")

    # default_race 的目标是 core_secured（只有盗影能达成），所以它的计划里
    # 只有盗影的动作，这是正确的 —— 守夜人在那一局里只是走位，不改变目标。
    # 「两个对手都动」由 t_v2 的 v2_each_adversary_acts_on_its_own 覆盖。
    cooperation_actions = reports["cooperation_problem.pddl"].action_names
    if not {"grapple_player", "kill_carrier"} <= set(cooperation_actions):
        raise AssertionError("cooperation case lacks its dependency chain")

    _assert_runtime_revalidation(root)
    return reports


def main() -> None:
    root = Path(__file__).resolve().parents[2]
    reports = verify_all_cases(root)
    for case_name, report in reports.items():
        print(case_name)
        for action in report.plan_lines:
            print(f"  {action}")


if __name__ == "__main__":
    main()
