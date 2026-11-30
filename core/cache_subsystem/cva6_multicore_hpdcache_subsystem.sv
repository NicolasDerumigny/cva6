// Copyright 2026 Inria
//
// Licensed under the Solderpad Hardware Licence, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.0
// You may obtain a copy of the License at https://solderpad.org/licenses/
//
// Original Author: Nicolas Derumigny (nicolas.derumigny@inria.fr)

`include "hpdcache_typedef.svh"

module cva6_multicore_hpdcache_subsystem
//  Parameters
//  {{{
#(
    parameter config_pkg::cva6_cfg_t CVA6Cfg = config_pkg::cva6_cfg_empty,
    parameter type icache_req_t = logic,
    parameter type icache_rtrn_t = logic,
    //  Requests/responses of the memory ports of the pipeline, in the YPB
    //  protocol (one of each per hart)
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
    //  Identifiers of the memory interface.  The multicore top sets all three:
    //  it is the one which knows how many bits the NoC multiplexer leaves to a
    //  port.  MemIdWidth is the width HPDcache gives the identifiers of its
    //  memory requests; the shared data cache has the whole budget of its port,
    //  because the arbiter in front of it puts the reads and the writes on
    //  separate channels and needs no identifier of its own -- unlike the one of
    //  an instruction cache port, which tells the requests of its cache from its
    //  own with the most significant identifier.  MemTidWidth is the width of the
    //  thread id carrying such an identifier to the memory, and the routing table
    //  of the arbiter has one entry per value of it, so it bounds MemIdWidth.
    //  ICacheRdtxid is the first identifier the private instruction caches number
    //  their misses from, on the ports they have to themselves.
    parameter unsigned MemTidWidth = 3,
    parameter unsigned MemIdWidth = MemTidWidth,
    parameter unsigned ICacheRdtxid = (1 << MemIdWidth) - NrHarts - 1,
    // AXI types
    parameter type axi_ar_chan_t = logic,
    parameter type axi_aw_chan_t = logic,
    parameter type axi_w_chan_t = logic,
    parameter type axi_b_chan_t = logic,
    parameter type axi_r_chan_t = logic,
    parameter type noc_req_t = logic,
    parameter type noc_resp_t = logic
)
//  }}}

//  Ports
//  {{{
(
    // Subsystem Clock - SUBSYSTEM
    input logic clk_i,
    // Asynchronous reset active low - SUBSYSTEM
    input logic rst_ni,

    //  AXI port to upstream memory/peripherals
    //  {{{
    // noc request, can be AXI or OpenPiton - SUBSYSTEM
    output noc_req_t  noc_req_o,
    // noc response, can be AXI or OpenPiton - SUBSYSTEM
    input  noc_resp_t noc_resp_i,
    //  }}}

    //  I$
    //  {{{
    input logic [NrHarts-1:0] icache_miss_valid_i,
    output logic [NrHarts-1:0] icache_miss_ready_o,
    input icache_req_t [NrHarts-1:0] icache_miss_i,

    output logic [NrHarts-1:0] icache_miss_resp_valid_o,
    output icache_rtrn_t [NrHarts-1:0] icache_miss_resp_o,
    //   }}}

    //  D$
    //  {{{
    //    Cache management
    // Data cache enable - CSR_REGFILE
    input logic [NrHarts-1:0] dcache_enable_i,
    // Data cache flush - CONTROLLER
    input logic [NrHarts-1:0] dcache_flush_i,
    // Flush acknowledge - CONTROLLER
    output logic [NrHarts-1:0] dcache_flush_ack_o,
    // Load or store miss - PERF_COUNTERS
    output logic [NrHarts-1:0] dcache_miss_o,
    // Data cache scrubber enable - CSR_REGFILE
    input logic [NrHarts-1:0] dcache_scrub_enable_i,
    // Data cache scrubber period - CSR_REGFILE
    input logic [NrHarts-1:0][5:0] dcache_scrub_period_i,
    // Data cache scrubber cycle - CSR_REGFILE
    output logic [NrHarts-1:0] dcache_scrub_cycle_o,
    // Data cache data error corrected - CSR_REGFILE
    output logic [NrHarts-1:0] dcache_dat_cor_err_o,
    // Data cache data error detected but not corrected - CSR_REGFILE
    output logic [NrHarts-1:0] dcache_dat_unc_err_o,
    // Data cache tag error corrected - CSR_REGFILE
    output logic [NrHarts-1:0] dcache_dir_cor_err_o,
    // Data cache tag error detected but not corrected - CSR_REGFILE
    output logic [NrHarts-1:0] dcache_dir_unc_err_o,

    //  Memory ports of the harts, in the YPB protocol the pipeline speaks
    //  natively: the load, store/AMO, page table walker and Zcmt ports of each
    //  hart.  The wrapper adapts them to the requesters of the shared cache.
    // Load cache input request ports - EX_STAGE
    input  ypb_load_req_t     [NrHarts-1:0] ypb_load_req_i,
    // Load cache output response ports - EX_STAGE
    output ypb_load_rsp_t     [NrHarts-1:0] ypb_load_rsp_o,
    // Store cache input request ports - EX_STAGE
    input  ypb_store_req_t    [NrHarts-1:0] ypb_store_req_i,
    // Store cache output response ports - EX_STAGE
    output ypb_store_rsp_t    [NrHarts-1:0] ypb_store_rsp_o,
    // AMO input request ports - EX_STAGE
    input  ypb_amo_req_t      [NrHarts-1:0] ypb_amo_req_i,
    // AMO output response ports - EX_STAGE
    output ypb_amo_rsp_t      [NrHarts-1:0] ypb_amo_rsp_o,
    // MMU page table walker input request ports - MMU
    input  ypb_mmu_ptw_req_t  [NrHarts-1:0] ypb_mmu_ptw_req_i,
    // MMU page table walker output response ports - MMU
    output ypb_mmu_ptw_rsp_t  [NrHarts-1:0] ypb_mmu_ptw_rsp_o,
    // Zcmt input request ports - ID_STAGE
    input  ypb_zcmt_req_t     [NrHarts-1:0] ypb_zcmt_req_i,
    // Zcmt output response ports - ID_STAGE
    output ypb_zcmt_rsp_t     [NrHarts-1:0] ypb_zcmt_rsp_o,
    // Write buffer status to know if empty - EX_STAGE
    output logic [NrHarts-1:0] wbuffer_empty_o,
    // Write buffer status to know if not non idempotent - EX_STAGE
    output logic [NrHarts-1:0] wbuffer_not_ni_o,

    //  Hardware memory prefetcher configuration
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0]       hwpf_base_set_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_base_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_base_o,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0]       hwpf_param_set_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_param_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_param_o,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0]       hwpf_throttle_set_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    input  logic [NrHwPrefetchers-1:0][63:0] hwpf_throttle_i,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    output logic [NrHwPrefetchers-1:0][63:0] hwpf_throttle_o,
    // TO_BE_COMPLETED - TO_BE_COMPLETED
    output logic [               63:0]       hwpf_status_o
    //  }}}
);
  function int unsigned __minu(input int unsigned x, input int unsigned y);
    return x < y ? x : y;
  endfunction

  function int unsigned __maxu(input int unsigned x, input int unsigned y);
    return y < x ? x : y;
  endfunction

  //  D$ instantiation
  //  {{{

  //    Per hart, the four memory ports of the pipeline (see the interface
  //    adapters of cva6_multicore_hpdcache_wrapper, which numbers the requesters
  //    with __idx(class, hart) = class*NrHarts + hart):
  //    0: Load unit
  //    1: Store unit and AMO unit
  //    2: Page-Table Walker (PTW) of the MMU
  //    3: Zcmt (compressed jump/table) unit of the ID stage

  //    Last requester:
  //    NrHarts*NumPorts: Hardware Memory Prefetcher (hwpf) - currently not enabled
  localparam unsigned PORTS_PER_HART = NumPorts;
  localparam unsigned HPDCACHE_NREQUESTERS = (NrHarts * PORTS_PER_HART) + 1;  // +1: the mem prefetcher

  function automatic hpdcache_pkg::hpdcache_user_cfg_t hpdcacheSetConfig();
    hpdcache_pkg::hpdcache_user_cfg_t userCfg;
    userCfg.nRequesters = HPDCACHE_NREQUESTERS;
    userCfg.paWidth = CVA6Cfg.PLEN;
    userCfg.wordWidth = CVA6Cfg.XLEN;
    userCfg.sets = CVA6Cfg.DCACHE_NUM_WORDS;
    userCfg.ways = CVA6Cfg.DCACHE_SET_ASSOC;
    userCfg.clWords = CVA6Cfg.DCACHE_LINE_WIDTH / userCfg.wordWidth;
    userCfg.reqWords = 1;
    userCfg.reqTransIdWidth = CVA6Cfg.DcacheIdWidth;
    //  HPDcache routes the response of a request back to the requester whose
    //  identifier it is, so the width of the identifier must cover all of them
    userCfg.reqSrcIdWidth = __maxu(1, $clog2(userCfg.nRequesters));
    userCfg.victimSel = hpdcache_pkg::HPDCACHE_VICTIM_RANDOM;
    userCfg.dataWaysPerRamWord = __minu(CVA6Cfg.DCACHE_SET_ASSOC, 128 / CVA6Cfg.XLEN);
    userCfg.dataSetsPerRam = CVA6Cfg.DCACHE_NUM_WORDS;
    userCfg.accessWords = __maxu(CVA6Cfg.AxiDataWidth / userCfg.wordWidth, userCfg.reqWords);
    userCfg.mshrSets = CVA6Cfg.NrLoadBufEntries < 16 ? 1 : CVA6Cfg.NrLoadBufEntries / 2;
    userCfg.mshrWays = CVA6Cfg.NrLoadBufEntries < 16 ? CVA6Cfg.NrLoadBufEntries : 2;
    userCfg.mshrWaysPerRamWord = CVA6Cfg.NrLoadBufEntries < 16 ? CVA6Cfg.NrLoadBufEntries : 2;
    userCfg.mshrSetsPerRam = CVA6Cfg.NrLoadBufEntries < 16 ? 1 : CVA6Cfg.NrLoadBufEntries / 2;
    userCfg.mshrRamByteEnable = 1'b1;

    userCfg.mshrUseRegbank = (CVA6Cfg.NrLoadBufEntries < 16);
    userCfg.cbufEntries = CVA6Cfg.WtDcacheWbufDepth;
    userCfg.refillCoreRspFeedthrough = 1'b1;
    if (CVA6Cfg.MemSubsystem == config_pkg::MEM_HPDCACHE_L15) begin
      // OpenPiton needs a larger refill FIFO to store as many invalidations as in-flight requests (plus some extra to be safe)
      userCfg.refillFifoDepth = (userCfg.mshrSets * userCfg.mshrWays) + 10;
    end else begin
      userCfg.refillFifoDepth = 2 * (CVA6Cfg.DCACHE_LINE_WIDTH / CVA6Cfg.AxiDataWidth);
    end
    userCfg.wbufDirEntries = CVA6Cfg.WtDcacheWbufDepth;
    userCfg.wbufDataEntries = CVA6Cfg.WtDcacheWbufDepth;
    userCfg.wbufWords = 1;
    userCfg.wbufTimecntWidth = 3;
    userCfg.rtabEntries = 4;
    userCfg.flushEntries = CVA6Cfg.WtDcacheWbufDepth;  /*FIXME add additional CVA6 parameter*/
    userCfg.flushFifoDepth = CVA6Cfg.WtDcacheWbufDepth;  /*FIXME add additional CVA6 parameter*/
    userCfg.memAddrWidth = CVA6Cfg.AxiAddrWidth;
    userCfg.memIdWidth = MemIdWidth;
    userCfg.memDataWidth = CVA6Cfg.AxiDataWidth;
    userCfg.wtEn =
        (CVA6Cfg.CacheWritePolicy == config_pkg::CACHE_WT) ||
        (CVA6Cfg.CacheWritePolicy == config_pkg::CACHE_WT_WB);
    userCfg.wbEn =
        (CVA6Cfg.CacheWritePolicy == config_pkg::CACHE_WB) ||
        (CVA6Cfg.CacheWritePolicy == config_pkg::CACHE_WT_WB);
    userCfg.lowLatency = 1'b1;
    userCfg.eccEn = CVA6Cfg.DcacheEccEnable;
    userCfg.eccScrubberEn = CVA6Cfg.DcacheEccScrubberEnable;
    return userCfg;
  endfunction

  localparam hpdcache_pkg::hpdcache_user_cfg_t HPDCACHE_USER_CFG = hpdcacheSetConfig();
  localparam hpdcache_pkg::hpdcache_cfg_t HPDcacheCfg = hpdcache_pkg::hpdcacheBuildConfig(
      HPDCACHE_USER_CFG
  );

  `HPDCACHE_TYPEDEF_MEM_ATTR_T(hpdcache_mem_addr_t, hpdcache_mem_id_t, hpdcache_mem_data_t,
                               hpdcache_mem_be_t, HPDcacheCfg);
  `HPDCACHE_TYPEDEF_MEM_REQ_T(hpdcache_mem_req_t, hpdcache_mem_addr_t, hpdcache_mem_id_t);
  `HPDCACHE_TYPEDEF_MEM_RESP_R_T(hpdcache_mem_resp_r_t, hpdcache_mem_id_t, hpdcache_mem_data_t);
  `HPDCACHE_TYPEDEF_MEM_REQ_W_T(hpdcache_mem_req_w_t, hpdcache_mem_data_t, hpdcache_mem_be_t);
  `HPDCACHE_TYPEDEF_MEM_RESP_W_T(hpdcache_mem_resp_w_t, hpdcache_mem_id_t);

  `HPDCACHE_TYPEDEF_REQ_ATTR_T(hpdcache_req_offset_t, hpdcache_data_word_t, hpdcache_data_be_t,
                               hpdcache_req_data_t, hpdcache_req_be_t, hpdcache_req_sid_t,
                               hpdcache_req_tid_t, hpdcache_tag_t, HPDcacheCfg);
  `HPDCACHE_TYPEDEF_REQ_T(hpdcache_req_t, hpdcache_req_offset_t, hpdcache_req_data_t,
                          hpdcache_req_be_t, hpdcache_req_sid_t, hpdcache_req_tid_t,
                          hpdcache_tag_t);
  `HPDCACHE_TYPEDEF_RSP_T(hpdcache_rsp_t, hpdcache_req_data_t, hpdcache_req_sid_t,
                          hpdcache_req_tid_t);

  typedef logic [HPDcacheCfg.u.wbufTimecntWidth-1:0] hpdcache_wbuf_timecnt_t;
  typedef logic [HPDcacheCfg.nlineWidth-1:0] hpdcache_nline_t;

  logic                 dcache_read_ready;
  logic                 dcache_read_valid;
  hpdcache_mem_req_t    dcache_read;

  logic                 dcache_read_resp_ready;
  logic                 dcache_read_resp_valid;
  hpdcache_mem_resp_r_t dcache_read_resp;

  logic                 dcache_write_ready;
  logic                 dcache_write_valid;
  hpdcache_mem_req_t    dcache_write;

  logic                 dcache_write_data_ready;
  logic                 dcache_write_data_valid;
  hpdcache_mem_req_w_t  dcache_write_data;

  logic                 dcache_write_resp_ready;
  logic                 dcache_write_resp_valid;
  hpdcache_mem_resp_w_t dcache_write_resp;

  logic                 dcache_resp_read_inval;
  hpdcache_nline_t      dcache_resp_read_inval_nline;

  cva6_multicore_hpdcache_wrapper #(
      .CVA6Cfg                (CVA6Cfg),
      .HPDcacheCfg            (HPDcacheCfg),
      .ypb_store_req_t        (ypb_store_req_t),
      .ypb_store_rsp_t        (ypb_store_rsp_t),
      .ypb_amo_req_t          (ypb_amo_req_t),
      .ypb_amo_rsp_t          (ypb_amo_rsp_t),
      .ypb_load_req_t         (ypb_load_req_t),
      .ypb_load_rsp_t         (ypb_load_rsp_t),
      .ypb_mmu_ptw_req_t      (ypb_mmu_ptw_req_t),
      .ypb_mmu_ptw_rsp_t      (ypb_mmu_ptw_rsp_t),
      .ypb_zcmt_req_t         (ypb_zcmt_req_t),
      .ypb_zcmt_rsp_t         (ypb_zcmt_rsp_t),
      .NrHarts                (NrHarts),
      .NumPorts               (PORTS_PER_HART),
      .NrHwPrefetchers        (NrHwPrefetchers),
      .hpdcache_mem_addr_t    (hpdcache_mem_addr_t),
      .hpdcache_mem_id_t      (hpdcache_mem_id_t),
      .hpdcache_mem_data_t    (hpdcache_mem_data_t),
      .hpdcache_mem_be_t      (hpdcache_mem_be_t),
      .hpdcache_mem_req_t     (hpdcache_mem_req_t),
      .hpdcache_mem_req_w_t   (hpdcache_mem_req_w_t),
      .hpdcache_mem_resp_r_t  (hpdcache_mem_resp_r_t),
      .hpdcache_mem_resp_w_t  (hpdcache_mem_resp_w_t),
      .hpdcache_req_offset_t  (hpdcache_req_offset_t),
      .hpdcache_data_word_t   (hpdcache_data_word_t),
      .hpdcache_req_data_t    (hpdcache_req_data_t),
      .hpdcache_req_be_t      (hpdcache_req_be_t),
      .hpdcache_req_sid_t     (hpdcache_req_sid_t),
      .hpdcache_req_tid_t     (hpdcache_req_tid_t),
      .hpdcache_tag_t         (hpdcache_tag_t),
      .hpdcache_req_t         (hpdcache_req_t),
      .hpdcache_rsp_t         (hpdcache_rsp_t),
      .hpdcache_wbuf_timecnt_t(hpdcache_wbuf_timecnt_t),
      .hpdcache_data_be_t     (hpdcache_data_be_t)
  ) i_dcache (
      .clk_i (clk_i),
      .rst_ni(rst_ni),

      .dcache_enable_i   (dcache_enable_i),
      .dcache_flush_i    (dcache_flush_i),
      .dcache_flush_ack_o(dcache_flush_ack_o),
      .dcache_miss_o     (dcache_miss_o),

      .ypb_load_req_i (ypb_load_req_i),
      .ypb_load_rsp_o (ypb_load_rsp_o),
      .ypb_store_req_i(ypb_store_req_i),
      .ypb_store_rsp_o(ypb_store_rsp_o),
      .ypb_amo_req_i  (ypb_amo_req_i),
      .ypb_amo_rsp_o  (ypb_amo_rsp_o),
      .ypb_mmu_ptw_req_i(ypb_mmu_ptw_req_i),
      .ypb_mmu_ptw_rsp_o(ypb_mmu_ptw_rsp_o),
      .ypb_zcmt_req_i   (ypb_zcmt_req_i),
      .ypb_zcmt_rsp_o   (ypb_zcmt_rsp_o),

      .dcache_scrub_enable_i(dcache_scrub_enable_i),
      .dcache_scrub_period_i(dcache_scrub_period_i),
      .dcache_scrub_cycle_o (dcache_scrub_cycle_o),
      .dcache_dat_cor_err_o (dcache_dat_cor_err_o),
      .dcache_dat_unc_err_o (dcache_dat_unc_err_o),
      .dcache_dir_cor_err_o (dcache_dir_cor_err_o),
      .dcache_dir_unc_err_o (dcache_dir_unc_err_o),

      .wbuffer_empty_o (wbuffer_empty_o),
      .wbuffer_not_ni_o(wbuffer_not_ni_o),

      .hwpf_base_set_i(hwpf_base_set_i),
      .hwpf_base_i(hwpf_base_i),
      .hwpf_base_o(hwpf_base_o),
      .hwpf_param_set_i(hwpf_param_set_i),
      .hwpf_param_i(hwpf_param_i),
      .hwpf_param_o(hwpf_param_o),
      .hwpf_throttle_set_i(hwpf_throttle_set_i),
      .hwpf_throttle_i(hwpf_throttle_i),
      .hwpf_throttle_o(hwpf_throttle_o),
      .hwpf_status_o(hwpf_status_o),

      .dcache_mem_req_read_ready_i(dcache_read_ready),
      .dcache_mem_req_read_valid_o(dcache_read_valid),
      .dcache_mem_req_read_o      (dcache_read),

      .dcache_mem_resp_read_ready_o(dcache_read_resp_ready),
      .dcache_mem_resp_read_valid_i(dcache_read_resp_valid),
      .dcache_mem_resp_read_i      (dcache_read_resp),

      .dcache_mem_resp_read_inval_i(dcache_resp_read_inval),
      .dcache_mem_resp_read_inval_nline_i(dcache_resp_read_inval_nline),

      .dcache_mem_req_write_ready_i(dcache_write_ready),
      .dcache_mem_req_write_valid_o(dcache_write_valid),
      .dcache_mem_req_write_o      (dcache_write),

      .dcache_mem_req_write_data_ready_i(dcache_write_data_ready),
      .dcache_mem_req_write_data_valid_o(dcache_write_data_valid),
      .dcache_mem_req_write_data_o      (dcache_write_data),

      .dcache_mem_resp_write_ready_o(dcache_write_resp_ready),
      .dcache_mem_resp_write_valid_i(dcache_write_resp_valid),
      .dcache_mem_resp_write_i      (dcache_write_resp)
  );

  hpdcache_mem_id_t [NrHarts-1:0] icache_miss_id;
  generate
    for (genvar HartId = 0; HartId < NrHarts; HartId++) begin : gen_icache_miss_id
      assign icache_miss_id[HartId] = hpdcache_mem_id_t'(ICacheRdtxid + HartId);
    end
  endgenerate


  //  AXI arbiter instantiation
  //  {{{
  cva6_multicore_hpdcache_subsystem_axi_arbiter #(
      .CVA6Cfg(CVA6Cfg),
      .hpdcache_mem_id_t(hpdcache_mem_id_t),
      .hpdcache_mem_req_t(hpdcache_mem_req_t),
      .hpdcache_mem_req_w_t(hpdcache_mem_req_w_t),
      .hpdcache_mem_resp_r_t(hpdcache_mem_resp_r_t),
      .hpdcache_mem_resp_w_t(hpdcache_mem_resp_w_t),
      .icache_req_t(icache_req_t),
      .icache_rtrn_t(icache_rtrn_t),
      .MemTidWidth(MemTidWidth),

      .NrHarts(NrHarts),

      .AxiAddrWidth(CVA6Cfg.AxiAddrWidth),
      .AxiDataWidth(CVA6Cfg.AxiDataWidth),
      .AxiIdWidth(CVA6Cfg.AxiIdWidth),
      .AxiUserWidth(CVA6Cfg.AxiUserWidth),
      .axi_ar_chan_t(axi_ar_chan_t),
      .axi_aw_chan_t(axi_aw_chan_t),
      .axi_w_chan_t(axi_w_chan_t),
      .axi_b_chan_t(axi_b_chan_t),
      .axi_r_chan_t(axi_r_chan_t),
      .axi_req_t(noc_req_t),
      .axi_rsp_t(noc_resp_t)
  ) i_axi_arbiter (
      .clk_i,
      .rst_ni,

      .icache_miss_valid_i(icache_miss_valid_i),
      .icache_miss_ready_o(icache_miss_ready_o),
      .icache_miss_i      (icache_miss_i),
      .icache_miss_id_i   (icache_miss_id),

      .icache_miss_resp_valid_o(icache_miss_resp_valid_o),
      .icache_miss_resp_o      (icache_miss_resp_o),

      .dcache_read_ready_o(dcache_read_ready),
      .dcache_read_valid_i(dcache_read_valid),
      .dcache_read_i      (dcache_read),

      .dcache_read_resp_ready_i(dcache_read_resp_ready),
      .dcache_read_resp_valid_o(dcache_read_resp_valid),
      .dcache_read_resp_o      (dcache_read_resp),

      .dcache_write_ready_o(dcache_write_ready),
      .dcache_write_valid_i(dcache_write_valid),
      .dcache_write_i      (dcache_write),

      .dcache_write_data_ready_o(dcache_write_data_ready),
      .dcache_write_data_valid_i(dcache_write_data_valid),
      .dcache_write_data_i      (dcache_write_data),

      .dcache_write_resp_ready_i(dcache_write_resp_ready),
      .dcache_write_resp_valid_o(dcache_write_resp_valid),
      .dcache_write_resp_o      (dcache_write_resp),

      .axi_req_o (noc_req_o),
      .axi_resp_i(noc_resp_i)
  );
  //  }}}

  // AXI NoC doesn't support invalidations
  assign dcache_resp_read_inval = 0;
  assign dcache_resp_read_inval_nline = '0;

  //  Assertions
  //  {{{
  //  pragma translate_off
  initial begin : initial_assertions
    assert (HPDcacheCfg.u.reqSrcIdWidth >= $clog2(HPDcacheCfg.u.nRequesters))
    else $fatal(1, "HPDCACHE_REQ_SRC_ID_WIDTH is not wide enough");
    assert (MemIdWidth <= CVA6Cfg.AxiIdWidth)
    else $fatal(1, "MemIdWidth shall be less or equal to the AxiIdWidth");
    // Check that there is enough space for:
    //  - D$ refills (ids [0, mshrSets*mshrWays-1])
    //  - I$ misses ([ICacheRdtxid, ICacheRdtxid+NrHarts-1])
    //  - bypass
    assert (((1 << MemIdWidth) - NrHarts - 1) >=
            HPDcacheCfg.u.mshrSets * HPDcacheCfg.u.mshrWays)
    else $fatal(1, "MemIdWidth shall allow to uniquely identify all D$ and I$ miss requests");
    assert (MemIdWidth >= $clog2(HPDcacheCfg.u.wbufDirEntries))
    else $fatal(1, "MemIdWidth shall allow to uniquely identify all D$ write requests");
    // The routing table of the arbiter has one entry per value of the
    // identifiers, so an identifier wider than MemTidWidth could not be routed
    assert (MemIdWidth <= MemTidWidth)
    else $fatal(1, "MemIdWidth shall not exceed MemTidWidth");
  end
  //  pragma translate_on
  //  }}}

endmodule : cva6_multicore_hpdcache_subsystem
