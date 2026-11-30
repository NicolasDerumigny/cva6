// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

`include "register_interface/assign.svh"
`include "rvfi_types.svh"

`include "ariane_xlnx_mapper.svh"

import cva6_config_pkg::*;

module cva6_wrapper #(
    parameter unsigned AXI_ADDR_WIDTH = 64,
    parameter unsigned AXI_DATA_WIDTH = 64,
    parameter unsigned AXI_ID_WIDTH   = 4,
    parameter unsigned AXI_USER_WIDTH = 1,
    parameter unsigned AXI_CUT_BYPASS = 1,
    parameter unsigned NR_CORES       = 1
) (
    input logic aclk,
    input logic aresetn,
    input logic [NR_CORES-1:0][1:0] irqs_in,
    input logic [NR_CORES-1:0] ipi_in,
    input logic [NR_CORES-1:0] timer_irq_i,
    input logic [NR_CORES-1:0] debug_req_irq,

    `AXI_INTERFACE_MODULE_OUTPUT(m_axi_cpu, AXI_ID_WIDTH)
);
  localparam config_pkg::cva6_cfg_t CVA6Cfg = build_fpga_config_pkg::build_fpga_config(
      cva6_config_pkg::cva6_cfg
  );

  ariane_axi::req_t axi_ariane_req, axi_cut_req;
  ariane_axi::resp_t axi_ariane_resp, axi_cut_resp;

  AXI_BUS #(
      .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),
      .AXI_DATA_WIDTH(AXI_DATA_WIDTH),
      .AXI_ID_WIDTH  (AXI_ID_WIDTH),
      .AXI_USER_WIDTH(AXI_DATA_WIDTH)
  )
      tmp_bus (), cpu_bus ();

  import axi_pkg::BURST_FIXED;
  import axi_pkg::BURST_INCR;
  import axi_pkg::BURST_WRAP;

  import axi_pkg::RESP_OKAY;
  import axi_pkg::RESP_EXOKAY;
  import axi_pkg::RESP_DECERR;
  import axi_pkg::RESP_SLVERR;

  typedef `RVFI_PROBES_INSTR_T(CVA6Cfg) rvfi_probes_instr_t;
  typedef `RVFI_PROBES_CSR_T(CVA6Cfg) rvfi_probes_csr_t;
  typedef struct packed {
    rvfi_probes_csr_t   csr;
    rvfi_probes_instr_t instr;
  } rvfi_probes_t;

  rvfi_probes_t probes[NR_CORES];

  ariane_multicore #(
      .CVA6Cfg(CVA6Cfg),
      .rvfi_probes_instr_t(rvfi_probes_instr_t),
      .rvfi_probes_csr_t(rvfi_probes_csr_t),
      .rvfi_probes_t(rvfi_probes_t),
      .NrHarts(NR_CORES)
  ) i_ariane (
      .clk_i        (aclk),
      .rst_ni       (aresetn),
      .boot_addr_i  (ariane_soc::ROMBase),  // start fetching from ROM
      .irq_i        (irqs_in),
      .ipi_i        (ipi_in),
      .time_irq_i   (timer_irq_i),
      .debug_req_i  (debug_req_irq),
      .rvfi_probes_o(probes),               // Wire if needed for debugging purposes
      .noc_req_o    (axi_ariane_req),
      .noc_resp_i   (axi_ariane_resp)
  );

  `AXI_ASSIGN_FROM_REQ(cpu_bus, axi_ariane_req)
  `AXI_ASSIGN_TO_RESP(axi_ariane_resp, cpu_bus)

  axi_cut_intf #(
      .ADDR_WIDTH(AXI_ADDR_WIDTH),
      .DATA_WIDTH(AXI_DATA_WIDTH),
      .ID_WIDTH(AXI_ID_WIDTH),
      .USER_WIDTH(AXI_USER_WIDTH),
      .BYPASS(AXI_CUT_BYPASS)
  ) i_axi_cut (
      .clk_i (aclk),
      .rst_ni(aresetn),
      .in    (cpu_bus),
      .out   (tmp_bus)
  );

  `ASSIGN_XLNX_INTERFACE_FROM_ARIANE_STYLE_INPUTS(m_axi_cpu, tmp_bus)
endmodule
