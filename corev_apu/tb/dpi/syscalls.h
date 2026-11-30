// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

#include <cstdint>
#include <cstdio>

extern "C" void emulate_syscall (long long tohost, long long fromhost);

class SyscallHandler {
    static uintptr_t _mem;

public:
    static void init(void* mem);
    static void emulate_syscall(long long tohost, long long fromhost);
};
