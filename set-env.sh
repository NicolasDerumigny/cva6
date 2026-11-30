#!/bin/sh

# Copyright 2026 Inria
#
# Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
# You may obtain a copy of the License at https://solderpad.org/licenses/
#
# Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

SCRIPT_DIR=`dirname $(readlink -f $0)`

export PATH=${PATH}:/opt/xpack/riscv-none-elf-gcc/bin:/opt/Xilinx/Vivado/2024.1/bin
export CVA6_REPO_DIR=${SCRIPT_DIR}
export HPDCACHE_DIR=${SCRIPT_DIR}/core/cache_subsystem/hpdcache
export BOARD=zcu104
export TARGET_CFG=fpga_linux_${BOARD}

# Required packages: `colout`
# + uv pip install -r flows/requirements.txt
# + symbolic link `ln -s ../../../../../util/colout_cva6.py venv/lib/python3.XX/site-packages/colout`
if [ -f "${SCRIPT_DIR}/.venv/bin/activate" ]; then
    source ${SCRIPT_DIR}/.venv/bin/activate
fi
