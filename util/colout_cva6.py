# Copyright 2026 Inria
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

def theme(context):
    return context,[
        [ ".*ERROR.*", "red", "bold" ],
        [ ".*Incomplete TANDEM YAML report.*", "red", "bold" ],
        [ ".*\\[FAILED\\].*", "red", "bold" ],
        [ ".*[0-9]*[1-9]+[0-9]* FAILED.*", "red", "bold" ],
        [ ".*WARNING.*", "yellow", "bold" ],
        [ ".* 0 FAILED.*", "green", "bold" ],
        [ ".*\\[PASSED\\].*", "green", "bold" ],
        [ ".*INFO.*", "blue", "bold" ],
   ]
