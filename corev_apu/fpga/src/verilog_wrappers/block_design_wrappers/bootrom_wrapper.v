// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

// Vivado BD needs a .v verilog wrapper...
module bootrom_wrapper (
    input  wire        clk_i,
    input  wire        req_i,
    input  wire [63:0] addr_i,
    output wire [63:0] rdata_o
);

  bootrom_64 i_bootrom (
      .clk_i  (clk_i),
      .req_i  (req_i),
      .addr_i (addr_i),
      .rdata_o(rdata_o)
  );

endmodule
