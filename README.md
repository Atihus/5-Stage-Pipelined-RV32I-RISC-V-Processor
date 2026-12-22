# RV32I RISC-V Core: Phase 1 (Single-Cycle)

Phase 1 of *5-Stage Pipelined RV32I Processor with L1 Data Cache and Custom
AI/DSP Instruction Extension*. This is a single-cycle core that runs the
complete RV32I base integer instruction set.

**Status:** passes all 41 applicable official `riscv-tests` (rv32ui), the ALU
and register-file unit tests, and Verilator lint with all warnings enabled. It
synthesises in Yosys to about 8.2k generic cells, including 1,056 flip-flops.

## Layout

```
rtl/
  rv32i_defs.svh        shared constants (opcodes, ALU ops, control encodings)
  alu.sv                10-operation ALU
  regfile.sv            32 x 32 register file, x0 hardwired to zero
  imm_gen.sv            I/S/B/U/J immediates
  decoder.sv            main control decoder
  branch_comp.sv        branch condition check
  lsu.sv                byte/halfword lanes, strobes, sign extension
  core_single_cycle.sv  top level that connects the modules
tb/
  tb_alu.sv             20k self-checking ALU vectors against a reference model
  tb_regfile.sv         register-file checks against a shadow copy
  mem_model.sv          64 KB unified memory, combinational reads
  tb_core.sv            runs one program and reports PASS/FAIL, cycles, instructions
sw/
  env/riscv_test.h      minimal bare-metal environment for riscv-tests
  link.ld               program at address 0
scripts/bin2hex.py      binary to $readmemh hex converter
```

## Setup on macOS (Apple Silicon)

```bash
brew install icarus-verilog verilator yosys riscv64-elf-gcc surfer
make riscv-tests          # clones the official test suite into third_party/
```

Surfer is used for waveforms because GTKWave is unreliable on recent macOS.

## Commands

| Command | What it does |
|---|---|
| `make unit` | ALU and register-file unit tests |
| `make test` | Builds and runs every rv32ui test |
| `make run T=add` | Runs one test. Add `TRACE=1` to print each instruction or `VCD=1` to write `dump.vcd`. |
| `make lint` | Verilator lint with `-Wall` |
| `make synth` | Yosys synthesis and cell count, saved to `build/synth_stat.txt` |

The Makefile assumes the Homebrew toolchain prefix `riscv64-elf-`. On Ubuntu,
add `RISCV_PREFIX=riscv64-unknown-elf-` to the command.

Open waveforms with `surfer dump.vcd`.

## How a test passes

Each test program writes to address `0x0001_0000` (`TOHOST`) when it finishes:
`1` means PASS, and `(n << 1) | 1` means test case `n` failed. The test bench
watches that address. It also stops on an illegal instruction or after a
timeout (`+MAXCYC=<n>`, default 100,000 cycles).

The standard riscv-tests environment needs CSRs and traps, which this core
doesn't have yet, so `sw/env/riscv_test.h` replaces it with the minimum
needed: start at `_start`, then write to TOHOST.

Two tests are skipped on purpose:
- `fence_i` changes its own code, which needs writable instruction memory.
- `ma_data` tests misaligned loads and stores. RV32I allows an implementation
  not to support these.

To check that the suite really catches bugs, two faults were injected:
- Making `SRA` a logical shift failed `sra`, `srai` and `lui`.
- Disabling taken branches failed 40 of the 41 tests.

## Design notes

- **Single cycle:** every instruction finishes in one clock, so CPI is exactly
  1 (cycles = instructions in every result). The clock period is set by the
  longest path: fetch, decode, register read, ALU, data memory, write-back.
  This is the baseline that Phase 2 pipelining improves on.
- **Memory interface:** separate instruction and data ports, both read
  combinationally. Phase 2 changes this to synchronous memory.
- **FENCE, ECALL and EBREAK** are decoded as NOPs. Unknown opcodes raise
  `illegal_instr`.
- **`instret`** counts retired instructions, for the CPI and IPC comparisons
  later in the project.
- **Include file instead of a package:** Yosys 0.33 can't parse
  `import pkg::*`, so the constants are in `rv32i_defs.svh`, included inside
  each module. This works in Icarus, Verilator, every Yosys version, ORFS and
  EDA Playground.

## Toolchain change from the proposal

The proposal planned a custom Python assembler. This uses the GNU RISC-V
toolchain instead: it is already verified and it builds the official test
suite. Phase 4's CUSTOM-0 instruction can be encoded with the assembler's
`.insn` directive, for example:

```asm
.insn r 0x0B, 0, 0, a0, a1, a2    # opcode CUSTOM-0, funct3 = 0, funct7 = 0
```

## Next: Phase 2

1. Synchronous instruction and data memory
2. IF/ID, ID/EX, EX/MEM and MEM/WB pipeline registers
3. Forwarding (EX/MEM and MEM/WB to EX) and a 1-cycle load-use stall
4. Flushing on taken branches and jumps, then the 2-bit BHT with a small BTB
5. Rerun `make test`. The same 41 tests must pass, and CPI will rise above 1.
