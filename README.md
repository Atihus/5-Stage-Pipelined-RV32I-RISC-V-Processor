# RV32I RISC-V Core: Phases 1-2

From *5-Stage Pipelined RV32I Processor with L1 Data Cache and Custom AI/DSP
Instruction Extension*.

| Phase | Status |
|---|---|
| 1. Single-cycle RV32I core | Done |
| 2. 5-stage pipeline, forwarding, hazards, 2-bit BHT + BTB | Done |
| 3. L1 data cache | Next |
| 4. Custom CUSTOM-0 instruction | |
| 5. RTL-to-GDS (Yosys + OpenROAD) | |

**Verification:** all 41 applicable official `riscv-tests` (rv32ui) pass on
**every** core configuration, as do the ALU and register-file unit tests and
four C benchmarks. Every program retires exactly the same number of
instructions on every configuration. Verilator `-Wall` lint is clean for both
cores.

## Results (`make bench`)

```
CPI (lower is better; single-cycle is always 1.000)

  configuration                  sort      crc32   listwalk        dot
  single-cycle                  1.000      1.000      1.000      1.000
  5-stage, no fwd, no BP        1.873      2.100      2.094      1.567
  5-stage, fwd, no BP           1.475      1.257      1.263      1.367
  5-stage, no fwd, BHT+BTB      1.560      1.972      1.863      1.280
  5-stage, fwd, BHT+BTB         1.157      1.029      1.033      1.080

Where the extra cycles go (5-stage, fwd, BHT+BTB)

  benchmark    instr   cycles  load-use  mispredicts  of control  BP accuracy
  sort         27723    32068      4038          152        8721        98.3%
  crc32        35859    36900         0          519        5123        89.9%
  listwalk     24318    25109         0          394        3968        90.1%
  dot          57316    61879         0         2280       18955        88.0%
```

Reading the table:
- **Forwarding** removes most data-hazard stalls. CPI falls from about 2.1 to
  about 1.26 on `crc32` and `listwalk`.
- **The BHT + BTB** removes most of the 2-cycle branch penalty. With
  forwarding as well, CPI is within 3-16% of the ideal 1.0.
- **What's left in `sort`** is mostly load-use stalls: its inner loop loads an
  element and compares it immediately.
- **What's left in `dot`** is mostly mispredictions: `mul32` branches on each
  bit of the multiplier, which is close to random. Phase 4's instruction
  removes this loop entirely.
- "Control" counts branches, JAL and JALR. JALR, used for function returns, is
  not predicted, so every return costs 2 cycles.

**CPI alone doesn't show which core is faster.** The single-cycle core has
CPI 1 but a much longer clock period, because one instruction passes through
fetch, decode, ALU, memory and write-back in a single cycle. Execution time is
instructions × CPI × clock period, so the real comparison needs each core's
maximum frequency from Phase 5.

**Synthesis** (Yosys generic cells, `make synth`): single-cycle about 8.3k
cells; pipeline about 12.6k cells, including about 2.6k flip-flops. Of those,
the BHT, BTB and pipeline registers add about 1.5k flip-flops.

## Layout

```
rtl/
  rv32i_defs.svh         shared constants (included inside each module)
  alu.sv  regfile.sv  imm_gen.sv  decoder.sv  branch_comp.sv  lsu.sv
  core_single_cycle.sv   Phase 1 core
  forwarding_unit.sv     EX/MEM and MEM/WB -> EX operand selection
  hazard_unit.sv         load-use / RAW stalls, flush on mispredict
  branch_pred.sv         64-entry 2-bit BHT + 16-entry BTB
  core_pipeline.sv       Phase 2 core (parameters FORWARDING, BPRED)
tb/
  tb_alu.sv  tb_regfile.sv   unit tests
  mem_model.sv               64 KB memory, combinational reads
  tb_core.sv                 runs a program on either core, reports cycles/CPI/stalls
sw/
  env/riscv_test.h           bare-metal environment for riscv-tests
  link.ld
  bench/                     C benchmarks: sort, crc32, listwalk, dot
    crt0.S  bench.h  expected.h  host_ref.c
scripts/
  bin2hex.py  bench_table.py
```

## Setup on macOS

```bash
brew install icarus-verilog verilator yosys riscv64-elf-gcc surfer
make riscv-tests        # clones the official tests into third_party/
make all                # unit tests, riscv-tests on all configs, benchmarks
```

## Commands

| Command | What it does |
|---|---|
| `make unit` | ALU and register-file unit tests |
| `make test` | All rv32ui tests on all 5 configurations |
| `make bench` | Benchmarks on all configurations, CPI table, `build/bench_results.csv` |
| `make run T=add CORE=fwd_bp` | One test on one configuration. `CORE` is `single`, `nofwd_nobp`, `fwd_nobp`, `nofwd_bp` or `fwd_bp`. Add `TRACE=1` or `VCD=1`. |
| `make lint` / `make lint TOP=core_single_cycle` | Verilator `-Wall` |
| `make synth` / `make synth TOP=core_single_cycle` | Yosys cell count, saved to `build/synth_<top>.txt` |

