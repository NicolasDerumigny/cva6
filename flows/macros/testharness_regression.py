# Copyright 2026 Inria
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

# Please refer to flows/README.md to add target

"""
Regressions of the Verilator TestHarness which need more than one elaboration.

`testharness-run-testlist` is the entry point when one elaboration is enough:
it takes a testlist and runs every test of it on the SoC that is there. The
regressions below need something a single recipe call cannot say: the
multicore list runs on a SoC with two harts, and the part of it which
stresses the load unit runs on a *second* elaboration, one whose memory
answers late. They are declared here as data -- a target, and the
elaborations each list of it is run on -- and executed in order:

    ./cook.py testharness-regression -c <toolchain>

The regression of a list which has no entry below is a plain
`testharness-run-testlist` call, and belongs to `full-regression` rather than
here. These lists are not in the UVM regression either: the harness of
`corev_apu/tb`, which the tests are written for, is the only testbench of the
repository able to drive several harts.

The tools are the ones of the flow -- Verilator, and Spike, whose
disassembler reads the RVFI traces of the harness and whose front-end server
the programs link -- installed by `verif/regress/install-verilator.sh` and
`verif/regress/install-spike.sh`, in the virtualenv of the flow
(flows/QUICKSTART.md); `./cook.py self-check` says which of them are found. The
recipes report a missing tool as an environment failure, so they say what to
source.

A toolchain of the flows configuration is asked for rather than taken from
`compiler.yml`: the programs of these lists use `__thread`, which a bare-metal
newlib toolchain compiles with emutls, and emutls does not even link them, let
alone keep one `hart_id` per hart.
"""

from pathlib import Path
import re
from typing import NamedTuple

import typer
import yaml

from flows.recipes.sw_compile_testlist import sw_compile_testlist
from flows.recipes.testharness_run_testlist import (
    Simulator,
    testharness_run_testlist,
)
from flows.recipes.verilator_testharness_comp import verilator_testharness_comp
from flows.recipes.verilator_testharness_run import SIMULATION_TIMEOUT
from flows.utils.autocompletion import (
    CompMode,
    ToolchainOption,
    TraceMode,
    UvmVerbosity,
)
from flows.utils.recipe_report import RecipeReport

app = typer.Typer()

# ==========================================================
# THE REGRESSIONS
# ==========================================================

# Cycles the memory of the harness waits before answering, on both ways, on
# the elaboration the load-unit benches run on. They leave requests of one
# hart outstanding while the others have their line invalidated under them,
# which only shows when the memory is slow; the benches were written against
# this number, and their cycle budgets in the testlist are its consequence.
LATE_MEMORY_DELAY = 15

# `-DNUM_HARTS=<n>` of the gcc options of a testlist: the tests lay their
# data out per hart, so the elaboration has to have exactly that many.
NUM_HARTS = re.compile(r"-DNUM_HARTS=(\d+)")


class Stage(NamedTuple):
    """One elaboration of the SoC, and the lists run on it."""

    testlists: tuple
    nr_cores: int
    mem_delay: int
    why: str


class Regression(NamedTuple):
    """The lists of a target, and the elaborations they are run on."""

    target: str
    stages: tuple
    why: str


REGRESSIONS = {
    "multicore": Regression(
        target="fpga_linux_zcu104",
        why=(
            "the harts of the SoC share their L1d and each has a hpicache L1i"
            " of its own; the tests make them interact through that cache: a"
            " hart taking a line another one wrote, a reservation lost under"
            " another hart, the CLINT interrupting them all"
        ),
        stages=(
            Stage(
                ("verif/tests/testlist_multicore.yaml",),
                nr_cores=2,
                mem_delay=0,
                why="a memory which answers at once",
            ),
            Stage(
                ("verif/tests/testlist_multicore_lsu.yaml",),
                nr_cores=2,
                mem_delay=LATE_MEMORY_DELAY,
                why="a memory which answers late, which is what these two"
                " benches test; they exercise the kill path of the load"
                " unit, the one AI Notes/load-unit-fix.md describes. The"
                " patch that note writes is not applied, so the two are"
                " coverage here rather than a check of it",
            ),
        ),
    ),
    "hypervisor": Regression(
        target="profile_rva23s64",
        why="the upstream target whose ISA carries H",
        stages=(
            Stage(
                ("verif/tests/testlist_hypervisor.yaml",),
                nr_cores=1,
                mem_delay=0,
                why="a memory which answers at once",
            ),
        ),
    ),
}


