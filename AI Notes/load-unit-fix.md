# load-unit-fix.md — notes for the next agent working on this fork

Handoff notes from the dual-core HPDCACHE_WT load-unit work.

**Status: the fix described here is NOT in the tree.** `core/load_unit.sv` is
upstream's file at the revision the fork's base took it from (the pre-YPB-refactor
load unit): no `WAIT_GNT_FLUSH` state, `ldbuf_flushed_q` instead of `ldbuf_discard_q`,
and none of the assertions of §2 and §8. The fork's version -- the four defects gone,
eighty-odd lines rewritten, six assertions added -- passed the multicore regression and
is recorded on the board traces below, then was reverted so that the pipeline leaves
carry upstream's content. §2 and §8 are its specification: the shape of the patch is
fully determined there, and it can be written again from this note. The benches of §5
and §6 are still in the tree and pass on either version, so they do not tell you which
load unit you are looking at -- check for `WAIT_GNT_FLUSH` if it matters.

The board ran the fixed load unit, so the functional part was done. The observability
probes have since been **removed from the RTL** (§4), so what remains is coverage, the
value-regression gap described in §6, and some harness rough edges that will bite you
again.

Read this before touching `core/load_unit.sv`: most of the traps below are not obvious from the
code alone, and several were learned by running simulations, not by reading.

---

## 1. Scope and ground rules

- **Scope**: the Xilinx FPGA block-design flow (not the non-BD / hybrid flow), HPDCache multicore
  configuration, 2 harts. Config traced from `config/target/fpga_linux_zcu104/rtl_cfg_pkg.sv`.
- This is a **custom fork**: do not search online for "the dual-core CVA6 bug". The issue is
  specific to this fork's geometry and to the arbiter contract; solve it by reading the RTL.
- The user handles the tcl / Vivado side. You only check or correct the RTL. The probe ports are
  gone (§4); if they are ever re-added they must be **fixed widths** so they can become
  block-design ports (ILA friendly).
- The user is happy to help (board access, re-runs). Ask rather than guess when a claim needs the
  board or a long simulation.

---

## 2. The bug and the fix

What follows is the defect and the patch which removes it. The patch is **not
applied** (status box, and §11): `core/load_unit.sv` in the tree is upstream's file.
It is a **fork-only defect, with nothing to
adopt from upstream**: main's load unit is the post-YPB one, which presents a
request as `ypb_load_req_o.preq` and abandons it with an explicit
`ypb_load_req_o.kill_req` instead of dropping a `data_req` it had already asserted,
and whose adapter answers with the two-phase `vgnt`/`pgnt` of
`core/cache_subsystem/cva6_hpdcache_if_adapter.sv`. Upstream neither has the bug nor
carries a fix for it -- it moved the LSU onto a protocol where the contract cannot be
broken -- and its `core/load_unit.sv` is as unadoptable here as the other pipeline
leaves, since it drives the YPB ports the base-era `ex_stage` and
`load_store_unit` do not have. Four distinct defects:

1. **Flush drops a presented-but-not-accepted request.** `WAIT_FLUSH` with `data_req = 0` breaks
   the arbiter contract ("once `valid == 1` it stays valid until `ready`"), so the abort applies
   to whatever request passes stage 0 later instead of the one the LSU actually presented.
   Fixed by `WAIT_GNT_FLUSH`: hold until acceptance, then assert `kill_req` in the second cycle,
   then `IDLE`. Deadlock-free because `need_rsp = 1` on the load port. No arbiter change needed.
2. **`ldbuf_r` consumes a response for a slot the LSU never allocated** → stale `trans_id_o` →
   phantom writeback.
3. **The kill was only honoured in the same cycle as the response**, so a later response for a
   killed slot was written back.
4. **Flush raised the discard flag on every slot, including free ones.** A flag on a free slot can
   never be cleared (no response will come to free it), so the next load allocated there is
   silently dropped and the LSU hangs. This is what caused the boot deadlock on the board.

Key invariants that the fix encodes (keep them, they are the reason it works):

- `ldbuf_w` **must still fire for a killed request** — it reserves the slot. Gating `ldbuf_w` with
  `!flushing` is wrong; that was tried and rejected.
