# Makefile - RV32I core, Phase 1 (single-cycle)
#
#   make unit        ALU and register-file unit tests
#   make test        build and run the official rv32ui riscv-tests
#   make run T=add   run one test (add VCD=1 for waveforms, TRACE=1 for a trace)
#   make lint        Verilator lint with all warnings on
#   make synth       Yosys generic synthesis + cell count
#   make clean
#
# macOS (Homebrew) toolchain prefix is riscv64-elf-.
# On Ubuntu use:  make test RISCV_PREFIX=riscv64-unknown-elf-

RISCV_PREFIX ?= riscv64-elf-
CC       := $(RISCV_PREFIX)gcc
OBJCOPY  := $(RISCV_PREFIX)objcopy
OBJDUMP  := $(RISCV_PREFIX)objdump
IVERILOG ?= iverilog
VVP      ?= vvp
PYTHON   ?= python3

RVTESTS_DIR ?= third_party/riscv-tests
BUILD       := build

RTL := rtl/alu.sv \
       rtl/regfile.sv \
       rtl/imm_gen.sv \
       rtl/decoder.sv \
       rtl/branch_comp.sv \
       rtl/lsu.sv \
       rtl/core_single_cycle.sv

TOP := core_single_cycle

# fence_i needs self-modifying code (writable instruction memory);
# ma_data tests misaligned access, which this core does not support.
SKIP  := fence_i ma_data
TESTS := $(filter-out $(SKIP),$(basename $(notdir $(wildcard $(RVTESTS_DIR)/isa/rv32ui/*.S))))

CFLAGS := -march=rv32i -mabi=ilp32 -static -nostdlib -nostartfiles -Wl,--no-warn-rwx-segments \
          -T sw/link.ld -I sw/env -I $(RVTESTS_DIR)/isa/macros/scalar

IVFLAGS := -g2012 -Wall -Wno-timescale -Wno-sensitivity-entire-vector -I rtl

.SECONDARY:
.PHONY: all unit test run lint synth riscv-tests clean
all: unit test

# ---------------- fetch the official tests ----------------
riscv-tests: $(RVTESTS_DIR)/isa/rv32ui/add.S
$(RVTESTS_DIR)/isa/rv32ui/add.S:
	git clone --depth 1 https://github.com/riscv-software-src/riscv-tests.git $(RVTESTS_DIR)

# ---------------- simulators ----------------
$(BUILD)/sim_core.vvp: rtl/rv32i_defs.svh $(RTL) tb/mem_model.sv tb/tb_core.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $(filter %.sv,$^)

$(BUILD)/tb_alu.vvp: rtl/rv32i_defs.svh rtl/alu.sv tb/tb_alu.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $(filter %.sv,$^)

$(BUILD)/tb_regfile.vvp: rtl/regfile.sv tb/tb_regfile.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $(filter %.sv,$^)

unit: $(BUILD)/tb_alu.vvp $(BUILD)/tb_regfile.vvp
	$(VVP) -n $(BUILD)/tb_alu.vvp
	$(VVP) -n $(BUILD)/tb_regfile.vvp

# ---------------- test programs ----------------
$(BUILD)/tests/%.elf: $(RVTESTS_DIR)/isa/rv32ui/%.S sw/env/riscv_test.h sw/link.ld | $(BUILD)/tests
	$(CC) $(CFLAGS) $< -o $@

$(BUILD)/tests/%.hex: $(BUILD)/tests/%.elf scripts/bin2hex.py
	$(OBJCOPY) -O binary $< $(@:.hex=.bin)
	$(PYTHON) scripts/bin2hex.py $(@:.hex=.bin) $@
	$(OBJDUMP) -d $< > $(@:.hex=.dump)

HEXES := $(addprefix $(BUILD)/tests/,$(addsuffix .hex,$(TESTS)))

test: riscv-tests $(BUILD)/sim_core.vvp $(HEXES)
	@pass=0; fail=0; \
	for t in $(TESTS); do \
	  r=$$($(VVP) -n $(BUILD)/sim_core.vvp +HEX=$(BUILD)/tests/$$t.hex | grep -E "PASS|FAIL"); \
	  printf "  %-8s %s\n" $$t "$$r"; \
	  case "$$r" in PASS*) pass=$$((pass+1));; *) fail=$$((fail+1));; esac; \
	done; \
	echo "----------------------------------------"; \
	echo "  $$pass passed, $$fail failed"; \
	test $$fail -eq 0

run: $(BUILD)/sim_core.vvp $(BUILD)/tests/$(T).hex
	$(VVP) -n $(BUILD)/sim_core.vvp +HEX=$(BUILD)/tests/$(T).hex $(if $(VCD),+VCD) $(if $(TRACE),+TRACE)

# ---------------- static checks ----------------
lint:
	verilator --lint-only -Wall -Irtl --top-module $(TOP) $(RTL)

synth: | $(BUILD)
	yosys -q -p "read_verilog -sv -I rtl $(RTL); synth -top $(TOP); tee -o $(BUILD)/synth_stat.txt stat"
	@tail -n 40 $(BUILD)/synth_stat.txt

$(BUILD) $(BUILD)/tests:
	mkdir -p $@

clean:
	rm -rf $(BUILD) dump.vcd
