# Makefile - RV32I core
#
#   make unit        ALU and register-file unit tests
#   make test        run the official rv32ui riscv-tests on every core configuration
#   make run T=add   run one test (CORE=single|nofwd_nobp|fwd_nobp|nofwd_bp|fwd_bp,
#                    default fwd_bp; add VCD=1 for waveforms, TRACE=1 for a trace)
#   make bench       CPI table for the benchmarks on every configuration
#   make lint        Verilator lint with all warnings on
#   make synth       Yosys generic synthesis + cell count (TOP=cpu_top etc.)
#   make custom-cost area and gate depth with DOT4 / TMAC each on or off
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
       rtl/custom_ext.sv \
       rtl/core_single_cycle.sv \
       rtl/forwarding_unit.sv \
       rtl/hazard_unit.sv \
       rtl/branch_pred.sv \
       rtl/core_pipeline.sv \
       rtl/l1_dcache.sv \
       rtl/cpu_top.sv

TOP ?= core_pipeline

# Configurations
#   single                      single-cycle core, ideal memory
#   {no}fwd_{no}bp              5-stage core with forwarding / branch prediction
#                               switched on or off, ideal memory
#   nocache                     5-stage (fwd+bp), every data access goes to a
#                               10-cycle main memory
#   cache                       5-stage (fwd+bp) + 1 KB L1 data cache in front of
#                               the 10-cycle memory
CONFIGS := single nofwd_nobp fwd_nobp nofwd_bp fwd_bp nocache cache
CORE    ?= cache

cfg_flags = $(if $(filter single,$(1)),,-DPIPELINE \
            $(if $(filter nocache cache,$(1)),-DDCACHE -Ptb_core.CACHE_EN=$(if $(filter cache,$(1)),1,0)) \
            -Ptb_core.FWD=$(if $(findstring nofwd,$(1)),0,1) \
            -Ptb_core.BP=$(if $(findstring nobp,$(1)),0,1))

