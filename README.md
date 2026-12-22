# RV32I RISC-V Core: Phases 1-3

From *5-Stage Pipelined RV32I Processor with L1 Data Cache and Custom AI/DSP
Instruction Extension*.

| Phase | Status |
|---|---|
| 1. Single-cycle RV32I core | Done |
| 2. 5-stage pipeline, forwarding, hazards, 2-bit BHT + BTB | Done |
| 3. 1 KB write-back L1 data cache + 10-cycle main memory | Done |
| 4. Custom CUSTOM-0 instruction | Next |
| 5. RTL-to-GDS (Yosys + OpenROAD) | |

**Verification:** all 41 applicable official `riscv-tests` (rv32ui) pass on
**all 7** configurations, as do four C benchmarks. The unit tests pass too:
ALU, register file, and a random cache test with about 22,000 accesses and
7,300 dirty write-backs. Every program retires exactly the same number of
instructions on every configuration. Verilator `-Wall` lint is clean for
`cpu_top`, `core_pipeline` and `core_single_cycle`.

## Results (`make bench`)

```
CPI (lower is better; single-cycle is always 1.000)
The first five rows use ideal 1-cycle memory.

  configuration                       sort      crc32   listwalk        dot
  single-cycle                       1.000      1.000      1.000      1.000
  5-stage, no fwd, no BP             1.873      2.100      2.094      1.567
  5-stage, fwd, no BP                1.475      1.257      1.263      1.367
  5-stage, no fwd, BHT+BTB           1.560      1.972      1.863      1.280
  5-stage, fwd, BHT+BTB              1.157      1.029      1.033      1.080
    + 10-cycle memory, no cache      4.875      1.372      3.179      1.321
    + 10-cycle memory, 1 KB L1       1.171      1.040      2.325      1.081

Where the extra cycles go (5-stage, fwd, BHT+BTB)

  benchmark    instr   cycles  load-use  mispredicts  of control  BP accuracy
  sort         27723    32068      4038          152        8721        98.3%
  crc32        35859    36900         0          519        5123        89.9%
  listwalk     24318    25109         0          394        3968        90.1%
  dot          57316    61879         0         2280       18955        88.0%

Data memory system (5-stage, fwd, BHT+BTB; main memory latency 10 cycles)

  benchmark  config    accesses  misses  miss rate  writebacks  stall cyc    AMAT   cycles  speedup
  sort       nocache       8591    8591     100.0%           0     103092   13.00   135160    1.00x
  sort       cache         8591      32       0.4%           0        384    1.04    32452    4.16x
  crc32      nocache       1024    1024     100.0%           0      12288   13.00    49188    1.00x
  crc32      cache         1024      32       3.1%           0        384    1.38    37284    1.32x
  listwalk   nocache       4349    4349     100.0%           0      52188   13.00    77297    1.00x
  listwalk   cache         4349    2369      54.5%         272      31420    8.22    56529    1.37x
  dot        nocache       1152    1152     100.0%           0      13824   13.00    75703    1.00x
  dot        cache         1152       8       0.7%           0         96    1.08    61975    1.22x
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

Reading the memory table:
- **AMAT** (average memory access time) here is 1 cycle in MEM plus the
  average stall per access. A trip to main memory costs 12 cycles: 10 of
  memory latency plus 2 for the cache FSM to enter and leave the miss states.
  So the no-cache AMAT is always 13.
- **`sort` gains most (4.2x):** its 512 B array fits in the cache, so only the
  32 compulsory misses remain (128 words ÷ 4 words per line).
- **`listwalk` keeps a 54.5% miss rate:** its linked list, values and
  shuffle buffer take about 3 KB, three times the cache, and pointer chasing
  jumps to random lines. These are capacity and conflict misses, and the only
  benchmark with dirty write-backs. A bigger or set-associative cache would
  help here.
- **`crc32` and `dot`** do few loads compared with their compute, so they
  gain less overall even with a near-perfect hit rate.

**CPI alone doesn't show which core is faster.** The single-cycle core has
CPI 1 but a much longer clock period, because one instruction passes through
fetch, decode, ALU, memory and write-back in a single cycle. Execution time is
instructions × CPI × clock period, so the real comparison needs each core's
maximum frequency from Phase 5.

**Synthesis** (Yosys generic cells, `make synth TOP=...`):

| Design | Cells | Flip-flops |
|---|---|---|
| `core_single_cycle` | about 8.3k | about 1.1k |
| `core_pipeline` | about 12.6k | about 2.6k |
| `cpu_top` (pipeline + cache) | about 33.9k | about 12.3k |
| of which `l1_dcache` | about 21.4k | about 9.7k |

The cache takes about 63% of the cells, because its 8,192 data bits and 1,408
tag bits are built from flip-flops. In Phase 5 this will dominate area and
routing. NanGate45 has no SRAM compiler, but ORFS includes `fakeram45`
memory macros that could replace the arrays.

## Layout

```
rtl/
  rv32i_defs.svh         shared constants (included inside each module)
  alu.sv  regfile.sv  imm_gen.sv  decoder.sv  branch_comp.sv  lsu.sv
  core_single_cycle.sv   Phase 1 core
  forwarding_unit.sv     EX/MEM and MEM/WB -> EX operand selection
  hazard_unit.sv         load-use / RAW stalls, flush on mispredict
  branch_pred.sv         64-entry 2-bit BHT + 16-entry BTB
  core_pipeline.sv       Phase 2 core (parameters FORWARDING, BPRED; dmem_stall input)
  l1_dcache.sv           Phase 3: 1 KB direct-mapped write-back data cache + FSM
  cpu_top.sv             pipeline + cache: the top level for Phase 5