On Ubuntu, add `RISCV_PREFIX=riscv64-unknown-elf-`. Open waveforms with
`surfer dump.vcd`.

## Pipeline design

```
 IF ──────► ID ──────────► EX ─────────────► MEM ─────► WB
 PC         decode          ALU               data mem   reg write
 BHT+BTB    reg read        branch resolve    load align
 predict    WB bypass       forwarding muxes
   ▲                         │
   └──── redirect + flush ───┘   (actual next PC ≠ predicted next PC)
```

**Data hazards**
- Forwarding into EX from EX/MEM, which has priority as the newer value, and
  from MEM/WB. A JAL/JALR result (PC + 4) is forwarded too.
- ID bypass: an instruction in WB writes the register file at the end of the
  cycle, but ID needs the value now, so ID takes it directly. This is the
  equivalent of the textbook "write in the first half, read in the second".
- Load-use: one bubble, because load data exists only after MEM. The hazard
  unit counts a register as read only if the instruction really reads it
  (from the opcode), which avoids false stalls.
- `FORWARDING = 0`: the hazard unit stalls whenever the instruction in EX or
  MEM will write a register that ID reads.

**Control hazards**
- Branches and jumps resolve in EX. Each instruction carries the next PC that
  fetch predicted. If the real next PC differs, IF/ID and ID/EX are flushed,
  costing 2 cycles, and the PC is redirected. One comparison covers a wrong
  direction, a missing BTB entry and a wrong target.
- BHT: 64 two-bit counters, reset to "weakly not taken". BTB: 16 entries
  holding tag and target. Fetch predicts taken only on a BTB hit with the
  counter at 10 or 11. A BHT alone can't redirect fetch, because IF needs the
  target before the instruction is decoded.
- `BPRED = 0` gives static predict-not-taken.

**Bubbles:** pipeline registers hold `valid` and control bits that are cleared
on a bubble. Datapath fields don't need clearing, because a bubble can't write
anything.

## How it was checked

1. **riscv-tests** on all 5 configurations. They include bypass tests that
   place 0, 1 and 2 instructions between a producer and its consumer.
2. **Instruction counts**: every test and benchmark retires the same number
   of instructions on all 5 configurations. Only the cycle count may change.
3. **Injected bugs:** each fault was tested on its own and caught.

   | Injected bug | Configurations that failed |
   |---|---|
   | No EX/MEM forwarding | Both forwarding configs, all 41 tests |
   | No load-use stall | Both forwarding configs, 6 tests |
   | No flush on mispredict | All pipeline configs, 23-31 tests |
   | No WB→ID bypass | All pipeline configs |

   The configurations without forwarding are unaffected by the first two,
   which is correct: they stall instead.
4. **Benchmarks** check their own results against values computed on the host
   (`host_ref.c`). The CRC also matches Python's `zlib.crc32`.

## Notes and deviations from the proposal

- **No custom Python assembler:** the GNU toolchain builds the tests and the
  C benchmarks. Phase 4 can encode CUSTOM-0 with `.insn r 0x0B, ...`.
- **Include file instead of a package:** older Yosys can't parse
  `import pkg::*`.
- **No `pipeline_regs.sv`:** the pipeline registers are explicit `always_ff`
  blocks in `core_pipeline.sv`, each labelled. They're easier to follow and
  explain than a generic register module fed by long concatenations.
- **Memory still reads combinationally**, so both cores share one test bench.
  Phase 3 puts the data cache and a 10-cycle memory behind `dmem_*` and adds a
  pipeline-wide stall.
- **No `mul` or `div` in RV32I:** the benchmarks avoid `%` and `/`, and `dot`
  multiplies with shift-and-add (`mul32`), which is the fair RV32I baseline
  for Phase 4.
- **Simulator pitfall found during Phase 2:** a function called from an
  `assign` must take every signal it reads as an argument. Otherwise the
  simulator doesn't re-evaluate it when those signals change. This broke
  forwarding until it was fixed; see the comment in `forwarding_unit.sv`.

## Next: Phase 3 (L1 data cache)

1. A main-memory model with 10-cycle latency and a ready/valid handshake
2. `l1_dcache.sv`: 1 KB, direct-mapped, write-back, 64 lines × 16 bytes, FSM
   with IDLE, COMPARE_TAG, WRITE_BACK and ALLOCATE states
3. A `stall` input to the pipeline that freezes every stage while the cache misses
4. Hit, miss, write-back and stall-cycle counters for AMAT
5. Benchmarks with and without the cache. `listwalk` and `sort` will show the
   difference most.
