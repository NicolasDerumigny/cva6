// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

#include <stdio.h>

#include "main.h"
#include "tests.h"
#include "utils.h"
#include "mmode.h"
#include "vm.h"

int main(int argc, char* arg[]) {
    firmware_init();
    test_routine();
}

void test_routine(void) {
    build_page_tables();
    printf("\n============\n");
    reset();
    test_vsatp_simple();
    reset();
    test_vsatp_full();
    reset();
    printf("============\n");
}
