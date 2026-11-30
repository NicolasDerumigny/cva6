// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

`include "ariane_xlnx_mapper.svh"

module debug_module_wrapper_verilog
#(
    parameter AXI_ADDR_WIDTH   = 64,
    parameter AXI_DATA_WIDTH   = 64,
    parameter AXI_MST_ID_WIDTH = 4,
    parameter AXI_SLV_ID_WIDTH = 6,
    parameter AXI_USER_WIDTH   = 1,
    parameter NR_CORES         = 1
)
(
    input wire aclk,
    input wire aresetn,

    `AXI_INTERFACE_MODULE_INPUT(s_axi_dmi_jtag, AXI_SLV_ID_WIDTH),
    `AXI_INTERFACE_MODULE_OUTPUT(m_axi_dmi_jtag, AXI_MST_ID_WIDTH),

    // jtag ports
    input  wire        jtag_trst_n,
    input  wire        jtag_tck,
    input  wire        jtag_tms,
    input  wire        jtag_tdi,
    output wire        jtag_tdo,

    // to CPU/other peripherals
    (*X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 ndmreset RST", X_INTERFACE_PARAMETER="POLARITY ACTIVE_HIGH"*)
    output wire ndmreset,
    (*X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 debug_req_irq INTERRUPT", X_INTERFACE_PARAMETER = "SENSITIVITY EDGE_RISING" *)
    output wire[NR_CORES-1:0] debug_req_irq
);

debug_module_wrapper
#(
    .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),
    .AXI_DATA_WIDTH(AXI_DATA_WIDTH),
    .AXI_MST_ID_WIDTH(AXI_MST_ID_WIDTH),
    .AXI_SLV_ID_WIDTH(AXI_SLV_ID_WIDTH),
    .AXI_USER_WIDTH(AXI_USER_WIDTH),
    .NR_CORES(NR_CORES)
)
i_debug_module_wrapper
(
    .aclk(aclk),
    .aresetn(aresetn),

    `AXI_INTERFACE_FORWARD(m_axi_dmi_jtag),
    `AXI_INTERFACE_FORWARD(s_axi_dmi_jtag),
    .tck(jtag_tck),
    .tms(jtag_tms),
    .tdi(jtag_tdi),
    .tdo(jtag_tdo),
    .trst_n(jtag_trst_n),
    .ndmreset(ndmreset),
    .debug_req_irq(debug_req_irq)
);

endmodule
