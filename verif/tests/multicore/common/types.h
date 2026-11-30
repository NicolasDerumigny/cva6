// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

#ifndef HMODE_TYPES_H
#define HMODE_TYPES_H

#define LENGTH(array) (sizeof(array) / sizeof(array[0]))

typedef unsigned long uint64_t;
typedef unsigned int uint;

typedef void (*vec_f)(void);
typedef void (*stvec_f)(vec_f);
typedef void (*tlb_f)(void);

#endif // HMODE_TYPES_H
