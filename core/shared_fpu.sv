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

  // fpu payload which waits in a slot of the shared FPU. The hart which owns a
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

    // One waiting slot per hart. A transaction only ever waits in the slot of the hart
    // which issued it, which is what lets the token of a core be decided by that core's
    // own state: the room the other core has left says nothing about it, and nothing which
    // fpnew has to say about the next cycle enters the decision at all.
    fpu_payload slot_payload_q[NrHarts];  // the transaction which waits
    fpu_payload slot_payload_d[NrHarts];
    logic       [NrHarts-1:0] slot_v_q, slot_v_d;
    logic       [NrHarts-1:0] slot_live;  // its slot holds something its hart has not killed
    logic       [NrHarts-1:0] slot_pop;   // the wrapper took the transaction of this slot
    logic       [NrHarts-1:0] slot_push;  // a transaction of this hart is parked in its slot

    logic rr_q;  // core which goes first when both cores have something to present
    logic sel_core;  // hart whose transaction goes straight to the FPU
    logic sel_slot;  // hart whose transaction the FPU is offered out of its slot
    logic served_core;  // hart whose transaction the FPU took
    logic from_slot, from_new, fpu_in_valid;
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
    // Slots
    // ---------------------------------------------------------
    // The FPU takes one transaction per cycle, so of the transactions which arrive in one
    // cycle at most one goes straight through and the rest have to wait. Each hart has a
    // slot of its own for that, and a slot is only ever written with a transaction whose
    // core was given a token for it in the previous cycle (see below) - which is also what
    // keeps the two cores from ever needing the same slot in the same cycle.

    // The transaction waiting in a slot is killed by the flush of the hart it belongs to,
    // and by that flush only: the flush of the other hart leaves it in place, it is still
    // to be run. Nothing here has to find out which hart a transaction belongs to - every
    // one of them sits in the slot of its own hart.
    assign slot_live    = slot_v_q & ~flush_i;

    // A slot which holds something is offered first: its transaction has nowhere else to
    // go, and its core is not given a token while it is occupied. When both cores wait,
    // the pointer decides which of the two the wrapper is offered.
    assign from_slot    = |slot_live;
    assign sel_slot     = (slot_live[0] & slot_live[1]) ? rr_q : (slot_live[0] ? 1'b0 : 1'b1);

    // A fresh transaction of a core goes straight to the wrapper while no core waits; when
    // both cores issue at once, the pointer decides whose transaction that is.
    assign from_new     = ~from_slot & (req[0] | req[1]);
    assign sel_core     = (req[0] & req[1]) ? rr_q : (req[0] ? 1'b0 : 1'b1);

    // The FPU is only offered a transaction in a cycle in which it says it takes one, so
    // that a transaction is never left between the two halves of the handshake.
    assign fpu_in_valid = (from_slot | from_new) & internal_fpu_ready_o;

    // ---------------------------------------------------------
    // Next state of the slots
    // ---------------------------------------------------------
    // A slot keeps its transaction until the wrapper has taken it, and is filled by the
    // transaction of its own core which the wrapper did not take: the one which was
    // presented and refused, or the one which lost the round robin at the door.
    always_comb begin
      slot_v_d       = '0;
      slot_payload_d = slot_payload_q;
      for (int hart = 0; hart < int'(NrHarts); hart++) begin
        slot_pop[hart]  = fpu_in_valid & from_slot & (sel_slot == hart[0]);
        // straight through, or parked here for the FPU to come back to
        slot_push[hart] = req[hart] & ~(from_new & fpu_in_valid & (sel_core == hart[0]));
        slot_v_d[hart]  = (slot_live[hart] & ~slot_pop[hart]) | slot_push[hart];
        if (slot_push[hart]) slot_payload_d[hart] = new_payload[hart];
      end
    end

    // ---------------------------------------------------------
    // Tokens for the cores
    // ---------------------------------------------------------
    // A core which is given a token in this cycle presents its transaction in the next
    // one, and that transaction needs a place: the slot of its own hart, and no other. So
    // a core is given a token exactly when that slot is going to be empty. The decision
    // reads the registered slot, the registered ready of the wrapper and the flush of its
    // own hart. All the other core contributes to it is whose transaction the wrapper is
    // offered in this cycle - a handful of gates on two registered signals - and not, as it
    // used to be, what fpnew's input chain has to say about the cycle which follows.
    //
    // That is the reason the block is laid out this way. While the two cores shared a
    // single buffer, a token could only promise a place by asking the wrapper whether it
    // would take a transaction in the cycle which follows; that promise is the
    // combinational output of fpnew's input chain, so the flush of one core travelled
    // through the op group arbitration and the DIVSQRT handshake behind it before it
    // reached the issue stage and the scoreboard of the other one. Nothing is given up to
    // get rid of it: the FPU takes one transaction per cycle, so the second transaction of
    // a cycle waits in a slot either way - now in its own, which is also what keeps a core
    // whose slot is occupied from being granted a token at all.
    assign fpu_ready_o = CVA6Cfg.FpPresent ? ~slot_v_d : '0;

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

      if (from_slot) begin
        internal_fpu_fmt_i  = slot_payload_q[sel_slot].fpu_fmt_i;
        internal_fpu_rm_i   = slot_payload_q[sel_slot].fpu_rm_i;
        internal_fpu_frm_i  = slot_payload_q[sel_slot].fpu_frm_i;
        internal_fpu_prec_i = slot_payload_q[sel_slot].fpu_prec_i;
        fpu_data_mod        = slot_payload_q[sel_slot].fpu_data_mod;
      end else if (from_new) begin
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
    assign served_core = from_slot ? sel_slot : sel_core;

    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (~rst_ni) begin
        slot_v_q <= '0;
        rr_q     <= 1'b0;
        for (int hart = 0; hart < int'(NrHarts); hart++) slot_payload_q[hart] <= '0;
      end else begin
        slot_v_q <= slot_v_d;
        for (int hart = 0; hart < int'(NrHarts); hart++) slot_payload_q[hart] <= slot_payload_d[hart];
        // The core which was served last is the last one to be served again. The pointer
        // moves when the two cores did collide: either at the door of the FPU, where the
        // loser of the round robin is the one which ends up parked in its slot, or in the
        // slots, where both had something to present. Draining a single slot is not a
        // collision, and rotating then would put the pointer back where it stood and the
        // same core would lose every collision from then on.
        if (fpu_in_valid & ((from_new & req[0] & req[1]) | (from_slot & slot_live[0] & slot_live[1]))) begin
          rr_q <= ~served_core;
        end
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