- The kill applies to the slot recorded in the **previous** cycle (`ldbuf_last_id_q`, guarded by
  `ldbuf_w_q`), never to the slot being allocated in the same cycle, because the abort is evaluated
  in stage 1 for the request that passed stage 0 in the previous cycle. A kill presented with
  `ldbuf_w_q = 0` is a legitimate no-op.
- The per-slot flag must not be cleared for a killed slot, and it is cleared only at allocation.
- Flush raises the flag only on **outstanding** slots (`|= ldbuf_valid_d`).
- The cache answers an aborted request in stage 1 (`hpdcache_ctrl_pe.sv:456`), so the abort
  response can arrive in the **same cycle** as the abort; the kill writer skips a slot freed in the
  same cycle.
- In `rvalid_output`, the **exception branch must not be gated by the same-cycle kill term**: in
  `SEND_TAG` the kill we present this cycle *is* this exception, and its response comes in the same
  cycle, so gating it prevents the fault from ever retiring while the slot is freed by that same
  response → the instruction stays in the load queue forever → hang. (This was not a bug in the
  parent commit; it was introduced by an intermediate version of the fix.)
- `sdtrig_load_cancel_i` was the only contract violation. It is now restructured: the FSM case runs
  first, the trigger only clears `translation_req_o` / `pop_ld_o`, and a unified kill block handles
  `flush_i | sdtrig_load_cancel_i`.
- The assertions in the `pragma translate_off` block encode these invariants: `rvalid_slot`,
  `kill_slot`, `kill_not_on_new_slot`, `flag_on_outstanding`, `free_slot_no_flag`,
  `exception_in_send_tag_retires` (plus the three pre-existing address-offset checks). They are
  `$fatal`, so a violation ends the simulation rather than printing and continuing.

FSM encoding (the enum order, which the ILA decode needs if probes are ever re-added):

```
IDLE=0, WAIT_GNT=1, SEND_TAG=2, WAIT_PAGE_OFFSET=3, ABORT_TRANSACTION=4,
ABORT_TRANSACTION_NI=5, WAIT_TRANSLATION=6, WAIT_FLUSH=7, WAIT_GNT_FLUSH=8,
WAIT_WB_EMPTY=9, WAIT_SPEC_LOAD=10
```

---

## 3. Arbiter semantics you must not re-derive

- `hpdcache_fxarb.sv`: `gnt_o = wait_q ? gnt_q : gnt`; `gnt` is a pure priority encode of `req_i`,
  **not** gated by `ready_i`. `gnt_q` is latched only when `!ready_i && !wait_q && |req_i`.
  `wait_q` stays 1 while `ready_i` is low even if `|req_i = 0`, so `arb_req_valid_o` can be 1 with
  no live request. Load port has higher fixed priority than the store/AMO port.