# ==========================================================
# RECIPE AND REPORT HELPERS
# ==========================================================


class RegressionFailure(Exception):
    "A step of the regression which did not pass, or which cannot be run."


def _recipe(recipe, **kwargs):
    """
    Call a recipe function and turn a non-zero exit into a failure.

    Recipes report their own errors (console + `cook_report.yml`) and end
    with `typer.Exit`; the macro only needs to know the step did not pass.
    """
    try:
        recipe(**kwargs)
    except typer.Exit as exc:
        if getattr(exc, "exit_code", 1):
            raise RegressionFailure(f"{recipe.__name__} failed") from exc


def _compiled_harts(testlist):
    """
    Return the number of harts the programs of a testlist are compiled for.

    Read from `-DNUM_HARTS` of its gcc options, so a list which does not
    define it has one hart; the elaboration is then checked against it.
    """
    try:
        data = yaml.safe_load(Path(testlist).read_text(encoding="utf-8"))
    except (OSError, yaml.YAMLError) as exc:
        raise RegressionFailure(f"cannot read {testlist}: {exc}") from exc
    gcc_opts = (data.get("common_test_config") or {}).get("gcc_opts", "")
    found = NUM_HARTS.search(gcc_opts or "")
    return int(found.group(1)) if found else 1


def _verdict(target, testlist):
    """
    Return the `(status, label)` a testlist run left in its own report.

    The recipe of the run has the verdict; the macro only aggregates what it
    wrote, so it cannot disagree with it.
    """
    stem = Path(testlist).stem
    report_file = (
        Path("build")
        / target
        / "simulation"
        / f"testharness_verilator_{stem}"
        / "cook_report.yml"
    )
    try:
        report = yaml.safe_load(report_file.read_text(encoding="utf-8"))
    except (OSError, yaml.YAMLError):
        return "fail", f"no report in {report_file}"
    if not isinstance(report, dict):
        return "fail", f"unreadable report {report_file}"
    return report.get("status", "fail"), str(report.get("label", ""))


# ==========================================================
# MACRO
# ==========================================================