tb/
  tb_alu.sv  tb_regfile.sv   unit tests
  tb_dcache.sv               random cache test against a shadow memory
  mem_model.sv               64 KB ideal memory, combinational reads
  main_mem.sv                64 KB main memory: 16-byte lines, 10-cycle latency
  tb_core.sv                 runs a program on any configuration, reports CPI/stalls/cache stats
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
make all                # unit tests, riscv-tests on all 7 configs, benchmarks
```

## Commands

| Command | What it does |
|---|---|
| `make unit` | ALU, register-file and cache unit tests |
| `make test` | All rv32ui tests on all 7 configurations |
| `make bench` | Benchmarks on all configurations, CPI table, `build/bench_results.csv` |
| `make run T=add CORE=cache` | One test on one configuration. `CORE` is `single`, `nofwd_nobp`, `fwd_nobp`, `nofwd_bp`, `fwd_bp`, `nocache` or `cache` (the default). Add `TRACE=1` or `VCD=1`. |
| `make lint TOP=cpu_top` | Verilator `-Wall`. `TOP` can also be `core_pipeline` (the default) or `core_single_cycle`. |
| `make synth TOP=cpu_top` | Yosys cell count, saved to `build/synth_<top>.txt` |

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

**Cache stall (freeze):** while `dmem_stall` is high, nothing in the pipeline
moves. The PC, all four pipeline registers, predictor training, the register
file write, `instret` and the counters all hold. The access in MEM stays on
the cache's inputs until it completes. A pending mispredict or load-use stall
simply waits and takes effect in the first unfrozen cycle.

## Data cache design

```
            ┌──────────────── l1_dcache ─────────────────┐
 MEM stage  │  tag  [22] valid dirty   data [128]        │   main_mem
 cpu_re/we ─┤  64 lines, index = addr[9:4]               ├── 16-byte lines
 addr/wdata │  word = addr[3:2]                          │   10-cycle latency
 rdata ◄────┤  hit: same cycle, no stall                 │   req ... ready
 stall ◄────┤  FSM: COMPARE_TAG → WRITE_BACK → ALLOCATE  │
            └────────────────────────────────────────────┘
```

- **Address split:** tag `[31:10]`, index `[9:4]`, word `[3:2]`, byte `[1:0]`.
- **Hits** are answered combinationally in COMPARE_TAG, so they add no cycles.
  This is why the proposal's IDLE and COMPARE_TAG states are merged.
- **Misses:** if the victim is dirty, WRITE_BACK writes it to its own address
  first. Then ALLOCATE fetches the line, and the access completes in
  COMPARE_TAG as a hit. Stores are write-allocate: fetch the line, then merge
  the bytes and set dirty.
- **`ENABLE = 0`** (the `nocache` configuration) sends every access to main
  memory as a single word with byte strobes. That's the baseline for AMAT.
- **Uncached region:** addresses at or above `0x0001_0000` bypass the cache
  and complete at once. TOHOST lives there, so test results don't get stuck
  in a dirty line.
- **Instruction fetch** uses an ideal single-cycle port, since there's no
  I-cache. Instruction fetch doesn't see cached data, which only matters for
  self-modifying code, and that's why `fence_i` is skipped.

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
5. **Cache unit test** (`tb_dcache.sv`): 20,000 random loads and stores of
   bytes, halfwords and words. The addresses span 8 KB, eight times the cache
   size, so lines conflict and dirty lines get written back constantly. Every
   load is checked against a shadow copy, then every word is read back. It
   runs with the cache on and off.
6. **Injected cache bugs:**

   | Injected bug | Caught by |
   |---|---|
   | Dirty lines never written back | Cache test, `listwalk` |
   | Store hit doesn't set dirty | Cache test, `listwalk` |
   | Tag compare ignores lowest tag bit | Cache test, `listwalk` |
   | EX/MEM not frozen during a miss | Cache test, 11 riscv-tests, `sort`, `listwalk` |

   The `riscv-tests` alone miss the write-back bugs, because they're too small
   to ever evict a line. That's what the cache test is for. A bug in the
   *top* tag bits can't be caught by anything here: with 64 KB of memory,
   those bits are always zero.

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

## Next: Phase 4 (custom instruction)

1. Choose DOT4 (4 × signed 8-bit dot product) or TMAC (ternary MAC) and fix
   its encoding in the CUSTOM-0 opcode space (`0001011`)
2. `custom_ext.sv` in EX, plus decoder support. It's an R-type, so
   forwarding and hazards already work for it.
3. A bit-exact unit test against a reference model
4. A version of `dot.c` using the instruction through `.insn`. Compare
   cycles with the shift-and-add baseline: 61,879 cycles with ideal memory,
   61,975 with the cache.
5. Its area and timing cost in Yosys