- `hpdcache_core_arbiter.sv:91`: `core_req_ready_o[p] = arb_req_gnt_d[p] & arb_req_ready_i`; the
  abort multiplexor selects on `arb_req_gnt_q` (the previous cycle's grant).
- `cva6_multicore_hpdcache_if_adapter.sv:117` and `:354`: `data_gnt = hpdcache_req_ready_i`
  (the classic `data_req`/`data_gnt` port is this fork-only file: upstream's
  `cva6_hpdcache_if_adapter.sv`, which the fork keeps unmodified beside it, speaks the YPB
  `preq`/`vreq` + `vgnt`/`pgnt` protocol instead). This is why the
  LSU can never consider a slot owned while the cache did not accept the request — see §6.
- `sid` mapping: `__idx(r, HartId) = r * NrHarts + HartId`, `nRequesters = 8` (`NumPorts = 4` per
  hart). Per hart: MMU(0), load unit(2, the accelerator), store/AMO(3). So bit 3 of the 8-bit grant
  vector is the load unit of hart 1.
- `dcache_flush_ctrl_cache` (the CSR-driven Dcache flush request, `core/cva6_multicore.sv:225`) is
  permanently 0 because `CVA6ConfigDcacheFlushOnFence = 0` and `CVA6ConfigDcacheFlushOnFenceI = 0`
  in the zcu104 config, so `WAIT_FLUSH` is a one-cycle pulse and the only way to reach it is a
  pipeline flush (`flush_i` from commit). `data_gnt` without `pop_ld` is normal only when
  `!dtlb_hit_i` (→ `ABORT_TRANSACTION`) or `stall_ni`.

---

## 4. Probe path — removed from the RTL

The LSU observability probes are no longer in the code. `ariane_pkg::lsu_probe_t`, the `lsu_probe_o`
port on `load_unit.sv`, the multicore plumbing, and the flattened block-design ports in
`corev_apu/fpga/src/verilog_wrappers/ariane/cva6_wrapper.sv` and
`block_design_wrappers/cva6_wrapper_verilog.v` were all removed; those files are back to their
committed state. Board observability is now Vivado's internal debug probes on the BD cell, or the
assertions in simulation.

What to keep in mind:

- Do not trust `corev_apu/fpga/work-fpga/ariane_funcsim.v`: it is a stale generated netlist that
still contains the probe ports. Regenerate it before reading anything from it. - If the probes are
re-added, the struct cannot use `CVA6Cfg`-dependent widths — fixed widths are mandatory for BD
ports. The widths previously hard-coded from the zcu104 geometry were `NrLoadBufEntries = 8`,
`DcacheIdWidth = 3`, `TRANS_ID_BITS = 3`. - `accept_req` is an automatic variable inside the FSM, so
a probe has to recompute it with the same expression rather than move it out of the `always_comb`. -
The response probe was the arbiter response **inputs** (`core_rsp_valid_i` / `core_rsp_i`), and the
grant vector is `[7:0]` = `nRequesters = 8`, same index mapping as `sid`. - ILA must be clocked on
`aclk`. The tcl side is the user's job.

The set that proved worth observing, in case it comes back: `state`(4), `data_req`, `data_gnt`,
`data_rvalid`, `data_rid`(3), `data_id`(3), `kill_req`, `pop_ld`, `accept_req`, `ldbuf_valid`(8),
`ldbuf_discard`(8), `ldbuf_free_index`(3), `ldbuf_w`, `ldbuf_r`, `ldbuf_full`, `ldbuf_empty`,
`page_offset_matches`, `is_speculative_load`, `is_speculative_load_miss`, `trans_id_o`(3),
`valid_o`.

Still undecided, only relevant if probes come back:
- Optional additions: `dtlb_hit_i`, `stall_ni`, `valid_i`, fxarb `wait_q`/`gnt_q`, and the six
  `ready_i` blockers (`rtab_full`, `cmo_busy`, `uc_busy`, `rtab_busy`, `mshr_empty`, `wbuf_empty`).
- Two-flag shape: merged `ldbuf_discard` vs. `ldbuf_flushed` + `ldbuf_killed`. The merged flag is
  what is committed, so the *cause* of a discard is not observable without splitting it.

---

## 5. Latency knob

The C test cannot control the request latency it sees: the model's memory round trip is 3 cycles,
so a `uc_busy` window is 3 cycles long and the LSU is never held more than one cycle. The knob
lives on the harness, on `axi_delayer_intf`
(`corev_apu/tb/ariane_testharness.sv`, params `FixedDelayInput` / `FixedDelayOutput`, default 0).
Delaying the read-response channel keeps the uncached handler busy for N cycles, which makes
`rtab_full` reachable and opens the stall windows. `stream_delay` uses a 4-bit counter → usable
range **0..15**.

The flow owns them now: `flows/recipes/verilator_testharness_comp.py` takes `--nr-cores`,
`--mem-input-delay` and `--mem-output-delay` and turns them into the Verilator `-GNR_CORES` /
`-GFixedDelayInput` / `-GFixedDelayOutput` parameters, and `flows/macros/testharness_regression.py`
compiles one elaboration per stage of its `REGRESSIONS` table -- the late-memory stage at
`LATE_MEMORY_DELAY = 15` cycles on each way.
The old route is gone with it: the `verif/sim/Makefile` and `verif/sim/cva6.py` pair that upstream
deleted in the cook.py migration carried `VERILATOR_FIXED_DELAY_INPUT`, and its `veri-testharness`
recipes interpolated an undefined `$(VERI_PARAMS)` rather than `$(VERILATOR_PARAMS)`, so the delay
never reached the build (the `make -n` which showed no `-G` parameter at all is not reproducible
any more: there is no `Makefile` in the tree). The end-to-end effect had been measured while the
parameters did get through: 1.25M cycles at delay 12 against ~410k at 0.

The ISS does not model the latency, so a reference stays valid for any value: only timing changes,
not the architectural result.

---

## 6. Benches

Both benches are in the committed regression now: `./cook.py testharness-regression
-r multicore -c <toolchain>` runs `hello_world`, `lr_sc` and `clint` of
`verif/tests/testlist_multicore.yaml` on a plain memory, then the two benches of
`verif/tests/testlist_multicore_lsu.yaml` on a second elaboration whose memory
answers `--mem-input-delay 15 --mem-output-delay 15` cycles late on each way;
those two elaborations are the rows of the table of
`flows/macros/testharness_regression.py`. That list also gives them the cycle
budget the slow memory costs, through `sim_cycles`.

### `verif/tests/multicore/lsu_stall/lsu_stall.c` (8 phases) — passes for both harts
Phases: 1 `uc_busy` + `WAIT_GNT` + `ldbuf_full`; 2 store→load same line; 3 mispredicted branch +
pending store; 4 `rtab_full`; 5 `WAIT_PAGE_OFFSET`; 6 DTLB miss / `ABORT_TRANSACTION`;
7 `WAIT_GNT_FLUSH`; 8 latency window. Reference
`verif/tests/multicore/references/lsu_stall` (20 lines) reports `[PASSED]: 20 matched`. Output is
byte-identical across runs apart from hart line order within a phase. Verified at default latency,
at delay 12, and with larger pressure knobs; the committed regress path covers it at delay 15 on
each way, through the second elaboration of `testlist_multicore_lsu.yaml` (§5).

### `verif/tests/multicore/lsu_kill_value/lsu_kill_value.c` (4 phases) — passes at latency 0 and 12
Value checks, not hang checks: phase 1 exception kill in `SEND_TAG` (faulting load must leave the
sentinel), phase 2 killed response vs reused slot, phase 3 store then load another word with a kill
between, phase 4 kill storm on both slots. Reference
`verif/tests/multicore/references/lsu_kill_value` (10 lines, `[01]` hart id) reports
`[PASSED]: 10 matched`.

**Important limitation, do not oversell this bench:** it does **not** exhibit the wrong-value bug.
It passes both on the fixed `load_unit.sv` and on the version without `WAIT_GNT_FLUSH`
(the pre-fix load unit: it only ever existed in the working tree, the history was folded),
at latency 0 and 12.
Bugs 2 and 3 need a response for a slot the LSU considers free, which cannot happen because
`cva6_multicore_hpdcache_if_adapter.sv:117/354` sets `data_gnt = hpdcache_req_ready_i`, so
`ldbuf_w` only
fires for a request the cache actually accepted. The bench is coverage/stress, not a regression test
for the wrong value. The only observable pre-fix defect is the flush flag raised on free slots,
which fires during boot with the assertion build (`free_slot_no_flag`), and it is cleared at
reallocation so it cannot reach a value.

To make it a real regression test, find a scenario where the LSU owns a slot while a killed
request's response arrives — the original trace's shape: store hit + load to a different word +
pending wbuf entry + mispredicted branch. That needs the zcu104 geometry (`NrLoadBufEntries = 8`,
`DcacheIdWidth = 3`). Note that `tid '0` is the flush ack and `tid '1` the AMO ack, both on the
store/AMO port (`cva6_multicore_hpdcache_if_adapter.sv:181` and `:356`): the load port can never
receive a
flush, which `flush_on_load_port_assert` enforces, so the LSU's flush is only the internal discard
flags.

### Test-writing rules (learned the hard way) - Must be **ISS-deterministic**: the reference is a
list of regular expressions, one per line, which `flows/recipes/verilator_testharness_run.py`
matches in order against the program's stdout (the entry of `verif/tests/testlist_multicore.yaml`
points at it through `output_ref_file`). One line per printed line; each phase prints one line per
hart, so the reference needs two `[01]` lines per phase. - Trap handlers must **not** print
(`printf` is lock-protected; the lock may be held by the preempted hart, and cross-hart print order
is nondeterministic). Use a print ticket or a barrier per phase. - Never read `MTIME`
(nondeterministic). `MTIMECMP` / `MSIP` reads are deterministic. - Trap count is not printed: MSIP
is cleared by an asynchronous store, so the handler can re-fire → not ISS-deterministic. Only
"handler ran at least once" is checked. Page-fault counts are deterministic. - Value checks use an
explicit `asm volatile("ld %0, 0(%1)" : "+r"(got) ...)` with `"+r"` so the sentinel is really in the
destination register; a faulting load must leave the sentinel. - Expected values come from a
`shadow[NUM_HARTS][NLINES][LINE_WORDS]` mirror of the memory model, not from `pat()`, because
earlier phases store into lines later phases read. - Pressure knobs are `#ifndef`-guarded for `-D`
overrides: `UC_ITERS` 64, `LOAD_ITERS` 32, `PO_ITERS` 24, `TLB_ITERS` 16, `FLUSH_ITERS` 24,
`LATENCY_ROUNDS` 8, `OUTSTANDING` 2, `PRESSURE_ROUNDS` 4, `FAULT_ITERS` 16, `KILL_ITERS` 24. They
change internal timing only, never the printed output.

