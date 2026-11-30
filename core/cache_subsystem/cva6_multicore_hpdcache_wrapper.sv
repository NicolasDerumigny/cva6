// Copyright 2023 Commissariat a l'Energie Atomique et aux Energies
//                Alternatives (CEA)
//
// Licensed under the Solderpad Hardware License, Version 2.1 (the “License”);
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Authors: Cesar Fuguet
// Date: February, 2023
// Description: Wrapper for the Core-V High-Performance L1 data cache (CV-HPDcache)

`include "hpdcache_typedef.svh"

module cva6_multicore_hpdcache_wrapper
//  Parameters
//  {{{
#(
    parameter config_pkg::cva6_cfg_t CVA6Cfg = config_pkg::cva6_cfg_empty,
    parameter hpdcache_pkg::hpdcache_cfg_t HPDcacheCfg = '0,
    parameter type ypb_store_req_t = logic,
    parameter type ypb_store_rsp_t = logic,
    parameter type ypb_amo_req_t = logic,
    parameter type ypb_amo_rsp_t = logic,
    parameter type ypb_load_req_t = logic,
    parameter type ypb_load_rsp_t = logic,
    parameter type ypb_mmu_ptw_req_t = logic,
    parameter type ypb_mmu_ptw_rsp_t = logic,
    parameter type ypb_zcmt_req_t = logic,
    parameter type ypb_zcmt_rsp_t = logic,
    parameter unsigned NrHarts = 1,
    //  Requesters the shared L1d has per hart: the load port, the store/AMO
    //  port, the page table walker port and the Zcmt port
    parameter unsigned NumPorts = 4,
    parameter unsigned NrHwPrefetchers = 4,

    parameter type hpdcache_mem_addr_t = logic,
    parameter type hpdcache_mem_id_t = logic,
    parameter type hpdcache_mem_data_t = logic,
    parameter type hpdcache_mem_be_t = logic,
    parameter type hpdcache_mem_req_t = logic,
    parameter type hpdcache_mem_req_w_t = logic,
    parameter type hpdcache_mem_resp_r_t = logic,
    parameter type hpdcache_mem_resp_w_t = logic,
    parameter type hpdcache_req_offset_t = logic,
    parameter type hpdcache_data_word_t = logic,
    parameter type hpdcache_req_data_t = logic,
    parameter type hpdcache_req_be_t = logic,
    parameter type hpdcache_req_sid_t = logic,
    parameter type hpdcache_req_tid_t = logic,
    parameter type hpdcache_tag_t = logic,
    parameter type hpdcache_req_t = logic,
    parameter type hpdcache_rsp_t = logic,
    parameter type hpdcache_wbuf_timecnt_t = logic,
    parameter type hpdcache_data_be_t = logic,

    localparam type hpdcache_nline_t = logic [HPDcacheCfg.nlineWidth-1:0]
)
//  }}}

//  Ports
//  {{{
(

    // Subsystem Clock - SUBSYSTEM
    input logic clk_i,
    // Asynchronous reset active low - SUBSYSTEM
    input logic rst_ni,

    //  D$
    //  {{{
    //    Cache management
    // Data cache enable - CSR_REGFILE
    input  logic [NrHarts-1:0] dcache_enable_i,
    // Data cache flush - CONTROLLER
    input  logic [NrHarts-1:0] dcache_flush_i,
    // Flush acknowledge - CONTROLLER
    output logic [NrHarts-1:0] dcache_flush_ack_o,
    // Load or store miss - PERF_COUNTERS
    output logic [NrHarts-1:0] dcache_miss_o,

    //  Memory ports of the harts, in the YPB protocol the pipeline speaks
    //  natively.  Each hart has four of them -- load, store, AMO, page table
    //  walker, Zcmt -- and each becomes one requester of the shared cache,
    //  numbered __idx(class, hart) below.
    // Load cache input request/response ports - EX_STAGE
    input  ypb_load_req_t     [NrHarts-1:0] ypb_load_req_i,
    output ypb_load_rsp_t     [NrHarts-1:0] ypb_load_rsp_o,
    // Store cache input request/response ports - EX_STAGE
    input  ypb_store_req_t    [NrHarts-1:0] ypb_store_req_i,
    output ypb_store_rsp_t    [NrHarts-1:0] ypb_store_rsp_o,
    // AMO request/response ports - EX_STAGE
    input  ypb_amo_req_t      [NrHarts-1:0] ypb_amo_req_i,
    output ypb_amo_rsp_t      [NrHarts-1:0] ypb_amo_rsp_o,
    // MMU page table walker request/response ports - MMU
    input  ypb_mmu_ptw_req_t  [NrHarts-1:0] ypb_mmu_ptw_req_i,
    output ypb_mmu_ptw_rsp_t  [NrHarts-1:0] ypb_mmu_ptw_rsp_o,
    // Zcmt request/response ports - ID_STAGE
    input  ypb_zcmt_req_t     [NrHarts-1:0] ypb_zcmt_req_i,
    output ypb_zcmt_rsp_t     [NrHarts-1:0] ypb_zcmt_rsp_o,
    // Write buffer status - EX_STAGE
    output logic                  [NrHarts-1:0]               wbuffer_empty_o,
    output logic                  [NrHarts-1:0]               wbuffer_not_ni_o,
    // Data cache scrubber enable - CSR_REGFILE
    input  logic                  [NrHarts-1:0]               dcache_scrub_enable_i,
    // Data cache scrubber period - CSR_REGFILE
    input  logic                  [5:0] [NrHarts-1:0]         dcache_scrub_period_i,
    // Data cache scrub cycle - CSR_REGFILE
    output logic                  [NrHarts-1:0]               dcache_scrub_cycle_o,
    // Data cache data error corrected - CSR_REGFILE
    output logic                  [NrHarts-1:0]               dcache_dat_cor_err_o,
    // Data cache data error detected but not corrected - CSR_REGFILE
    output logic                  [NrHarts-1:0]               dcache_dat_unc_err_o,
    // Data cache tag error corrected - CSR_REGFILE
    output logic                  [NrHarts-1:0]               dcache_dir_cor_err_o,
    // Data cache tag error detected but not corrected - CSR_REGFILE
    output logic                  [NrHarts-1:0]               dcache_dir_unc_err_o,

    //  Hardware memory prefetcher configuration
    input  logic [NrHwPrefetchers-1:0]       hwpf_base_set_i,
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_base_i,
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_base_o,
    input  logic [NrHwPrefetchers-1:0]       hwpf_param_set_i,
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_param_i,
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_param_o,
    input  logic [NrHwPrefetchers-1:0]       hwpf_throttle_set_i,
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_throttle_i,
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_throttle_o,
    output logic [               63:0]       hwpf_status_o,

    input  logic              dcache_mem_req_read_ready_i,
    output logic              dcache_mem_req_read_valid_o,
    output hpdcache_mem_req_t dcache_mem_req_read_o,

    output logic                 dcache_mem_resp_read_ready_o,
    input  logic                 dcache_mem_resp_read_valid_i,
    input  hpdcache_mem_resp_r_t dcache_mem_resp_read_i,

    input logic            dcache_mem_resp_read_inval_i,
    input hpdcache_nline_t dcache_mem_resp_read_inval_nline_i,

    input  logic              dcache_mem_req_write_ready_i,
    output logic              dcache_mem_req_write_valid_o,
    output hpdcache_mem_req_t dcache_mem_req_write_o,

    input  logic                dcache_mem_req_write_data_ready_i,
    output logic                dcache_mem_req_write_data_valid_o,
    output hpdcache_mem_req_w_t dcache_mem_req_write_data_o,

    output logic                 dcache_mem_resp_write_ready_o,
    input  logic                 dcache_mem_resp_write_valid_i,
    input  hpdcache_mem_resp_w_t dcache_mem_resp_write_i
);

  localparam unsigned HPDCACHE_NREQUESTERS = HPDcacheCfg.u.nRequesters;
  function automatic int unsigned __idx(input int unsigned i, input int unsigned j);
    return i * NrHarts + j;
  endfunction

  typedef logic [63:0] hwpf_stride_param_t;

  logic                        dcache_req_valid[HPDCACHE_NREQUESTERS];
  logic                        dcache_req_ready[HPDCACHE_NREQUESTERS];
  hpdcache_req_t               dcache_req      [HPDCACHE_NREQUESTERS];
  logic                        dcache_req_abort[HPDCACHE_NREQUESTERS];
  hpdcache_tag_t               dcache_req_tag  [HPDCACHE_NREQUESTERS];
  hpdcache_pkg::hpdcache_pma_t dcache_req_pma  [HPDCACHE_NREQUESTERS];
  logic                        dcache_rsp_valid[HPDCACHE_NREQUESTERS];
  hpdcache_rsp_t               dcache_rsp      [HPDCACHE_NREQUESTERS];
  logic dcache_read_miss, dcache_write_miss;

  logic                                   [        NrHarts-1:0][1:0] snoop_valid;
  logic                                   [        NrHarts-1:0][1:0] snoop_abort;
  hpdcache_req_offset_t                   [        NrHarts-1:0][1:0] snoop_addr_offset;
  hpdcache_tag_t                          [        NrHarts-1:0][1:0] snoop_addr_tag;
  logic                                   [        NrHarts-1:0][1:0] snoop_phys_indexed;

  hwpf_stride_pkg::hwpf_stride_throttle_t [NrHwPrefetchers-1:0]      hwpf_throttle_in;
  hwpf_stride_pkg::hwpf_stride_throttle_t [NrHwPrefetchers-1:0]      hwpf_throttle_out;

  // I/O aggregated signals
  logic                                                              dcache_enable;
  logic                                                              dcache_flush;
  logic                                                              dcache_miss;
  logic                                                              wbuffer_empty;
  logic                                                              wbuffer_not_ni;

  // D$ scrubber / ECC error events (the shared D$ reports a single event bus,
  // broadcast to all harts)
  logic                                                              dcache_scrub_cycle;
  logic                                                              dcache_dat_cor_err;
  logic                                                              dcache_dat_unc_err;
  logic                                                              dcache_dir_cor_err;
  logic                                                              dcache_dir_unc_err;

  assign dcache_enable = &dcache_enable_i;
  assign dcache_flush  = |dcache_flush_i;

  generate
    for (genvar HartId = 0; HartId < NrHarts; HartId++) begin : gen_per_hart_cache_signals
      assign dcache_miss_o[HartId] = dcache_miss;
      assign wbuffer_empty_o[HartId] = wbuffer_empty;
      assign wbuffer_not_ni_o[HartId] = wbuffer_not_ni;
      assign dcache_scrub_cycle_o[HartId] = dcache_scrub_cycle;
      assign dcache_dat_cor_err_o[HartId] = dcache_dat_cor_err;
      assign dcache_dat_unc_err_o[HartId] = dcache_dat_unc_err;
      assign dcache_dir_cor_err_o[HartId] = dcache_dir_cor_err;
      assign dcache_dir_unc_err_o[HartId] = dcache_dir_unc_err;
    end
  endgenerate

  //  Every hart reaches the shared D$ through four requesters of its own, the
  //  same four main's cva6_hpdcache_wrapper gives a single core: a load port, a
  //  store/AMO port, and, when they are configured, a MMU page table walker and
  //  a Zcmt port.  They are all main's cva6_hpdcache_if_adapter, which turns the
  //  YPB requests of the pipeline into requests of the hpdcache; the source id
  //  must be the index of the requester, since the cache routes the response
  //  back with it.
  localparam int unsigned LOAD_INDEX = 0;
  localparam int unsigned STORE_AMO_INDEX = 1;
  localparam int unsigned MMU_PTW_INDEX = 2;
  localparam int unsigned ZCMT_INDEX = 3;

  generate
    for (genvar HartId = 0; HartId < NrHarts; HartId++) begin : gen_cva6_hpdcache_core_if_adapter
      cva6_hpdcache_if_adapter #(
          .CVA6Cfg              (CVA6Cfg),
          .HPDcacheCfg          (HPDcacheCfg),
          .hpdcache_tag_t       (hpdcache_tag_t),
          .hpdcache_req_offset_t(hpdcache_req_offset_t),
          .hpdcache_req_sid_t   (hpdcache_req_sid_t),
          .hpdcache_req_t       (hpdcache_req_t),
          .hpdcache_rsp_t       (hpdcache_rsp_t),
          .ypb_store_req_t      (ypb_store_req_t),
          .ypb_store_rsp_t      (ypb_store_rsp_t),
          .ypb_amo_req_t        (ypb_amo_req_t),
          .ypb_amo_rsp_t        (ypb_amo_rsp_t),
          .ypb_load_req_t       (ypb_load_req_t),
          .ypb_load_rsp_t       (ypb_load_rsp_t),
          .ypb_mmu_ptw_req_t    (ypb_mmu_ptw_req_t),
          .ypb_mmu_ptw_rsp_t    (ypb_mmu_ptw_rsp_t),
          .ypb_zcmt_req_t       (ypb_zcmt_req_t),
          .ypb_zcmt_rsp_t       (ypb_zcmt_rsp_t),
          .InvalidateOnFlush    (1'b0),
          .IsLoadPort           (1'b1),
          .IsMmuPtwPort         (1'b0),
          .IsZcmtPort           (1'b0)
      ) i_cva6_hpdcache_load_if_adapter (
          .clk_i,
          .rst_ni,

          .hpdcache_req_sid_i(hpdcache_req_sid_t'(__idx(LOAD_INDEX, HartId))),

          .ypb_store_req_i  ('0),
          .ypb_store_rsp_o  (  /* unused */),
          .ypb_amo_req_i    ('0),
          .ypb_amo_rsp_o    (  /* unused */),
          .ypb_load_req_i   (ypb_load_req_i[HartId]),
          .ypb_load_rsp_o   (ypb_load_rsp_o[HartId]),
          .ypb_mmu_ptw_req_i('0),
          .ypb_mmu_ptw_rsp_o(  /* unused */),
          .ypb_zcmt_req_i   ('0),
          .ypb_zcmt_rsp_o   (  /* unused */),

          .cva6_dcache_flush_i    (1'b0),
          .cva6_dcache_flush_ack_o(  /* unused */),

          .hpdcache_req_valid_o(dcache_req_valid[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_req_ready_i(dcache_req_ready[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_req_o      (dcache_req[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_req_abort_o(dcache_req_abort[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_req_tag_o  (dcache_req_tag[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_req_pma_o  (dcache_req_pma[__idx(LOAD_INDEX, HartId)]),

          .hpdcache_rsp_valid_i(dcache_rsp_valid[__idx(LOAD_INDEX, HartId)]),
          .hpdcache_rsp_i      (dcache_rsp[__idx(LOAD_INDEX, HartId)])
      );

      cva6_hpdcache_if_adapter #(
          .CVA6Cfg              (CVA6Cfg),
          .HPDcacheCfg          (HPDcacheCfg),
          .hpdcache_tag_t       (hpdcache_tag_t),
          .hpdcache_req_offset_t(hpdcache_req_offset_t),
          .hpdcache_req_sid_t   (hpdcache_req_sid_t),
          .hpdcache_req_t       (hpdcache_req_t),
          .hpdcache_rsp_t       (hpdcache_rsp_t),
          .ypb_store_req_t      (ypb_store_req_t),
          .ypb_store_rsp_t      (ypb_store_rsp_t),
          .ypb_amo_req_t        (ypb_amo_req_t),
          .ypb_amo_rsp_t        (ypb_amo_rsp_t),
          .ypb_load_req_t       (ypb_load_req_t),
          .ypb_load_rsp_t       (ypb_load_rsp_t),
          .ypb_mmu_ptw_req_t    (ypb_mmu_ptw_req_t),
          .ypb_mmu_ptw_rsp_t    (ypb_mmu_ptw_rsp_t),
          .ypb_zcmt_req_t       (ypb_zcmt_req_t),
          .ypb_zcmt_rsp_t       (ypb_zcmt_rsp_t),
          .InvalidateOnFlush    (CVA6Cfg.DcacheInvalidateOnFlush),
          .IsLoadPort           (1'b0),
          .IsMmuPtwPort         (1'b0),
          .IsZcmtPort           (1'b0)
      ) i_cva6_hpdcache_store_amo_if_adapter (
          .clk_i,
          .rst_ni,

          .hpdcache_req_sid_i(hpdcache_req_sid_t'(__idx(STORE_AMO_INDEX, HartId))),

          .ypb_store_req_i  (ypb_store_req_i[HartId]),
          .ypb_store_rsp_o  (ypb_store_rsp_o[HartId]),
          .ypb_amo_req_i    (ypb_amo_req_i[HartId]),
          .ypb_amo_rsp_o    (ypb_amo_rsp_o[HartId]),
          .ypb_load_req_i   ('0),
          .ypb_load_rsp_o   (  /* unused */),
          .ypb_mmu_ptw_req_i('0),
          .ypb_mmu_ptw_rsp_o(  /* unused */),
          .ypb_zcmt_req_i   ('0),
          .ypb_zcmt_rsp_o   (  /* unused */),

          .cva6_dcache_flush_i    (dcache_flush_i[HartId]),
          .cva6_dcache_flush_ack_o(dcache_flush_ack_o[HartId]),

          .hpdcache_req_valid_o(dcache_req_valid[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_req_ready_i(dcache_req_ready[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_req_o      (dcache_req[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_req_abort_o(dcache_req_abort[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_req_tag_o  (dcache_req_tag[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_req_pma_o  (dcache_req_pma[__idx(STORE_AMO_INDEX, HartId)]),

          .hpdcache_rsp_valid_i(dcache_rsp_valid[__idx(STORE_AMO_INDEX, HartId)]),
          .hpdcache_rsp_i      (dcache_rsp[__idx(STORE_AMO_INDEX, HartId)])
      );

      if (CVA6Cfg.MmuPresent) begin : gen_cva6_hpdcache_mmu_ptw_if_adapter
        cva6_hpdcache_if_adapter #(
            .CVA6Cfg              (CVA6Cfg),
            .HPDcacheCfg          (HPDcacheCfg),
            .hpdcache_tag_t       (hpdcache_tag_t),
            .hpdcache_req_offset_t(hpdcache_req_offset_t),
            .hpdcache_req_sid_t   (hpdcache_req_sid_t),
            .hpdcache_req_t       (hpdcache_req_t),
            .hpdcache_rsp_t       (hpdcache_rsp_t),
            .ypb_store_req_t      (ypb_store_req_t),
            .ypb_store_rsp_t      (ypb_store_rsp_t),
            .ypb_amo_req_t        (ypb_amo_req_t),
            .ypb_amo_rsp_t        (ypb_amo_rsp_t),
            .ypb_load_req_t       (ypb_load_req_t),
            .ypb_load_rsp_t       (ypb_load_rsp_t),
            .ypb_mmu_ptw_req_t    (ypb_mmu_ptw_req_t),
            .ypb_mmu_ptw_rsp_t    (ypb_mmu_ptw_rsp_t),
            .ypb_zcmt_req_t       (ypb_zcmt_req_t),
            .ypb_zcmt_rsp_t       (ypb_zcmt_rsp_t),
            .InvalidateOnFlush    (1'b0),
            .IsLoadPort           (1'b0),
            .IsMmuPtwPort         (1'b1),
            .IsZcmtPort           (1'b0)
        ) i_cva6_hpdcache_mmu_ptw_if_adapter (
            .clk_i,
            .rst_ni,

            .hpdcache_req_sid_i(hpdcache_req_sid_t'(__idx(MMU_PTW_INDEX, HartId))),

            .ypb_store_req_i  ('0),
            .ypb_store_rsp_o  (  /* unused */),
            .ypb_amo_req_i    ('0),
            .ypb_amo_rsp_o    (  /* unused */),
            .ypb_load_req_i   ('0),
            .ypb_load_rsp_o   (  /* unused */),
            .ypb_mmu_ptw_req_i(ypb_mmu_ptw_req_i[HartId]),
            .ypb_mmu_ptw_rsp_o(ypb_mmu_ptw_rsp_o[HartId]),
            .ypb_zcmt_req_i   ('0),
            .ypb_zcmt_rsp_o   (  /* unused */),

            .cva6_dcache_flush_i    (1'b0),
            .cva6_dcache_flush_ack_o(  /* unused */),

            .hpdcache_req_valid_o(dcache_req_valid[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_req_ready_i(dcache_req_ready[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_req_o      (dcache_req[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_req_abort_o(dcache_req_abort[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_req_tag_o  (dcache_req_tag[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_req_pma_o  (dcache_req_pma[__idx(MMU_PTW_INDEX, HartId)]),

            .hpdcache_rsp_valid_i(dcache_rsp_valid[__idx(MMU_PTW_INDEX, HartId)]),
            .hpdcache_rsp_i      (dcache_rsp[__idx(MMU_PTW_INDEX, HartId)])
        );
      end else begin : gen_cva6_hpdcache_no_mmu_ptw
        assign dcache_req_valid[__idx(MMU_PTW_INDEX, HartId)] = 1'b0;
        assign dcache_req_abort[__idx(MMU_PTW_INDEX, HartId)] = 1'b0;
        assign dcache_req[__idx(MMU_PTW_INDEX, HartId)] = '0;
        assign dcache_req_tag[__idx(MMU_PTW_INDEX, HartId)] = '0;
        assign dcache_req_pma[__idx(MMU_PTW_INDEX, HartId)] = '0;
      end

      if (CVA6Cfg.RVZCMT) begin : gen_cva6_hpdcache_zcmt_if_adapter
        cva6_hpdcache_if_adapter #(
            .CVA6Cfg              (CVA6Cfg),
            .HPDcacheCfg          (HPDcacheCfg),
            .hpdcache_tag_t       (hpdcache_tag_t),
            .hpdcache_req_offset_t(hpdcache_req_offset_t),
            .hpdcache_req_sid_t   (hpdcache_req_sid_t),
            .hpdcache_req_t       (hpdcache_req_t),
            .hpdcache_rsp_t       (hpdcache_rsp_t),
            .ypb_store_req_t      (ypb_store_req_t),
            .ypb_store_rsp_t      (ypb_store_rsp_t),
            .ypb_amo_req_t        (ypb_amo_req_t),
            .ypb_amo_rsp_t        (ypb_amo_rsp_t),
            .ypb_load_req_t       (ypb_load_req_t),
            .ypb_load_rsp_t       (ypb_load_rsp_t),
            .ypb_mmu_ptw_req_t    (ypb_mmu_ptw_req_t),
            .ypb_mmu_ptw_rsp_t    (ypb_mmu_ptw_rsp_t),
            .ypb_zcmt_req_t       (ypb_zcmt_req_t),
            .ypb_zcmt_rsp_t       (ypb_zcmt_rsp_t),
            .InvalidateOnFlush    (1'b0),
            .IsLoadPort           (1'b0),
            .IsMmuPtwPort         (1'b0),
            .IsZcmtPort           (1'b1)
        ) i_cva6_hpdcache_zcmt_if_adapter (
            .clk_i,
            .rst_ni,

            .hpdcache_req_sid_i(hpdcache_req_sid_t'(__idx(ZCMT_INDEX, HartId))),

            .ypb_store_req_i  ('0),
            .ypb_store_rsp_o  (  /* unused */),
            .ypb_amo_req_i    ('0),
            .ypb_amo_rsp_o    (  /* unused */),
            .ypb_load_req_i   ('0),
            .ypb_load_rsp_o   (  /* unused */),
            .ypb_mmu_ptw_req_i('0),
            .ypb_mmu_ptw_rsp_o(  /* unused */),
            .ypb_zcmt_req_i   (ypb_zcmt_req_i[HartId]),
            .ypb_zcmt_rsp_o   (ypb_zcmt_rsp_o[HartId]),

            .cva6_dcache_flush_i    (1'b0),
            .cva6_dcache_flush_ack_o(  /* unused */),

            .hpdcache_req_valid_o(dcache_req_valid[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_req_ready_i(dcache_req_ready[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_req_o      (dcache_req[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_req_abort_o(dcache_req_abort[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_req_tag_o  (dcache_req_tag[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_req_pma_o  (dcache_req_pma[__idx(ZCMT_INDEX, HartId)]),

            .hpdcache_rsp_valid_i(dcache_rsp_valid[__idx(ZCMT_INDEX, HartId)]),
            .hpdcache_rsp_i      (dcache_rsp[__idx(ZCMT_INDEX, HartId)])
        );
      end else begin : gen_cva6_hpdcache_no_zcmt
        assign dcache_req_valid[__idx(ZCMT_INDEX, HartId)] = 1'b0;
        assign dcache_req_abort[__idx(ZCMT_INDEX, HartId)] = 1'b0;
        assign dcache_req[__idx(ZCMT_INDEX, HartId)] = '0;
        assign dcache_req_tag[__idx(ZCMT_INDEX, HartId)] = '0;
        assign dcache_req_pma[__idx(ZCMT_INDEX, HartId)] = '0;
      end

      //  Snoop load port
      assign snoop_valid[HartId][0] = dcache_req_valid[__idx(LOAD_INDEX, HartId)] &
                                      dcache_req_ready[__idx(LOAD_INDEX, HartId)];
      assign snoop_abort[HartId][0] = dcache_req_abort[__idx(LOAD_INDEX, HartId)];
      assign snoop_addr_offset[HartId][0] = dcache_req[__idx(LOAD_INDEX, HartId)].addr_offset;
      assign snoop_addr_tag[HartId][0] = dcache_req_tag[__idx(LOAD_INDEX, HartId)];
      assign snoop_phys_indexed[HartId][0] = dcache_req[__idx(LOAD_INDEX, HartId)].phys_indexed;

      //  Snoop Store/AMO port
      assign snoop_valid[HartId][1] = dcache_req_valid[__idx(STORE_AMO_INDEX, HartId)] &
                                      dcache_req_ready[__idx(STORE_AMO_INDEX, HartId)];
      assign snoop_abort[HartId][1] = dcache_req_abort[__idx(STORE_AMO_INDEX, HartId)];
      assign snoop_addr_offset[HartId][1] = dcache_req[__idx(STORE_AMO_INDEX, HartId)].addr_offset;
      assign snoop_addr_tag[HartId][1] = dcache_req_tag[__idx(STORE_AMO_INDEX, HartId)];
      assign snoop_phys_indexed[HartId][1] = dcache_req[__idx(STORE_AMO_INDEX, HartId)].phys_indexed;
    end
  endgenerate

  //  The hardware prefetcher requester is reserved by nRequesters but its
  //  instance below is commented out: its slot of the request bus has to be
  //  driven all the same, since an undriven requester would feed X into the
  //  arbiter of the cache, which grants the requesters one at a time.
  assign dcache_req_valid[HPDCACHE_NREQUESTERS-1] = 1'b0;
  assign dcache_req_abort[HPDCACHE_NREQUESTERS-1] = 1'b0;
  assign dcache_req[HPDCACHE_NREQUESTERS-1] = '0;
  assign dcache_req_tag[HPDCACHE_NREQUESTERS-1] = '0;
  assign dcache_req_pma[HPDCACHE_NREQUESTERS-1] = '0;

  generate
    for (genvar h = 0; h < NrHwPrefetchers; h++) begin : gen_hwpf_throttle
      assign hwpf_throttle_in[h] = hwpf_stride_pkg::hwpf_stride_throttle_t'(hwpf_throttle_i[h]);
      assign hwpf_throttle_o[h]  = hwpf_stride_pkg::hwpf_stride_param_t'(hwpf_throttle_out[h]);
    end
  endgenerate

  /*
  * Prefetcher is currently disabled
  */
  /*
  hwpf_stride_wrapper #(
      .HPDcacheCfg          (HPDcacheCfg),
      .NUM_HW_PREFETCH      (NrHwPrefetchers),
      .NUM_SNOOP_PORTS      (NrHarts * 2),
      .hpdcache_tag_t       (hpdcache_tag_t),
      .hpdcache_req_offset_t(hpdcache_req_offset_t),
      .hpdcache_req_data_t  (hpdcache_req_data_t),
      .hpdcache_req_be_t    (hpdcache_req_be_t),
      .hpdcache_req_sid_t   (hpdcache_req_sid_t),
      .hpdcache_req_tid_t   (hpdcache_req_tid_t),
      .hpdcache_req_t       (hpdcache_req_t),
      .hpdcache_rsp_t       (hpdcache_rsp_t)
  ) i_hwpf_stride_wrapper (
      .clk_i,
      .rst_ni,

      .hwpf_stride_base_set_i    (hwpf_base_set_i),
      .hwpf_stride_base_i        (hwpf_base_i),
      .hwpf_stride_base_o        (hwpf_base_o),
      .hwpf_stride_param_set_i   (hwpf_param_set_i),
      .hwpf_stride_param_i       (hwpf_param_i),
      .hwpf_stride_param_o       (hwpf_param_o),
      .hwpf_stride_throttle_set_i(hwpf_throttle_set_i),
      .hwpf_stride_throttle_i    (hwpf_throttle_in),
      .hwpf_stride_throttle_o    (hwpf_throttle_out),
      .hwpf_stride_status_o      (hwpf_status_o),

      .snoop_valid_i       (snoop_valid),
      .snoop_abort_i       (snoop_abort),
      .snoop_addr_offset_i (snoop_addr_offset),
      .snoop_addr_tag_i    (snoop_addr_tag),
      .snoop_phys_indexed_i(snoop_phys_indexed),

      .hpdcache_req_sid_i(hpdcache_req_sid_t'(HPDCACHE_NREQUESTERS - 1)),

      .hpdcache_req_valid_o(dcache_req_valid[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_req_ready_i(dcache_req_ready[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_req_o      (dcache_req[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_req_abort_o(dcache_req_abort[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_req_tag_o  (dcache_req_tag[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_req_pma_o  (dcache_req_pma[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_rsp_valid_i(dcache_rsp_valid[HPDCACHE_NREQUESTERS-1]),
      .hpdcache_rsp_i      (dcache_rsp[HPDCACHE_NREQUESTERS-1])
  );
  */

  hpdcache #(
      .HPDcacheCfg          (HPDcacheCfg),
      .wbuf_timecnt_t       (hpdcache_wbuf_timecnt_t),
      .hpdcache_tag_t       (hpdcache_tag_t),
      .hpdcache_data_word_t (hpdcache_data_word_t),
      .hpdcache_data_be_t   (hpdcache_data_be_t),
      .hpdcache_req_offset_t(hpdcache_req_offset_t),
      .hpdcache_req_data_t  (hpdcache_req_data_t),
      .hpdcache_req_be_t    (hpdcache_req_be_t),
      .hpdcache_req_sid_t   (hpdcache_req_sid_t),
      .hpdcache_req_tid_t   (hpdcache_req_tid_t),
      .hpdcache_req_t       (hpdcache_req_t),
      .hpdcache_rsp_t       (hpdcache_rsp_t),
      .hpdcache_mem_addr_t  (hpdcache_mem_addr_t),
      .hpdcache_mem_id_t    (hpdcache_mem_id_t),
      .hpdcache_mem_data_t  (hpdcache_mem_data_t),
      .hpdcache_mem_be_t    (hpdcache_mem_be_t),
      .hpdcache_mem_req_t   (hpdcache_mem_req_t),
      .hpdcache_mem_req_w_t (hpdcache_mem_req_w_t),
      .hpdcache_mem_resp_r_t(hpdcache_mem_resp_r_t),
      .hpdcache_mem_resp_w_t(hpdcache_mem_resp_w_t)
  ) i_hpdcache (
      .clk_i,
      .rst_ni,

      .wbuf_flush_i(dcache_flush),

      .core_req_valid_i(dcache_req_valid),
      .core_req_ready_o(dcache_req_ready),
      .core_req_i      (dcache_req),
      .core_req_abort_i(dcache_req_abort),
      .core_req_tag_i  (dcache_req_tag),
      .core_req_pma_i  (dcache_req_pma),

      .core_rsp_valid_o(dcache_rsp_valid),
      .core_rsp_o      (dcache_rsp),

      .mem_req_read_ready_i(dcache_mem_req_read_ready_i),
      .mem_req_read_valid_o(dcache_mem_req_read_valid_o),
      .mem_req_read_o      (dcache_mem_req_read_o),

      .mem_resp_read_ready_o(dcache_mem_resp_read_ready_o),
      .mem_resp_read_valid_i(dcache_mem_resp_read_valid_i),
      .mem_resp_read_i      (dcache_mem_resp_read_i),

      .mem_resp_read_inval_i      (dcache_mem_resp_read_inval_i),
      .mem_resp_read_inval_nline_i(dcache_mem_resp_read_inval_nline_i),

      .mem_req_write_ready_i(dcache_mem_req_write_ready_i),
      .mem_req_write_valid_o(dcache_mem_req_write_valid_o),
      .mem_req_write_o      (dcache_mem_req_write_o),

      .mem_req_write_data_ready_i(dcache_mem_req_write_data_ready_i),
      .mem_req_write_data_valid_o(dcache_mem_req_write_data_valid_o),
      .mem_req_write_data_o      (dcache_mem_req_write_data_o),

      .mem_resp_write_ready_o(dcache_mem_resp_write_ready_o),
      .mem_resp_write_valid_i(dcache_mem_resp_write_valid_i),
      .mem_resp_write_i      (dcache_mem_resp_write_i),

      .evt_cache_write_miss_o (dcache_write_miss),
      .evt_cache_read_miss_o  (dcache_read_miss),
      .evt_cache_dir_unc_err_o(dcache_dir_unc_err),
      .evt_cache_dir_cor_err_o(dcache_dir_cor_err),
      .evt_cache_dat_unc_err_o(dcache_dat_unc_err),
      .evt_cache_dat_cor_err_o(dcache_dat_cor_err),
      .evt_scrub_complete_o   (dcache_scrub_cycle),
      .evt_uncached_req_o     (  /* unused */),
      .evt_cmo_req_o          (  /* unused */),
      .evt_write_req_o        (  /* unused */),
      .evt_read_req_o         (  /* unused */),
      .evt_prefetch_req_o     (  /* unused */),
      .evt_req_on_hold_o      (  /* unused */),
      .evt_rtab_rollback_o    (  /* unused */),
      .evt_stall_refill_o     (  /* unused */),
      .evt_stall_o            (  /* unused */),

      .wbuf_empty_o(wbuffer_empty),

      .cfg_enable_i                       (dcache_enable),
      .cfg_wbuf_threshold_i               (3'd2),
      .cfg_wbuf_reset_timecnt_on_write_i  (1'b1),
      .cfg_wbuf_sequential_waw_i          (1'b0),
      .cfg_wbuf_inhibit_write_coalescing_i(1'b0),
      .cfg_prefetch_updt_plru_i           (1'b1),
      .cfg_error_on_cacheable_amo_i       (1'b0),
      .cfg_rtab_single_entry_i            (1'b0),
      .cfg_default_wb_i                   (1'b0),
      // The scrubber is shared between all harts: enable it if any hart enables
      // it and use the period of the first hart
      .cfg_scrub_enable_i                 (|dcache_scrub_enable_i),
      .cfg_scrub_period_i                 (dcache_scrub_period_i[0]),
      .cfg_scrub_restart_i                (1'b0)
  );

  assign dcache_miss = dcache_read_miss, wbuffer_not_ni = wbuffer_empty;
  //  }}}

endmodule : cva6_multicore_hpdcache_wrapper
