module shared_fpu
  import ariane_pkg::*;
#(
    parameter config_pkg::cva6_cfg_t CVA6Cfg = config_pkg::cva6_cfg_empty,
    parameter type exception_t = logic,
    parameter type fu_data_t = logic,
    parameter unsigned NrHarts = 1
) (
    input logic clk_i,
    input logic rst_ni,

    input logic     [NrHarts-1:0]                           flush_i,
    input logic     [NrHarts-1:0][CVA6Cfg.NrIssuePorts-1:0] fpu_valid_i,
    input fu_data_t [NrHarts-1:0]                           fu_data_i,
    input logic     [NrHarts-1:0][                     1:0] fpu_fmt_i,
    input logic     [NrHarts-1:0][                     2:0] fpu_rm_i,
    input logic     [NrHarts-1:0][                     2:0] fpu_frm_i,
    input logic     [NrHarts-1:0][                     6:0] fpu_prec_i,

    output logic [NrHarts-1:0][CVA6Cfg.TRANS_ID_BITS-1:0] fpu_trans_id_o,
    output logic [NrHarts-1:0][CVA6Cfg.XLEN-1:0] result_o,

    output exception_t [NrHarts-1:0] fpu_exception_o,
    output logic       [NrHarts-1:0] fpu_ready_o,
    output logic       [NrHarts-1:0] fpu_valid_o,
    output logic       [NrHarts-1:0] fpu_early_valid_o
);

  // fu_data with an extra bit in id
  typedef struct packed {
    fu_t                            fu;
    fu_op                           operation;
    logic [CVA6Cfg.XLEN-1:0]        operand_a;
    logic [CVA6Cfg.XLEN-1:0]        operand_b;
    logic [CVA6Cfg.XLEN-1:0]        imm;
    logic [CVA6Cfg.TRANS_ID_BITS:0] trans_id;
  } fu_data_sf_t;

  // fpu payload which waits in the buffer of the shared FPU. The hart which owns a
  // transaction is not stored separately: it travels with the transaction, in the most
  // significant bit of its tag, which is also what the FPU uses to tell the harts apart.
  typedef struct packed {
    logic [1:0]  fpu_fmt_i;
    logic [2:0]  fpu_rm_i;
    logic [2:0]  fpu_frm_i;
    logic [6:0]  fpu_prec_i;
    fu_data_sf_t fpu_data_mod;
  } fpu_payload;

  logic                                   internal_flush_i;
  logic       [ CVA6Cfg.NrIssuePorts-1:0] internal_fpu_valid_i;
  fu_data_t   [ CVA6Cfg.NrIssuePorts-1:0] internal_fu_data_i;
  logic       [                      1:0] internal_fpu_fmt_i;
  logic       [                      2:0] internal_fpu_rm_i;
  logic       [                      2:0] internal_fpu_frm_i;
  logic       [                      6:0] internal_fpu_prec_i;

  logic       [CVA6Cfg.TRANS_ID_BITS-1:0] internal_fpu_trans_id_o;
  logic       [         CVA6Cfg.XLEN-1:0] internal_result_o;
  exception_t                             internal_fpu_exception_o;
  logic                                   internal_fpu_ready_o;
  logic                                   internal_fpu_valid_o;
  logic                                   internal_fpu_early_valid_o;

  if (NrHarts == unsigned'(1)) begin : gen_single_core_fpu
    assign internal_flush_i = flush_i[0];
    assign internal_fpu_valid_i = fpu_valid_i[0];
    assign internal_fu_data_i = fu_data_i[0];
    assign internal_fpu_fmt_i = fpu_fmt_i[0];
    assign internal_fpu_rm_i = fpu_rm_i[0];
    assign internal_fpu_frm_i = fpu_frm_i[0];
    assign internal_fpu_prec_i = fpu_prec_i[0];

    logic fpu_valid;
    logic [CVA6Cfg.TRANS_ID_BITS-1:0] fpu_trans_id;
    logic [CVA6Cfg.XLEN-1:0] fpu_result;

    if (CVA6Cfg.FpPresent) begin : fpu_active_block
      fu_data_t fpu_data;
      always_comb begin
        fpu_data = '0;
        if (internal_fpu_valid_i[0]) begin
          fpu_data = internal_fu_data_i[0];
        end else if (CVA6Cfg.SuperscalarEn && internal_fpu_valid_i[1]) begin
          fpu_data = internal_fu_data_i[1];
        end
      end
      fpu_wrap #(
          .CVA6Cfg(CVA6Cfg),
          .exception_t(exception_t),
          .fu_data_t(fu_data_t)
      ) fpu_i (
          .clk_i,
          .rst_ni,
          .flush_i(internal_flush_i),
          .fpu_valid_i(|internal_fpu_valid_i),
          .fpu_ready_o(internal_fpu_ready_o),
          .fu_data_i(fpu_data),
          .fpu_fmt_i(internal_fpu_fmt_i),
          .fpu_rm_i(internal_fpu_rm_i),
          .fpu_frm_i(internal_fpu_frm_i),
          .fpu_prec_i(internal_fpu_prec_i),
          .fpu_trans_id_o(fpu_trans_id),
          .result_o(fpu_result),
          .fpu_valid_o(fpu_valid),
          .fpu_exception_o(internal_fpu_exception_o),
          .fpu_early_valid_o(internal_fpu_early_valid_o)
      );
    end else begin : no_fpu_gen
      assign fpu_result                 = '0;
      assign fpu_valid                  = '0;
      assign fpu_trans_id               = '0;
      assign internal_fpu_ready_o       = '0;
      assign internal_fpu_exception_o   = '0;
      assign internal_fpu_early_valid_o = '0;
    end
    if (CVA6Cfg.FpPresent) begin
      assign internal_fpu_valid_o = fpu_valid;
      assign internal_result_o = fpu_result;
      assign internal_fpu_trans_id_o = fpu_trans_id;
    end else begin
      assign internal_fpu_valid_o = '0;
      assign internal_result_o = '0;
      assign internal_fpu_trans_id_o = '0;
    end

    assign fpu_trans_id_o[0] = internal_fpu_trans_id_o;
    assign result_o[0] = internal_result_o;
    assign fpu_exception_o[0] = internal_fpu_exception_o;
    assign fpu_ready_o[0] = internal_fpu_ready_o;
    assign fpu_valid_o[0] = internal_fpu_valid_o;
    assign fpu_early_valid_o[0] = internal_fpu_early_valid_o;

  end else begin : gen_multicore_shared_fpu
    // ---------------------------------------------------------
    // Declarations
    // ---------------------------------------------------------
    logic [NrHarts-1:0] req;  // a transaction is waiting at the inputs
    fpu_payload new_payload[NrHarts];

    fpu_payload buf_payload_q;  // the transaction which waits
    logic buf_valid_q;
    fpu_payload buf_payload_d;
    logic buf_valid_d;

    logic rr_q;  // core which goes first when both cores issue in the same cycle
    logic buf_core;  // hart which owns the transaction which waits
    logic buf_live;  // ... and its core has not flushed it away
    logic sel_core;  // hart whose transaction goes straight to the FPU
    logic served_core;  // hart whose transaction the FPU took
    logic sel_buf, sel_new, fpu_in_valid;
    logic room_one, room_both, token_core;

    logic                                  internal_fpu_ready_next_o;
    logic                                  fpu_valid_mod;
    logic        [CVA6Cfg.TRANS_ID_BITS:0] fpu_trans_id_mod;
    logic        [       CVA6Cfg.XLEN-1:0] fpu_result_mod;
    logic        [CVA6Cfg.TRANS_ID_BITS:0] fpu_early_trans_id_mod;
    fu_data_sf_t                           fpu_data_mod;

    // ---------------------------------------------------------
    // Transactions coming from the cores
    // ---------------------------------------------------------
    // The tag of a transaction gets one more bit, the hart which issued it: the FPU is
    // shared, and it tells the harts apart by that bit alone - which is why the shared FPU
    // serves at most two harts, as fpnew_pkg::HART_BITS says.
    always_comb begin
      req = '0;
      for (int hart = 0; hart < int'(NrHarts); hart++) begin
        // A transaction issued by a core which is flushing is dropped: the core discards
        // the instruction behind it and issues it again once it resumes.
        req[hart]                                = fpu_valid_i[hart][0] & ~flush_i[hart];
        new_payload[hart]                        = '0;
        new_payload[hart].fpu_fmt_i              = fpu_fmt_i[hart];
        new_payload[hart].fpu_rm_i               = fpu_rm_i[hart];
        new_payload[hart].fpu_frm_i              = fpu_frm_i[hart];
        new_payload[hart].fpu_prec_i             = fpu_prec_i[hart];
        new_payload[hart].fpu_data_mod.fu        = fu_data_i[hart].fu;
        new_payload[hart].fpu_data_mod.operation = fu_data_i[hart].operation;
        new_payload[hart].fpu_data_mod.operand_a = fu_data_i[hart].operand_a;
        new_payload[hart].fpu_data_mod.operand_b = fu_data_i[hart].operand_b;
        new_payload[hart].fpu_data_mod.imm       = fu_data_i[hart].imm;
        new_payload[hart].fpu_data_mod.trans_id  = {hart[0], fu_data_i[hart].trans_id};
      end
    end

    // ---------------------------------------------------------
    // Buffer
    // ---------------------------------------------------------
    // The FPU takes one transaction per cycle, so of the transactions which arrive in one
    // cycle at most one has to wait: the one which is not the fpu_in_valid that is presented
    // then. A single entry is hence enough, and it is only ever written with a transaction
    // whose core was given a token for it in the previous cycle (see below).

    // The transaction waiting in the buffer is killed by the flush of its own core, and by
    // that one only: the flush of the other core leaves it in place, it is still to be run.
    assign buf_core     = buf_payload_q.fpu_data_mod.trans_id[CVA6Cfg.TRANS_ID_BITS];
    assign buf_live     = buf_valid_q & ~flush_i[buf_core];

    // The core whose transaction goes straight to the FPU when both cores issue at once
    assign sel_core     = (req[0] & req[1]) ? rr_q : (req[0] ? 1'b0 : 1'b1);

    // The buffer goes first when it holds something: it has nowhere else to go, and a core
    // cannot issue again while its own transaction waits there.
    assign sel_buf      = buf_live;
    assign sel_new      = ~buf_live & (req[0] | req[1]);
    // The FPU is only offered a transaction in a cycle in which it says it takes one, so
    // that a transaction is never left between the two halves of the handshake.
    assign fpu_in_valid = (sel_buf | sel_new) & internal_fpu_ready_o;

    // ---------------------------------------------------------
    // Next state of the buffer
    // ---------------------------------------------------------
    always_comb begin
      buf_payload_d = buf_payload_q;

      if (buf_live) begin
        // The transaction which waits is presented to the FPU: it stays until it is taken,
        // and once it is gone an incoming transaction may take its place.
        if (fpu_in_valid) begin
          buf_valid_d   = req[0] | req[1];
          buf_payload_d = req[0] ? new_payload[0] : new_payload[1];
        end else begin
          buf_valid_d = 1'b1;
        end
      end else if (sel_new) begin
        // A transaction from a core goes straight to the FPU. The transaction of the other
        // core, if there is one, waits here. A transaction which the FPU does not take comes
        // back here as well, and then it is alone: both cores are only given a token when the
        // FPU is ready for one of the two (see the tokens below).
        if (fpu_in_valid) begin
          buf_valid_d   = req[0] & req[1];
          buf_payload_d = rr_q ? new_payload[0] : new_payload[1];
        end else begin
          buf_valid_d   = 1'b1;
          buf_payload_d = new_payload[sel_core];
        end
      end else begin
        // Nothing waiting, nothing arriving: the buffer is empty, killed transactions
        // included.
        buf_valid_d = 1'b0;
      end
    end

    // ---------------------------------------------------------
    // Tokens for the cores
    // ---------------------------------------------------------
    // A core which is given a token in this cycle issues its transaction in the next one,
    // and we have to make room for it then. Room is the buffer, or the FPU taking the
    // transaction as we present it - which is only known one cycle ahead through the ready
    // the wrapper announces. Both cores may be given a token in the same cycle only when
    // one of the two transactions can go to the FPU right away and the buffer is free to
    // keep the other one; otherwise a single core is given a token, and the one which is
    // already issuing gets it, so that a lone core keeps running one transaction per cycle.
    assign room_one  = ~buf_valid_d;
    assign room_both = room_one & internal_fpu_ready_next_o;

    always_comb begin
      // The core which is issuing gets the token, so that a lone core keeps its one
      // transaction per cycle; when both are, or neither is, the round-robin decides.
      if (req[0] & ~req[1]) begin
        token_core = 1'b0;
      end else if (req[1] & ~req[0]) begin
        token_core = 1'b1;
      end else begin
        token_core = rr_q;
      end
    end

    assign fpu_ready_o[0] = CVA6Cfg.FpPresent & room_one & (room_both | ~token_core);
    assign fpu_ready_o[1] = CVA6Cfg.FpPresent & room_one & (room_both | token_core);

    // ---------------------------------------------------------
    // Transaction offered to the FPU
    // ---------------------------------------------------------
    always_comb begin
      internal_fpu_valid_i = '0;
      internal_fpu_fmt_i   = '0;
      internal_fpu_rm_i    = '0;
      internal_fpu_frm_i   = '0;
      internal_fpu_prec_i  = '0;
      fpu_data_mod         = '0;

      if (sel_buf) begin
        internal_fpu_fmt_i  = buf_payload_q.fpu_fmt_i;
        internal_fpu_rm_i   = buf_payload_q.fpu_rm_i;
        internal_fpu_frm_i  = buf_payload_q.fpu_frm_i;
        internal_fpu_prec_i = buf_payload_q.fpu_prec_i;
        fpu_data_mod        = buf_payload_q.fpu_data_mod;
      end else if (sel_new) begin
        internal_fpu_fmt_i  = new_payload[sel_core].fpu_fmt_i;
        internal_fpu_rm_i   = new_payload[sel_core].fpu_rm_i;
        internal_fpu_frm_i  = new_payload[sel_core].fpu_frm_i;
        internal_fpu_prec_i = new_payload[sel_core].fpu_prec_i;
        fpu_data_mod        = new_payload[sel_core].fpu_data_mod;
      end

      internal_fpu_valid_i[0] = fpu_in_valid;
    end

    // ---------------------------------------------------------
    // Sequential logic
    // ---------------------------------------------------------
    assign served_core = sel_buf ? buf_core : sel_core;

    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (~rst_ni) begin
        buf_valid_q   <= 1'b0;
        buf_payload_q <= '0;
        rr_q          <= 1'b0;
      end else begin
        buf_valid_q   <= buf_valid_d;
        buf_payload_q <= buf_payload_d;
        // The core which was served last is the last one to be served again. The pointer
        // moves only when the two cores did collide and the transaction which went straight
        // to the FPU was the one taken: draining the buffer is not a collision, and the
        // transaction it holds is always the loser of the collision which parked it, so
        // rotating then would put the pointer back where it stood and the same core would
        // lose every collision from then on.
        if (fpu_in_valid & sel_new & req[0] & req[1]) rr_q <= ~served_core;
      end
    end

    // ---------------------------------------------------------
    // Shared FPU Instantiation
    // ---------------------------------------------------------
    if (CVA6Cfg.FpPresent) begin : fpu_active_block
      fpu_multicore_wrap #(
          .CVA6Cfg     (CVA6Cfg),
          .exception_t (exception_t),
          .fu_data_sf_t(fu_data_sf_t),
          .NrHarts     (NrHarts)
      ) fpu_i (
          .clk_i,
          .rst_ni,
          .flush_i(flush_i),
          .fpu_valid_i(|internal_fpu_valid_i),
          .fpu_ready_o(internal_fpu_ready_o),
          .fpu_ready_next_o(internal_fpu_ready_next_o),
          .fu_data_i(fpu_data_mod),
          .fpu_fmt_i(internal_fpu_fmt_i),
          .fpu_rm_i(internal_fpu_rm_i),
          .fpu_frm_i(internal_fpu_frm_i),
          .fpu_prec_i(internal_fpu_prec_i),
          .fpu_trans_id_o(fpu_trans_id_mod),
          .result_o(fpu_result_mod),
          .fpu_valid_o(fpu_valid_mod),
          .fpu_exception_o(internal_fpu_exception_o),
          .fpu_early_valid_o(internal_fpu_early_valid_o),
          .fpu_early_trans_id_o(fpu_early_trans_id_mod)
      );
    end else begin : no_fpu_gen
      assign fpu_result_mod             = '0;
      assign fpu_valid_mod              = '0;
      assign fpu_trans_id_mod           = '0;
      assign internal_fpu_ready_o       = '0;
      assign internal_fpu_ready_next_o  = '0;
      assign internal_fpu_exception_o   = '0;
      assign internal_fpu_early_valid_o = '0;
      assign fpu_early_trans_id_mod     = '0;
    end

    if (CVA6Cfg.FpPresent) begin
      assign internal_fpu_valid_o = fpu_valid_mod;
      assign internal_result_o    = fpu_result_mod;
    end else begin
      assign internal_fpu_valid_o = '0;
      assign internal_result_o    = '0;
    end

    // ---------------------------------------------------------
    // Output Routing Logic
    // ---------------------------------------------------------
    // The FPU knows which hart a transaction belongs to and drops it itself when that hart
    // flushes, so a transaction which was killed never comes out of it. What the flush finds
    // already on its way out is still presented for the cycle the flush arrives in, and is
    // dropped here: the core which flushes has discarded the instruction behind it.
    logic current_trans_core;
    logic early_trans_core;
    assign current_trans_core = fpu_trans_id_mod[CVA6Cfg.TRANS_ID_BITS];
    assign early_trans_core   = fpu_early_trans_id_mod[CVA6Cfg.TRANS_ID_BITS];

    logic fpu_out_live;
    logic fpu_early_live;
    assign fpu_out_live   = internal_fpu_valid_o & ~flush_i[current_trans_core];
    assign fpu_early_live = internal_fpu_early_valid_o & ~flush_i[early_trans_core];

    always_comb begin
      // 1. Default assignments to prevent latches
      fpu_early_valid_o = '0;
      fpu_valid_o       = '0;
      fpu_trans_id_o    = '0;
      result_o          = '0;
      fpu_exception_o   = '0;

      // 2. Cycle T-1 Routing: Early Valid
      // Triggered by the internal FPU's early valid: it tells the core which write-back
      // port will be taken by the result arriving in the next cycle.
      if (fpu_early_live) begin
        fpu_early_valid_o[early_trans_core] = 1'b1;
      end

      // 3. Cycle T Routing: Payload and Valid
      // Taken straight out of the FPU, one cycle after the early valid above
      if (fpu_out_live) begin
        if (~current_trans_core) begin
          fpu_valid_o[0]     = 1'b1;
          fpu_trans_id_o[0]  = fpu_trans_id_mod[CVA6Cfg.TRANS_ID_BITS-1:0];
          result_o[0]        = internal_result_o;
          fpu_exception_o[0] = internal_fpu_exception_o;
        end else begin
          fpu_valid_o[1]     = 1'b1;
          fpu_trans_id_o[1]  = fpu_trans_id_mod[CVA6Cfg.TRANS_ID_BITS-1:0];
          result_o[1]        = internal_result_o;
          fpu_exception_o[1] = internal_fpu_exception_o;
        end
      end
    end
  end
endmodule