---

## 7. Traps that will bite you again

- **`mcause` has the high bit set only for interrupts in this fork.** An exception reads as `13`,
  not `0x800000000000000D`. Handlers must compare `cause == 13`. Verified empirically.
- **Step `mepc` by the actual instruction size**, not a fixed 4: the test is compiled with the C
  extension, so the faulting load can be 2 bytes. Use bit 1 of the first opcode byte via byte
  loads — a `lh`/`lw` at an address ≡ 2 mod 4 would itself fault in CVA6. Getting this wrong
  produced a bogus `ST_ADDR_MISALIGNED exception @ 0x800033ec (0xfef4)` with `mtval = 0xf9` at a
  non-instruction boundary.
- Tests run in **S-mode via a manual `mret` entry** (must set `MPP = S`:
  `csr_clear(CSR_MSTATUS, SR_MPP|SR_MPRV); csr_set(CSR_MSTATUS, SR_MPP_S)`) so `mideleg` can be
  written in M-mode and left at 0; the interrupt is then taken in M-mode by a naked handler that
  `mret`s back to S-mode. Required because translation is disabled in M-mode
  (`core/csr_regfile.sv:2809`).
- The **S-mode software interrupt is unusable here**: `mideleg` writes are masked to
  `MIP_SSIP | MIP_STIP | MIP_SEIP` = bits 1, 5, 9 (`core/csr_regfile.sv:1697`), so `IRQ_M_SOFT = 3`
  can never be delegated, and the CLINT MSIP drives `MIP_MSIP = 1 << IRQ_M_SOFT`. An
  MSIP-triggered software interrupt is therefore always taken in M-mode.
