# Copyright 2026 Thales France
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Yannick Casamatta (yannick.casamatta@thalesgroup.com)

"""
Shared Rich console.

Single Console instance used by all flows modules, so terminal rendering
can be configured in one place (e.g. force_terminal for CI colors).
This module must stay a leaf: it must not import anything from flows.
"""

from rich.console import Console

console = Console()

# ==========================================================
# Verbosity of the tool output (cook.py --verbose)
# ==========================================================

# What a recipe shows of a tool is not what the tool said but the lines of
# it its own patterns picked out (see run_cmd); what no pattern describes,
# which is most of what Vivado, a simulator or git print, only reaches the
# log file. --verbose is what asks for that back on the console too. It is
# a property of the launch rather than of a recipe, so it lives here rather
# than in the signature of every recipe of flows/.
VERBOSE = False


def set_verbose(verbose: bool):
    "Enable/disable printing the whole tool output (cook.py --verbose)"
    # pylint: disable-next=global-statement
    global VERBOSE
    VERBOSE = verbose


def is_verbose() -> bool:
    "Whether cook.py was launched with --verbose"
    return VERBOSE