@app.command()
def testharness_regression(
    regression: list[str] = typer.Option(
        [],
        "--regression",
        "-r",
        help="Regression to run, repeatable (default: every one of the table:"
        f" {', '.join(sorted(REGRESSIONS))})",
    ),
    toolchain: ToolchainOption = typer.Option(
        ...,
        "--toolchain",
        "-c",
        help="Toolchain of $CONFIG_DIR/compiler.yml; it must give `__thread`"
        " a real TLS block, so not a bare-metal newlib one",
    ),
    nr_cores: int = typer.Option(
        0,
        "--nr-cores",
        help="Harts of every elaboration, overriding the table; 0 keeps what"
        " each list was compiled for, which is what the tests expect",
    ),
    mem_delay: int = typer.Option(
        -1,
        "--mem-delay",
        help="Fixed memory delay in cycles of every elaboration, overriding"
        " the table; -1 keeps the delay each stage asks for",
    ),
    jobs: int = typer.Option(
        0, "--jobs", "-j", help="Verilator jobs (0: the default of the recipe)"
    ),
    sim_timeout: int = typer.Option(
        SIMULATION_TIMEOUT,
        "--sim-timeout",
        help="Seconds a test may take before the run is given up",
    ),
    dry_run: bool = typer.Option(
        False, "--dry-run", help="Print the plan of the regression, run nothing"
    ),
    quiet: bool = typer.Option(
        False, "--quiet", "-q", help="Suppress output (errors only)"
    ),
) -> None:
    """
    Run the TestHarness regressions which need their own elaboration.

    For each of them: the programs of every list are built, then, per
    elaboration the regression declares, the SoC is built with that many
    harts and that memory delay and the lists of the stage are run on it.
    """
    selected = list(regression) or sorted(REGRESSIONS)
    unknown = [name for name in selected if name not in REGRESSIONS]
    if unknown:
        raise typer.BadParameter(
            f"unknown regression(s): {', '.join(unknown)}. Known:"
            f" {', '.join(sorted(REGRESSIONS))}"
        )

    report = RecipeReport(
        "testharness-regression",
        out_dir=Path("build") / "testharness_regression",
        title="TESTHARNESS REGRESSION",
        context={
            "regressions": selected,
            "toolchain": str(toolchain),
            "nr_cores": nr_cores,
            "mem_delay": mem_delay,
        },
        quiet=quiet,
    )

    report.step("Check the plan")
    plan = []
    for name in selected:
        item = REGRESSIONS[name]
        report.info(f"{name}, on {item.target}: {item.why}")
        for stage in item.stages:
            cores = nr_cores or stage.nr_cores
            delay = stage.mem_delay if mem_delay < 0 else mem_delay
            for testlist in stage.testlists:
                harts = _compiled_harts(testlist)
                if harts != cores:
                    report.error_exit(
                        f"{testlist} is compiled for {harts} hart(s) but the"
                        f" stage of '{name}' elaborates {cores}: the tests"
                        " lay their data out per hart. Drop --nr-cores to"
                        " get what the list expects.",
                        env=True,
                    )
            plan.append((name, item.target, stage, cores, delay))
            report.info(f"    {cores} hart(s), {delay}-cycle memory: {stage.why}")

    if dry_run:
        report.set_label(f"{len(plan)} stage(s)")
        report.end("Dry run completed")
        return

    verdicts = report.metric("Regressions")
    passed = failed = 0

    for name, target, stage, cores, delay in plan:
        # The programs first: a compile failure is a toolchain problem, and
        # the elaboration of the SoC is the long part of the run.
        for testlist in stage.testlists:
            report.step(f"Compile {Path(testlist).stem} ({target})")
            try:
                _recipe(
                    sw_compile_testlist,
                    target=target,
                    toolchain=toolchain,
                    testlist=testlist,
                    test_name=None,
                    march=None,
                    mabi=None,
                    quiet=quiet,
                )
            except RegressionFailure as exc:
                report.error(f"{exc} ({testlist})")

        report.step(
            f"Elaborate {target} with {cores} hart(s) and a" f" {delay}-cycle memory"
        )
        try:
            _recipe(
                verilator_testharness_comp,
                target=target,
                comp_mode=CompMode.rtl,
                trace_mode=TraceMode.notrace,
                stats=False,
                nr_cores=cores,
                mem_input_delay=delay,
                mem_output_delay=delay,
                jobs=jobs,
                verilator_args=[],
                quiet=quiet,
            )
        except RegressionFailure as exc:
            report.error(f"{exc} ({target})")

        for testlist in stage.testlists:
            stem = Path(testlist).stem
            report.step(f"Run {stem} on {target}")
            try:
                _recipe(
                    testharness_run_testlist,
                    simulator=Simulator.verilator,
                    target=target,
                    testlist=testlist,
                    comp_mode=CompMode.rtl,
                    trace_mode=TraceMode.notrace,
                    sim_timeout=sim_timeout,
                    # The verbosity is what the event-driven simulators would
                    # run at: Verilator always runs at UVM_NONE and prints its
                    # own verdict line, which the recipe of the run reads.
                    uvm_verbosity=UvmVerbosity.low,
                    quiet=quiet,
                )
            except RegressionFailure as exc:
                report.error(f"{exc} ({testlist})")
            status, label = _verdict(target, testlist)
            if status == "pass":
                passed += 1
            else:
                failed += 1
            verdicts.add_row(
                status=status,
                regression=name,
                target=target,
                testlist=stem,
                nr_cores=cores,
                mem_delay=delay,
                result=label,
            )

    report.print_metric(verdicts)
    report.step("VERDICT")
    if failed:
        report.error(f"{failed} testlist(s) failed, {passed} passed")
    else:
        report.success(f"All {passed} testlist(s) passed")
    report.set_label(f"{passed}/{passed + failed} PASS")

    report.end("Completed")