- `trap_entry` is a local label in `crt.S` and cannot be referenced from C, so tests use their own
  naked handler.
- The MSIP store reaches the CLINT asynchronously (store buffer), so `sip`/`mip` read immediately
  after the store shows SSIP = 0.
- The DTLB-hit permission fault requires the DTLB to already hold the page, so the test uses a
  **user alias page** (`satp_lvl3[0x1]`, VA `0x4000_0000` → PA `0x8000_0000`) and toggles
  `sstatus.SUM` (bit 18, in both read and write masks): SUM = 1 populates the DTLB, SUM = 0 faults
  on the hit. The RAM mega-page itself must **not** be a user page — with SUM = 0 an instruction
  fetch from a user page faults (cause 12) on the test's own code.
- **Verilator silently drops `$fwrite(2, …)`** (stderr) and this harness does not execute `final`
  blocks, so coverage prints must go to stdout — which interleaves with the test's prints and would
  break the reference. Writing to a file via `$fopen`/`$fwrite` works as a workaround.
- **The Verilator elaboration directory has one fixed name for every configuration**,
  `<build root>/elab/sim_rtl_verilator_testharness` (`flows/recipes/verilator_testharness_comp.py`),
  and the run recipes take `Variane_testharness` from it without knowing the `--nr-cores` or the
  memory delays it was built with. `verilator-testharness-comp` wipes and rebuilds it on every call,
  so a stale binary only serves a run when you run without compiling first: compile and run in one
  `cook.py` session, or use `./cook.py testharness-regression`, which compiles ahead of each of its
  stages. This is the descendant of the hazard which once made the zcu104 regression run an imafdc
  binary.
