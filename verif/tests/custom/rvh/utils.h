// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

#ifndef HMODE_PANIC_H
#define HMODE_PANIC_H

#include "util.h"

__attribute__((noreturn)) void panic(void);
__attribute__((noreturn)) void panic_vector(void);

void reset(void);

#endif //HMODE_PANIC_H
