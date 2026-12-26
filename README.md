# RV32I RISC-V Core: Phases 1-4

From *5-Stage Pipelined RV32I Processor with L1 Data Cache and Custom AI/DSP
Instruction Extension*.

| Phase | Status |
|---|---|
| 1. Single-cycle RV32I core | Done |
| 2. 5-stage pipeline, forwarding, hazards, 2-bit BHT + BTB | Done |
| 3. 1 KB write-back L1 data cache + 10-cycle main memory | Done |
| 4. Custom instructions DOT4 and TMAC (CUSTOM-0) | Done |
| 5. RTL-to-GDS (Yosys + OpenROAD) | Next |

**Verification:** all 41 applicable official `riscv-tests` (rv32ui) and our
directed DOT4/TMAC test pass on **all 7** configurations, as do seven C
benchmarks. The unit tests pass too: ALU, register file, the custom
instructions (41,240 bit-exact checks), and a random cache test with about
22,000 accesses and 7,300 dirty write-backs. Every program retires exactly the same number of
instructions on every configuration. Verilator `-Wall` lint is clean for
`cpu_top`, `core_pipeline` and `core_single_cycle`.

## Results (`make bench`)

These numbers come from GCC 13.2. The same hardware gives slightly different
numbers with other compiler versions, because the benchmark code changes;
see [Results with GCC 16](#results-with-gcc-16-ekeshs-mac) below. For a
report, use the numbers `make bench` prints on your own machine.

```
CPI (lower is better; single-cycle is always 1.000)
The first five rows use ideal 1-cycle memory.

  configuration                       sort      crc32   listwalk        dot       dot4  tmac_base       tmac
  single-cycle                       1.000      1.000      1.000      1.000      1.000      1.000      1.000
  5-stage, no fwd, no BP             1.873      2.100      2.094      1.567      1.916      1.864      1.939
  5-stage, fwd, no BP                1.475      1.257      1.263      1.367      1.176      1.371      1.213
  5-stage, no fwd, BHT+BTB           1.560      1.972      1.863      1.280      1.752      1.743      1.811
  5-stage, fwd, BHT+BTB              1.157      1.029      1.033      1.080      1.016      1.250      1.087
    + 10-cycle memory, no cache      4.875      1.372      3.179      1.321      3.770      3.383      3.014
    + 10-cycle memory, 1 KB L1       1.171      1.040      2.325      1.081      1.097      1.270      1.145

Where the extra cycles go (5-stage, fwd, BHT+BTB)

  benchmark    instr   cycles  load-use  mispredicts  of control  BP accuracy
  sort         27723    32068      4038          152        8721        98.3%
  crc32        35859    36900         0          519        5123        89.9%
  listwalk     24318    25109         0          394        3968        90.1%
  dot          57316    61879         0         2280       18955        88.0%
  dot4          2370     2407         0           17         219        92.2%
  tmac_base     4997     6248       624          312        1571        80.1%
  tmac          2715     2952         0          117         386        69.7%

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
  dot4       nocache        544     544     100.0%           0       6528   13.00     8935    1.00x
  dot4       cache          544      16       2.9%           0        192    1.35     2599    3.44x
  tmac_base  nocache        888     888     100.0%           0      10656   13.00    16904    1.00x
  tmac_base  cache          888       8       0.9%           0         96    1.11     6344    2.66x
  tmac       nocache        436     436     100.0%           0       5232   13.00     8184    1.00x
  tmac       cache          436      13       3.0%           0        156    1.36     3108    2.63x

Custom instructions (whole program, including data setup; same result,
checked against the host reference)

  kernel                  config    baseline instr  custom instr  baseline cyc  custom cyc  speedup
  dot -> dot4             fwd_bp             57316          2370         61879        2407   25.71x
  dot -> dot4             cache              57316          2370         61975        2599   23.85x
  tmac_base -> tmac       fwd_bp              4997          2715          6248        2952    2.12x
  tmac_base -> tmac       cache               4997          2715          6344        3108    2.04x
```

Reading the table:
- **Forwarding** removes most data-hazard stalls. CPI falls from about 2.1 to
  about 1.26 on `crc32` and `listwalk`.
- **The BHT + BTB** removes most of the 2-cycle branch penalty. With
  forwarding as well, CPI is within 3-16% of the ideal 1.0.
- **What's left in `sort`** is mostly load-use stalls: its inner loop loads an
  element and compares it immediately.
- **What's left in `dot`** is mostly mispredictions: `mul32` branches on each
  bit of the multiplier, which is close to random. DOT4 removes this loop
  entirely (see [Custom instructions](#custom-instructions-phase-4)).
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

**Synthesis** (Yosys generic cells, `make synth TOP=...`, both custom
instructions enabled):

| Design | Cells | Flip-flops |
|---|---|---|
| `core_single_cycle` | about 13.1k | about 1.1k |
| `core_pipeline` | about 17.7k | about 2.6k |
| `cpu_top` (pipeline + cache) | about 39.0k | about 12.3k |
| of which `l1_dcache` | about 21.4k | about 9.7k |

Before Phase 4, the cores were about 8.3k and 12.6k cells. The cache takes
about 55% of `cpu_top`, because its 8,192 data bits and 1,408 tag bits are
built from flip-flops. In Phase 5 this will dominate area and
routing. NanGate45 has no SRAM compiler, but ORFS includes `fakeram45`
memory macros that could replace the arrays.

## Results with GCC 16 (Ekesh's Mac)

Same hardware, Phase 3 benchmarks, built with Homebrew `riscv64-elf-gcc`
16.2. GCC 16 compiles `crc32`'s bit loop with almost no branches, so branch
prediction rises to 99.4% and CPI reaches 1.000.

```
  configuration                       sort      crc32   listwalk        dot
  single-cycle                       1.000      1.000      1.000      1.000
  5-stage, no fwd, no BP             1.890      2.184      2.097      1.970
  5-stage, fwd, no BP                1.474      1.062      1.272      1.273
  5-stage, no fwd, BHT+BTB           1.573      2.123      1.858      1.720
  5-stage, fwd, BHT+BTB              1.156      1.000      1.034      1.023
    + 10-cycle memory, no cache      4.875      1.554      3.250      1.227
    + 10-cycle memory, 1 KB L1       1.170      1.069      2.369      1.025

  benchmark  cache speedup   miss rate
  sort       4.17x            0.4%
  crc32      1.45x           10.5%
  listwalk   1.37x           54.5%
  dot        1.20x            0.7%
```

Run `make bench` after this phase to get the GCC 16 numbers for `dot4`,
`tmac_base` and `tmac` too.

## Layout

```
rtl/
  rv32i_defs.svh         shared constants (included inside each module)
  alu.sv  regfile.sv  imm_gen.sv  decoder.sv  branch_comp.sv  lsu.sv
  custom_ext.sv          Phase 4: DOT4 and TMAC execution unit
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
  tb_custom_ext.sv           DOT4 / TMAC bit-exact test against a reference model
  mem_model.sv               64 KB ideal memory, combinational reads
  main_mem.sv                64 KB main memory: 16-byte lines, 10-cycle latency
  tb_core.sv                 runs a program on any configuration, reports CPI/stalls/cache stats
sw/
  env/riscv_test.h           bare-metal environment for riscv-tests
  link.ld
  tests/custom.S             directed DOT4 / TMAC hazard test (generated)
  bench/                     C benchmarks: sort, crc32, listwalk, dot,
                             dot4, tmac_base, tmac
    crt0.S  bench.h  expected.h  host_ref.c
scripts/
  bin2hex.py  bench_table.py
  gen_custom_test.py         writes sw/tests/custom.S with Python-computed answers
  custom_cost.py             area and gate depth with DOT4 / TMAC on or off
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
| `make unit` | ALU, register-file, custom-instruction and cache unit tests |
| `make test` | All rv32ui tests plus `custom.S` on all 7 configurations |
| `make bench` | Benchmarks on all configurations, CPI table, `build/bench_results.csv` |
| `make run T=add CORE=cache` | One test on one configuration. `CORE` is `single`, `nofwd_nobp`, `fwd_nobp`, `nofwd_bp`, `fwd_bp`, `nocache` or `cache` (the default). Add `TRACE=1` or `VCD=1`. |
| `make lint TOP=cpu_top` | Verilator `-Wall`. `TOP` can also be `core_pipeline` (the default) or `core_single_cycle`. |
| `make synth TOP=cpu_top` | Yosys cell count, saved to `build/synth_<top>.txt` |
| `make custom-cost` | Cells and gate depth of `core_pipeline` with DOT4 / TMAC each on or off |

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

## Custom instructions (Phase 4)

Both instructions sit in the CUSTOM-0 opcode space (`0001011`), which RISC-V
reserves for extensions like this. Both are R-type, finish in one cycle in EX,
and **accumulate into `rd`**:

| Instruction | Encoding | Operation |
|---|---|---|
| `DOT4 rd, rs1, rs2` | funct3 `000`, funct7 `0000000` | `rd += Σ int8(rs1.byte[i]) × int8(rs2.byte[i])`, i = 0..3 |
| `TMAC rd, rs1, rs2, k` | funct3 `001`, funct7 `00000kk` | `rd += Σ w[i] × int8(rs1.byte[i])`, with w[i] ∈ {−1, 0, +1} from byte k of rs2 |

- **DOT4** does four signed 8×8 multiplies and an adder tree: four
  multiply-accumulates per instruction, for int8 neural-network layers and
  DSP filters.
- **TMAC** is for ternary-weight ("1.58-bit", BitNet-style) models. Weights
  are 2 bits each (`00` = 0, `01` = +1, `11` = −1; `10` counts as 0), so one
  32-bit register holds 16. Byte `k` selects the 4 used, so four TMACs use up
  one weight word. **It needs no multipliers**: each term is the activation,
  its negation, or zero. Weights take 4× less memory than int8.
- **Software** uses GNU `as` with no toolchain changes:
  `.insn r 0x0B, 0, 0, rd, rs1, rs2` for DOT4 and
  `.insn r 0x0B, 1, k, rd, rs1, rs2` for TMAC. `sw/bench/bench.h` wraps them
  as `dot4()` and `TMAC()`.

**Pipeline changes.** Accumulating means `rd` is a *third source operand*, so
the usual two-operand hazard logic isn't enough:

```
 ID: regfile 3rd read port (rd) ──► WB→ID bypass ──► ID/EX.rs3_val
 EX: forwarding unit fwd_c (EX/MEM, MEM/WB) ──► custom_ext.acc
     custom_ext(rs1_fwd, rs2_fwd, rs3_fwd) ──► exe_y = custom ? cust_y : alu_y ──► EX/MEM
 Hazard unit: rd counts as a read register for CUSTOM-0, so load-use and
              no-forwarding stalls also cover the accumulator
```

- `rs3_e` holds `rd` only for instructions that read it (otherwise `x0`), so
  nothing is forwarded for ordinary instructions.
- The custom result goes into the same EX/MEM slot as the ALU result, so
  forwarding from MEM and write-back work unchanged.
- The single-cycle core supports both instructions too, so every
  configuration runs the same programs.
- Parameters `DOT4_EN` and `TMAC_EN` remove either instruction. The decoder
  then treats it as illegal, and synthesis removes its hardware.

**Results** (GCC 13.2; whole program including data setup):

| Kernel | Baseline | With custom | Speedup (fwd+BP) | Speedup (with cache) |
|---|---|---|---|---|
| 64-element int8 dot product × 8 | `dot`: 61,879 cycles | `dot4`: 2,407 | **25.7×** | 23.9× |
| 64-element ternary dot product × 8 | `tmac_base`: 6,248 | `tmac`: 2,952 | **2.1×** | 2.0× |

**Read the DOT4 number carefully.** RV32I has no multiply instruction, so
the `dot` baseline multiplies with a shift-and-add loop (`mul32`) of dozens
of instructions per product. That's why the gap is so large. A core with the
standard M extension (hardware `mul`) needs about 4-6 instructions per
multiply-accumulate, so DOT4's gain there would be roughly 4-5×. That's an
estimate: this project doesn't implement the M extension, so it isn't
measured. TMAC's 2.1× is a fairer comparison, because its baseline needs no
multiplies either. Both speedups include the time to pack the data into
words.

**Hardware cost** (`make custom-cost`, `core_pipeline`, Yosys generic cells):

| DOT4 | TMAC | Cells | Added | Longest gate chain |
|---|---|---|---|---|
| off | off | 12,582 | – | 50 |
| off | on | 15,644 | +3,062 | 53 |
| on | off | 17,324 | +4,742 | 65 |
| on | on | 17,768 | +5,186 | 66 |

- **About 2,600 cells are shared**: the third read port, `rd` forwarding and
  the accumulator adder, needed by either instruction. DOT4's four
  multipliers add about 2,100 more, and TMAC only about 440.
- **DOT4 lengthens the longest path by about 30%**, from 50 to 65 gates. The
  path now runs from the forwarding logic through the multipliers into the
  EX/MEM register, so DOT4 will probably limit the clock speed. Phase 5 will
  measure it in nanoseconds. If it's too slow, DOT4 could be split over two
  cycles.
- **TMAC gets 2.1× for only 3% more gate depth**, the better speed-for-cost
  trade-off.

## How it was checked

1. **riscv-tests** on all 7 configurations. They include bypass tests that
   place 0, 1 and 2 instructions between a producer and its consumer.
2. **Instruction counts**: every test and benchmark retires the same number
   of instructions on all 7 configurations. Only the cycle count may change.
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
7. **Custom instruction unit test** (`tb_custom_ext.sv`): 41,240 bit-exact
   checks against a reference model written with plain integer arithmetic.
   They cover corner bytes (−128, 127, −1, 0) in every lane, all 256 weight
   bytes in every position, accumulator overflow, and 40,000 random cases.
   **It found a real bug**: TMAC's sum was 10 bits wide, but four
   activations of −128 times weights of −1 give +512, one more than 10
   signed bits can hold. The sum is now 11 bits.
8. **Directed pipeline test** (`sw/tests/custom.S`, generated by
   `scripts/gen_custom_test.py` with answers computed in Python): 21 cases,
   run on all 7 configurations. They cover back-to-back accumulation with 0-3
   instructions between, operands produced by the previous instruction, a
   load feeding the accumulator directly, `rd` = `rs1`, `rd` = `x0`, and
   storing or branching on the result straight away.
9. **Injected custom-instruction bugs:**

   | Injected bug | Caught by |
   |---|---|
   | Accumulator (`rd`) not forwarded | `custom.S` on forwarding configs (test 12) |
   | Hazard unit ignores `rd` as a source | `custom.S` on all pipeline configs |
   | No WB→ID bypass for `rd` | `custom.S` on all pipeline configs |
   | TMAC weight −1 treated as +1 | Unit test, `custom.S` |
   | DOT4 top lane multiplied unsigned | Unit test, `custom.S`, `dot4` benchmark |

   The `dot4` benchmark alone missed all three hazard bugs, because the
   compiler always leaves a few instructions between accumulations. That's
   why the directed test exists.

## Notes and deviations from the proposal

- **No custom Python assembler:** the GNU toolchain builds the tests and the
  C benchmarks, and encodes CUSTOM-0 with `.insn r 0x0B, ...`. The only
  Python is the test generator, which computes expected answers.
- **Both DOT4 and TMAC**, where the proposal had one or the other. Both
  accumulate into `rd`, which needs a third register-file read port. The
  proposal didn't plan for that, but it makes each instruction do 4
  multiply-accumulates instead of 4 multiplies and a separate add.
- **Include file instead of a package:** older Yosys can't parse
  `import pkg::*`.
- **No `pipeline_regs.sv`:** the pipeline registers are explicit `always_ff`
  blocks in `core_pipeline.sv`, each labelled. They're easier to follow and
  explain than a generic register module fed by long concatenations.
- **Memory still reads combinationally**, so both cores share one test bench.
  Phase 3 puts the data cache and a 10-cycle memory behind `dmem_*` and adds a
  pipeline-wide stall.
- **No `mul` or `div` in RV32I:** the benchmarks avoid `%` and `/`, and `dot`
  multiplies with shift-and-add (`mul32`). That's the fair baseline *for
  RV32I*, but it flatters DOT4 compared with a core that has the M extension
  (see [Custom instructions](#custom-instructions-phase-4)).
- **Simulator pitfall found during Phase 2:** a function called from an
  `assign` must take every signal it reads as an argument. Otherwise the
  simulator doesn't re-evaluate it when those signals change. This broke
  forwarding until it was fixed; see the comment in `forwarding_unit.sv`.

## Next: Phase 5 (RTL-to-GDS)

1. `orfs/config.mk` and `orfs/constraint.sdc` for `cpu_top` on NanGate45
2. Decide the cache arrays: flip-flops (simple, large) or ORFS `fakeram45`
   macros
3. Run synthesis, floorplan, placement, clock tree, routing and DRC
4. Report area, utilisation, worst negative slack, maximum frequency and the
   critical path. Check whether it's DOT4, as the gate depth suggests.
5. Power from OpenROAD using simulation switching activity, then energy per
   dot product for DOT4, TMAC and the baseline
6. Combine with the CPI results to compare real execution time:
   instructions × CPI × clock period