- Spike cannot be used standalone for 2 harts (`-p2` creates a second RV32 proc); the reference
  must come from the Verilator run.
- The `emulate_syscall` bounds guard (`corev_apu/tb/dpi/syscalls.cc`, committed as
    `fix(syscall): check bounds of addresses`,
  `SyscallHandler::is_ram_addr` on `tohost`, `fromhost` and the `write()` buffer address `arg1`)
  cannot itself end the simulation — `rvfi_tracer.sv` only sets `end_of_test_d` for a tohost value
  with bit 0 set. It stops the segfault, nothing more.

---

## 8. Working commands

Compile a multicore test:

```bash
$RISCV_CC -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles -g <test.c> \
  -I verif/sim/dv/user_extension -I verif/tests/multicore/env -I verif/tests/multicore/common \
  verif/tests/multicore/common/syscalls.c verif/tests/multicore/common/vm.c \
  verif/tests/multicore/common/crt.S verif/tests/multicore/common/page_table.s \
  -T verif/tests/multicore/common/main.ld -nostdlib -lgcc \
  -march=rv64gc_zba_zbb_zbs_zbc_zbkb_zbkx_zkne_zknd_zknh_zicbom -mabi=lp64d -DNUM_HARTS=2 -o <elf>
```

`objdump` is `$RISCV/bin/riscv-none-elf-objdump`.

Harness build and run, the way the flow does it -- one stage of `testharness-regression` is these
three commands, and the macro is what you should normally run:

```bash
./cook.py sw-compile-testlist        -c riscv64-linux-gnu -t fpga_linux_zcu104 \
    --testlist verif/tests/testlist_multicore_lsu.yaml
./cook.py verilator-testharness-comp -t fpga_linux_zcu104 --nr-cores 2 \
    --mem-input-delay 15 --mem-output-delay 15 --verilator-arg=--assert
./cook.py testharness-run-testlist --simulator verilator -t fpga_linux_zcu104 \
    --testlist verif/tests/testlist_multicore_lsu.yaml
```

The binary is `<build root>/elab/sim_rtl_verilator_testharness/Variane_testharness`; the run recipe
adds `+elf_file=`, `+debug_disable=1` and the cycle budget itself, from `sim_cycles` of the testlist
entry -- that is where the latency runs get their ~1.7M cycles.

**Verilator compiles the SVA of `load_unit.sv` only under `--assert`, and the flow does
not pass it.** That is upstream's choice and the fork keeps it: no recipe and no macro
of `flows/` mentions the flag, neither on `main` nor here, and
`flows/recipes/verilator_testharness_comp.py` builds the command without it. So the
benches of the regression run with their assertions optimised away, and a green
multicore stage says nothing about them. To see the assertions, build the elaboration
by hand as above and add `--verilator-arg=--assert`, or pass it to the comp recipe's
`--verilator-args`; do not add it to the macro, which is a fork file whose silence is
deliberate.

The regression runs in the environment of `cook.py` (its virtualenv, and `RISCV` set to the root of
the toolchain the programs are built with); `./cook.py testharness-regression -r multicore` is the
whole thing, both lists on their own elaborations.

Lint. The elaboration the flow builds is the multicore SoC behind the testbench wrapper, so lint that
top with the two filelists the compile recipe passes -- Verilator 5.050 does expand `${CVA6_REPO_DIR}`,
`${HPDCACHE_DIR}` and `${TARGET_CFG}` inside a command file, provided they are in the environment
(`flows/recipes/verilator_testharness_comp.py` exports them for exactly this reason):

```bash export CVA6_REPO_DIR=$PWD HPDCACHE_DIR=$PWD/core/cache_subsystem/hpdcache
TARGET_CFG=profile_perf64_axi verilator --lint-only --no-timing -Wall -Wno-fatal -Werror-PINMISSING
-Werror-IMPLICIT \ -Wno-PINCONNECTEMPTY -Wno-ASSIGNDLY -Wno-DECLFILENAME -Wno-UNUSED -Wno-BLKANDNBLK
-Wno-style \ verilator_config.vlt -f config/target/$TARGET_CFG/Flist.cva6 \
    -f verif/tb/core/Flist.testharness \
    -DPRELOAD=1 -GNR_CORES=1 -GFixedDelayInput=0 -GFixedDelayOutput=0 \
    --top-module ariane_testharness
```

