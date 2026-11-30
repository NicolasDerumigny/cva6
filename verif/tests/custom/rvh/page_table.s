# Copyright 2026 Inria
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

.section .page_table, "aw", @progbits

.balign 4096

.globl __satp_lvl3
__satp_lvl3:
.type __satp_lvl3, @object
.size __satp_lvl3, 4096
.space 4096

.globl __satp_lvl2
__satp_lvl2:
.type __satp_lvl2, @object
.size __satp_lvl2, 4096
.space 4096

.globl __satp_lvl1
__satp_lvl1:
.type __satp_lvl1, @object
.size __satp_lvl1, 4096
.space 4096

.balign 4096*4

.globl __hgatp_lvl3
__hgatp_lvl3:
.type __hgatp_lvl3, @object
.size __hgatp_lvl3, 4096*4
.space 4096*4

.globl __hgatp_lvl2
__hgatp_lvl2:
.type __hgatp_lvl2, @object
.size __hgatp_lvl2, 4096
.space 4096

.globl __hgatp_lvl1
__hgatp_lvl1:
.type __hgatp_lvl1, @object
.size __hgatp_lvl1, 4096
.space 4096
