" Copyright 2026 Inria
"
" Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
" you may not use this file except in compliance with the License.
" SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
" You may obtain a copy of the License at https://solderpad.org/licenses/
"
" Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

let $CVA6_REPO_DIR = expand('<sfile>:p:h')
let g:ale_verilog_verilator_options = "--rule " . $CVA6_REPO_DIR . "/verilator_config.vlt"