Last run on this target: exit 0, 627 `-Wall` warning lines (325 WIDTHEXPAND, 167 WIDTHTRUNC, 102
ASCRANGE, 11 UNOPTFLAT, 6 LATCH), and **no `UNOPTFLAT` on `load_unit.sv`** -- the eleven are in
`axi_mux.sv`, `ariane_testharness.sv`, `issue_read_operands.sv`, `hpdcache.sv`, `dm_top.sv` and
`decoder.sv`. Three width warnings come from `load_unit.sv` itself: `:720` and `:735` are the
assertions (`SEL` width, `1'(ldbuf_r) << ldbuf_rindex`), `:491` the COND of a mux; they are cosmetic,
do not "fix" them by changing the assertion.

Linting `cva6_multicore` directly, with `core/Flist.cva6` or with the target's `Flist.cva6`, does
not work: the module instantiates `axi_mux`, whose sources are only in the gate-level filelist
`config/target/<name>/Flist.cva6_gate`, and that one additionally names generated files
(`{LIB_VERILOG}`, `build/.../synthesis/netlist/synth.v`, the hpdcache SRAM models). Either lint
`ariane_testharness` as above, or add `vendor/pulp-platform/axi/src` by hand and accept the rest.
`corev_apu/fpga/src/verilog_wrappers/ariane/cva6_wrapper.sv` -- the Verilog wrapper the Vivado block
design instantiates through `block_design_wrappers/cva6_wrapper_verilog.v` -- does not lint against
the core filelist alone. It needs `-I corev_apu/register_interface/include`
(`register_interface/assign.svh`), `-I corev_apu/fpga/src/verilog_wrappers/block_design_wrappers`
(`ariane_xlnx_mapper.svh`), `-I core/include` (`rvfi_types.svh`), the AXI assignment macros of
`corev_apu/tb/common/assign.svh` (`AXI_ASSIGN_FROM_REQ` / `AXI_ASSIGN_TO_RESP`, which the wrapper
includes nowhere -- the Vivado project supplies them through its include paths), and the
`ariane_axi` package. That is the file set the block-design flow adds to the project, not the one
the Verilator recipes add, so treat a Verilator lint of this wrapper as a manual exercise.

---

## 9. Geometry  Both targets use `HPDCACHE_WT`, and the hpdcache params are derived from the CVA6
config by `hpdcacheSetConfig()` in `core/cache_subsystem/cva6_multicore_hpdcache_subsystem.sv`.
Common to both: `rtabEntries = 4`, `wbufWords = 1`, `reqSrcIdWidth = 3`, `lowLatency = 1`,
`nRequesters = 8` (`NumPorts = 4` × 2 harts), `LDBUF_FALLTHROUGH = 0`, `Sdtrig = 0`, `SuperscalarEn
= 0` → `SpeculativeSb = 0` → `WAIT_SPEC_LOAD` is unreachable, CLINT at `0x0200_0000` is outside the
cached region → `uc_busy` is reachable.

**zcu104** (`config/target/fpga_linux_zcu104/rtl_cfg_pkg.sv`, the only target the multicore
regression builds): XLEN 64, AxiIdWidth 6, DcacheByteSize 32768, SetAssoc 8, DcacheLineWidth 512 →
clWords 8 and 8 sets, DcacheIdWidth 3, NrLoadBufEntries 8 → mshrSets 1 / mshrWays 8,
WtDcacheWbufDepth 8 → wbufDirEntries 8. One non-idempotent rule of length `0x8000_0000`, so
`ABORT_TRANSACTION_NI` and `WAIT_WB_EMPTY` are reachable. Cached region `0x8000_0000` +
`0x2_0000_0000`. The geometry the investigation measured was the pre-cook.py `cv64a6_zcu104_sv39`
preset, which differs by `AxiIdWidth` 4; `MemIdWidth` and `MemTidWidth` are in neither preset,
`hpdcacheSetConfig()` derives them (`MemIdWidth = AxiIdWidth - clog2(NrHarts+1)`), and the checks
which must hold are `2**MemIdWidth - 1 >= mshrSets * mshrWays` and
`2**(MemIdWidth-1) >= wbufDirEntries` -- they are why `AxiIdWidth` cannot be lowered to save AXI
ID bits.

