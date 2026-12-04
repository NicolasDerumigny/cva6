#!/usr/bin/env python3
# Copyright 2026 Thales France
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Yannick Casamatta (yannick.casamatta@thalesgroup.com)

# Please refer to flows/README.md to add target

import sys

# Ahead of the other imports, which a too old interpreter fails on first
PYTHON_MIN = (3, 12)
if sys.version_info < PYTHON_MIN:
    sys.exit(
        f"cook.py needs Python {PYTHON_MIN[0]}.{PYTHON_MIN[1]} or later, "
        f"{sys.executable} is {sys.version.split()[0]}: see the Python "
        f"Environment section of flows/README.md"
    )

# pylint: disable=wrong-import-position
import importlib
import inspect
from pathlib import Path
import pkgutil
import subprocess
import typer

from flows.utils.console import set_verbose

app = typer.Typer()

# The global flags of cook.py, and the parameter of the callback that holds
# each of them.
GLOBAL_FLAGS = {"--verbose": "verbose", "-v": "verbose"}

# The recipes address the repository by relative path, `config/target/` and
# `build/` among them, and a path given on the command line is resolved by
# the shell that typed it. The two only agree when the current directory is
# the root of the checkout: run from `verif/`, `--testlist ./tests/x.yaml`
# would name something the recipe cannot find while `build/` would be
# created under `verif/`.
#
# Checked once here rather than left to each recipe, and before Typer parses
# anything so the message is the first thing printed.
REPO_DIR = Path(__file__).resolve().parent


def recipe_callbacks():
    "The `(command name, callback)` pair of every recipe cook.py exposes"
    for info in app.registered_commands:
        yield info.name or info.callback.__name__.replace("_", "-"), info.callback
    for group in app.registered_groups:
        for info in group.typer_instance.registered_commands:
            yield info.name or info.callback.__name__.replace("_", "-"), info.callback


def recipe_owns_option(command, parameter):
    """
    Whether the recipe `command` declares `parameter` as an option of its own.
    """
    return any(
        name == command and parameter in inspect.signature(callback).parameters
        for name, callback in recipe_callbacks()
    )


def hoist_global_flags(argv):
    """
    Return argv with the global flags of cook.py moved before the recipe name.

    Typer parses the options of the group ahead of the command name, which is
    not where a flag lands when writing a command line: `--verbose` is typed
    with the other options of the recipe, and would then be refused as an
    unknown option of it. Moving them is kinder than refusing them -- except
    for a recipe that spells the same flag with a meaning of its own (the UVM
    verbosity of `vcs-generator-run`): its own option is left where it is.

    Only what precedes the recipe name is a global flag, so a value given to
    a recipe option is never mistaken for one.
    """
    command = next((a for a in argv if not a.startswith("-")), None)
    if command is None:
        return argv
    mine = [
        flag
        for flag, parameter in GLOBAL_FLAGS.items()
        if flag in argv and not recipe_owns_option(command, parameter)
    ]
    if not mine:
        return argv
    return mine + [a for a in argv if a not in mine]


def global_flags(argv):
    "The global flags of cook.py in argv: those ahead of the recipe name"
    ahead = []
    for arg in argv:
        if arg.startswith("-"):
            ahead.append(arg)
        else:
            break
    return [a for a in ahead if a in GLOBAL_FLAGS]


def check_cwd():
    "Stop unless cook.py is run from the root of its own checkout"
    if Path.cwd().resolve() != REPO_DIR:
        print(
            f"cook.py must be run from the root of the repository it belongs to\n"
            f"  expected: {REPO_DIR}\n"
            f"  current:  {Path.cwd().resolve()}\n"
            f"  The recipes read config/target/ and write build/ relative to it.",
            file=sys.stderr,
        )
        sys.exit(1)


# Commands run before the submodules are patched: the setup recipes, and the
# regression, which runs git-dependencies itself before any elaboration
SETUP_COMMANDS = ("git-dependencies", "self-check", "full-regression")


def check_submodule_patches(argv):
    """
    Stop when a patch of a Git submodule is not applied.

    The patches come with the repository: a pull can bring a new one, and
    nothing would apply it before the next `git-dependencies`. The RTL or
    testbench would then be used unpatched without any message. The check is
    `git apply --reverse --check`, which modifies nothing.

    `argv` is the hoisted command line: these checks run before Typer parses
    anything, so they read it themselves.
    """
    command = next((a for a in argv if not a.startswith("-")), None)
    if command is None or command in SETUP_COMMANDS:
        return
    # pylint: disable-next=import-outside-toplevel
    from flows.recipes.git_dependencies import submodule_patches

    # --verbose: let git say why a patch does not apply, rather than only
    # naming the file. The check writes nothing when the patch is applied, so
    # whatever git prints here is the diagnosis.
    missing = []
    for _, patch_file, patch_cwd in submodule_patches(REPO_DIR):
        result = subprocess.run(
            ["git", "apply", "--reverse", "--check", str(patch_file)],
            cwd=patch_cwd,
            capture_output=not global_flags(argv),
            check=False,
        )
        if result.returncode != 0:
            missing.append(
                f"{patch_file.relative_to(REPO_DIR)} in {patch_cwd.relative_to(REPO_DIR)}"
            )
    if missing:
        print(
            "Patches of the Git submodules not applied:\n  "
            + "\n  ".join(missing)
            + "\n  Run: ./cook.py git-dependencies",
            file=sys.stderr,
        )
        sys.exit(1)


def load_commands(folder: str):
    # folder to look for typer commands
    package = f"flows.{folder}"
    pkg = importlib.import_module(package)

    for _, module_name, _ in pkgutil.iter_modules(pkg.__path__):
        full_module_name = f"{package}.{module_name}"
        module = importlib.import_module(full_module_name)
        if hasattr(module, "app"):
            # app.add_typer(module.app, name=module_name)
            app.add_typer(module.app)


# Load all command in commands and patterns folders
load_commands("recipes")
load_commands("patterns")
load_commands("macros")


@app.callback()
def main(
    verbose: bool = typer.Option(
        False,
        "--verbose",
        "-v",
        help="Print what the recipes keep out of the console: the whole output"
        " of the tools they run (Vivado, the simulators, synthesis, git...),"
        " not only the lines their patterns selected, and the output of the"
        " sub-recipes of a macro even when they run in parallel",
    ),
):
    """
    CVA6 flows launcher: the recipes of flows/recipes, the patterns of
    flows/patterns and the macros of flows/macros. See flows/README.md.
    """
    set_verbose(verbose)


if __name__ == "__main__":
    check_cwd()
    # Hoisted before anything parses the line: the check below reads it, and
    # so does Typer, which only sees a global flag ahead of the recipe name.
    args = hoist_global_flags(sys.argv[1:])
    check_submodule_patches(args)
    sys.argv = [sys.argv[0]] + args
    app()