# fence_i needs self-modifying code (writable instruction memory);
# ma_data tests misaligned access, which this core does not support.
SKIP  := fence_i ma_data
TESTS := $(filter-out $(SKIP),$(basename $(notdir $(wildcard $(RVTESTS_DIR)/isa/rv32ui/*.S))))
# our own directed tests (DOT4 / TMAC), same pass/fail convention
OWN_TESTS := $(basename $(notdir $(wildcard sw/tests/*.S)))
TESTS += $(OWN_TESTS)

CFLAGS := -march=rv32i -mabi=ilp32 -static -nostdlib -nostartfiles -Wl,--no-warn-rwx-segments \
          -T sw/link.ld -I sw/env -I $(RVTESTS_DIR)/isa/macros/scalar

IVFLAGS := -g2012 -Wall -Wno-timescale -Wno-sensitivity-entire-vector -I rtl

.SECONDARY:
.PHONY: all unit test run bench lint synth custom-cost riscv-tests clean
all: unit test bench

# ---------------- fetch the official tests ----------------
riscv-tests: $(RVTESTS_DIR)/isa/rv32ui/add.S
$(RVTESTS_DIR)/isa/rv32ui/add.S:
	git clone --depth 1 https://github.com/riscv-software-src/riscv-tests.git $(RVTESTS_DIR)

# ---------------- simulators ----------------
SIM_SRC := rtl/rv32i_defs.svh $(RTL) tb/mem_model.sv tb/main_mem.sv tb/tb_core.sv

$(BUILD)/sim_%.vvp: $(SIM_SRC) | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s tb_core $(call cfg_flags,$*) -o $@ $(filter %.sv,$^)

SIMS := $(addprefix $(BUILD)/sim_,$(addsuffix .vvp,$(CONFIGS)))

$(BUILD)/tb_alu.vvp: rtl/rv32i_defs.svh rtl/alu.sv tb/tb_alu.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $(filter %.sv,$^)

$(BUILD)/tb_regfile.vvp: rtl/regfile.sv tb/tb_regfile.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $(filter %.sv,$^)

$(BUILD)/tb_custom_ext.vvp: rtl/custom_ext.sv tb/tb_custom_ext.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $^

$(BUILD)/tb_dcache_%.vvp: rtl/l1_dcache.sv tb/main_mem.sv tb/tb_dcache.sv | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s tb_dcache -Ptb_dcache.CACHE_EN=$* -o $@ $^

unit: $(BUILD)/tb_alu.vvp $(BUILD)/tb_regfile.vvp $(BUILD)/tb_custom_ext.vvp $(BUILD)/tb_dcache_1.vvp $(BUILD)/tb_dcache_0.vvp
	$(VVP) -n $(BUILD)/tb_alu.vvp
	$(VVP) -n $(BUILD)/tb_regfile.vvp
	$(VVP) -n $(BUILD)/tb_custom_ext.vvp
	$(VVP) -n $(BUILD)/tb_dcache_1.vvp
	$(VVP) -n $(BUILD)/tb_dcache_0.vvp

# ---------------- test programs ----------------
$(BUILD)/tests/%.elf: $(RVTESTS_DIR)/isa/rv32ui/%.S sw/env/riscv_test.h sw/link.ld | $(BUILD)/tests
	$(CC) $(CFLAGS) $< -o $@

$(BUILD)/tests/%.elf: sw/tests/%.S sw/env/riscv_test.h sw/link.ld | $(BUILD)/tests
	$(CC) $(CFLAGS) $< -o $@

# regenerate the DOT4 / TMAC directed test (expected values computed in Python)
sw/tests/custom.S: scripts/gen_custom_test.py
	$(PYTHON) $< > $@

$(BUILD)/tests/%.hex: $(BUILD)/tests/%.elf scripts/bin2hex.py
	$(OBJCOPY) -O binary $< $(@:.hex=.bin)
	$(PYTHON) scripts/bin2hex.py $(@:.hex=.bin) $@
	$(OBJDUMP) -d $< > $(@:.hex=.dump)

HEXES := $(addprefix $(BUILD)/tests/,$(addsuffix .hex,$(TESTS)))

test: riscv-tests $(SIMS) $(HEXES)
	@fail=0; \
	for c in $(CONFIGS); do \
	  p=0; f=0; bad=""; \
	  for t in $(TESTS); do \
	    r=$$($(VVP) -n $(BUILD)/sim_$$c.vvp +HEX=$(BUILD)/tests/$$t.hex | grep -E "^(PASS|FAIL)" | head -1); \
	    case "$$r" in PASS*) p=$$((p+1));; *) f=$$((f+1)); bad="$$bad $$t";; esac; \
	  done; \
	  printf "  %-11s %2d passed, %d failed%s\n" $$c $$p $$f "$${bad:+  ($$bad )}"; \
	  fail=$$((fail+f)); \
	done; \
	test $$fail -eq 0

run: $(BUILD)/sim_$(CORE).vvp $(BUILD)/tests/$(T).hex
	$(VVP) -n $(BUILD)/sim_$(CORE).vvp +HEX=$(BUILD)/tests/$(T).hex $(if $(VCD),+VCD) $(if $(TRACE),+TRACE)

# ---------------- C benchmarks ----------------
BENCHES := sort crc32 listwalk dot dot4 tmac_base tmac

BCFLAGS := -O2 -march=rv32i -mabi=ilp32 -static -nostdlib -nostartfiles \
           -ffreestanding -fno-builtin -fno-tree-loop-distribute-patterns \
           -Wl,--no-warn-rwx-segments -T sw/link.ld -I sw/bench

$(BUILD)/bench/%.elf: sw/bench/%.c sw/bench/crt0.S sw/bench/bench.h sw/bench/expected.h sw/link.ld | $(BUILD)/bench
	$(CC) $(BCFLAGS) sw/bench/crt0.S $< -o $@

$(BUILD)/bench/%.hex: $(BUILD)/bench/%.elf scripts/bin2hex.py
	$(OBJCOPY) -O binary $< $(@:.hex=.bin)
	$(PYTHON) scripts/bin2hex.py $(@:.hex=.bin) $@
	$(OBJDUMP) -d $< > $(@:.hex=.dump)

bench: $(SIMS) $(addprefix $(BUILD)/bench/,$(addsuffix .hex,$(BENCHES)))
	@$(PYTHON) scripts/bench_table.py $(BUILD) $(BENCHES)

# ---------------- static checks ----------------
lint:
	verilator --lint-only -Wall -Irtl --top-module $(TOP) $(RTL)

synth: | $(BUILD)
	yosys -q -p "read_verilog -sv -I rtl $(RTL); synth -top $(TOP); tee -o $(BUILD)/synth_$(TOP).txt stat"
	@tail -n 40 $(BUILD)/synth_$(TOP).txt

custom-cost: | $(BUILD)
	@$(PYTHON) scripts/custom_cost.py $(BUILD) $(RTL)

$(BUILD) $(BUILD)/tests $(BUILD)/bench:
	mkdir -p $@

clean:
	rm -rf $(BUILD) dump.vcd