**imafdc** (the pre-cook.py `cv64a6_imafdc_sv39_hpdcache` preset, dropped when the generic presets
gave way to the upstream targets): DcacheLineWidth 128 → clWords 2 and 32 sets, DcacheIdWidth 3,
NrLoadBufEntries 8, WtDcacheWbufDepth 8, no non-idempotent rule (`NonIdempotentLength = 0`) → the NI
states were unreachable on that target, which is why a green run there proved less than a green run
on zcu104. Cached region `0x8000_0000` + `0x4000_0000`.

With latency 0 `rtab_full` cannot block the load port (2 + 2 = rtabEntries exactly); it becomes
reachable only with the latency knob.

CLINT map: `CLINT_BASE 0x02000000`, MSIP `+0x0000+4*h`, MTIMECMP `+0x4000+8*h`, MTIME `+0xBFF8`.
A 32-bit read at offset 4 always reads 0.

---

## 10. Trace evidence for the original bug (keep this, it is the only ground truth)

Two requests from `sid = 3` (load unit of hart 1): first `0x1d8` (word 3, the store's address),
second `0x1d0` (word 2, the real load). The first was never killed. Two responses with the same
`sid`, only the first (wrong) one registered. `phys_indexed = 0` for both ⇒ both came from the load
port. `PMA = 0x01` is a constant (the adapter hardcodes `HPDCACHE_WR_POLICY_AUTO`); with
`cfg_default_wb_i = 0` AUTO resolves to WT.

---

## 11. State of the working tree and next moves

**Committed** on the branch. The commits are quoted by subject, not by hash: the
branch is rebased, and a hash does not survive it. **No RTL of this note is in the
tree**: `core/load_unit.sv` is upstream's file, the revision the fork's base took it
from, so the load unit has no `WAIT_GNT_FLUSH`, no `ldbuf_discard`, and no assertion of
its own. The patch was dropped when the pipeline leaves were put back on upstream's
content (status box); §2 and §8 are its specification, and it amounts to some eighty
lines of `core/load_unit.sv` on top of that file.

What is committed: this note, the two benches (`lsu_stall`, `lsu_kill_value`), their
references and `flows/macros/testharness_regression.py`, in
`test(lsu): [AI] add stress test for LSU`. The rest of the work described above is
in `fix(syscall): check bounds of addresses` (the `emulate_syscall` guard),
`feat(test/multicore): add harness to run in S/U-Mode` (`vm.c`, `main.ld`,
`page_table.s`, `trampoline.h`, `types.h`, `util.h`),
`fix(clint): [AI-helped] fix bus alignment for odd harts` and
`fix(xbar vivado wrapper): fix AXI ID defaults`. Everything probe-related is
reverted.

Next moves:

1. If the kill path has to be fixed for real, write §2's four defects again -- and
   write §8's assertions with them. They are the only observability of the path, and
   they are what turned this from guessing into knowing. The flow does not hand
   `--assert` to Verilator and will not (§3, and that is upstream's behaviour), so
   checking them takes a hand-built elaboration with `--verilator-arg=--assert`.
2. Close the value-regression gap in §6: find a scenario where the LSU owns a slot while a killed
   request's response arrives, so the bench fails on the unpatched load unit. Without
   that the bench is coverage only, nothing in the repo catches bugs 2 and 3, and -- as
   the revert above shows -- nothing would notice the patch going away either.
3. Decide whether the probes come back and whether the discard flag is split (§4).

---

## 12. A note to the next self

The board works now, and that came from refusing to "fix" the code by pattern-matching: the shape of
the fix is entirely determined by two facts you cannot see in one file — the arbiter contract
(`valid` stays until `ready`) and the fact that the abort is evaluated one cycle after acceptance.
Keep the assertions in `load_unit.sv` -- they are not in the tree today (status box),
but when the patch comes back, write them with it and never after: they are the
invariant, not decoration. Now that the probes
are gone they are also the only observability of the kill path, so a run without `--assert` sees
nothing. Do not weaken an assertion to make a run pass; if it fires, either the code or the
assumption is wrong, and the assumption is usually the interesting one.
