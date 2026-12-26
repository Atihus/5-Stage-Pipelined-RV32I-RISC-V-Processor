#!/usr/bin/env python3
"""Run every benchmark on every core configuration and print a CPI table.

usage: bench_table.py <build_dir> <bench1> [bench2 ...]
Expects <build_dir>/sim_<config>.vvp and <build_dir>/bench/<bench>.hex.
Writes the full results to <build_dir>/bench_results.csv as well.
"""

import re
import subprocess
import sys

CONFIGS = [
    ("single",     "single-cycle"),
    ("nofwd_nobp", "5-stage, no fwd, no BP"),
    ("fwd_nobp",   "5-stage, fwd, no BP"),
    ("nofwd_bp",   "5-stage, no fwd, BHT+BTB"),
    ("fwd_bp",     "5-stage, fwd, BHT+BTB"),
    ("nocache",    "  + 10-cycle memory, no cache"),
    ("cache",      "  + 10-cycle memory, 1 KB L1"),
]

RESULT = re.compile(r"^(PASS|FAIL)\s+cycles=(\d+) instr=(\d+) CPI=([\d.]+)")
STATS = re.compile(r"^STATS load_use=(\d+) raw_stall=(\d+) mispredict=(\d+) control=(\d+)")
CACHE = re.compile(r"^CACHE access=(\d+) miss=(\d+) writeback=(\d+) stall_cycles=(\d+)")


def run(build: str, cfg: str, bench: str) -> dict:
    out = subprocess.run(
        ["vvp", "-n", f"{build}/sim_{cfg}.vvp", f"+HEX={build}/bench/{bench}.hex",
         "+MAXCYC=2000000"],
        capture_output=True, text=True).stdout
    r = {"ok": False, "cycles": 0, "instr": 0, "cpi": 0.0,
         "load_use": 0, "raw_stall": 0, "mispredict": 0, "control": 0,
         "access": 0, "miss": 0, "writeback": 0, "stall_cycles": 0}
    for line in out.splitlines():
        if m := RESULT.match(line):
            r.update(ok=m[1] == "PASS", cycles=int(m[2]), instr=int(m[3]), cpi=float(m[4]))
        if m := STATS.match(line):
            r.update(load_use=int(m[1]), raw_stall=int(m[2]),
                     mispredict=int(m[3]), control=int(m[4]))
        if m := CACHE.match(line):
            r.update(access=int(m[1]), miss=int(m[2]),
                     writeback=int(m[3]), stall_cycles=int(m[4]))
    return r


def main() -> None:
    build, benches = sys.argv[1], sys.argv[2:]
    results = {(b, c): run(build, c, b) for b in benches for c, _ in CONFIGS}

    # CPI table
    width = max(len(name) for _, name in CONFIGS)
    print(f"\nCPI (lower is better; single-cycle is always 1.000)")
    print(f"The first five rows use ideal 1-cycle memory.\n")
    print(f"  {'configuration':<{width}}  " + "  ".join(f"{b:>9}" for b in benches))
    for cfg, name in CONFIGS:
        cells = []
        for b in benches:
            r = results[(b, cfg)]
            cells.append(f"{r['cpi']:9.3f}" if r["ok"] else f"{'FAIL':>9}")
        print(f"  {name:<{width}}  " + "  ".join(cells))

    # where the lost cycles go, for the best configuration
    print(f"\nWhere the extra cycles go (5-stage, fwd, BHT+BTB)\n")
    print(f"  {'benchmark':<9}  {'instr':>7}  {'cycles':>7}  {'load-use':>8}  "
          f"{'mispredicts':>11}  {'of control':>10}  {'BP accuracy':>11}")
    for b in benches:
        r = results[(b, "fwd_bp")]
        acc = 100.0 * (1 - r["mispredict"] / r["control"]) if r["control"] else 0.0
        print(f"  {b:<9}  {r['instr']:>7}  {r['cycles']:>7}  {r['load_use']:>8}  "
              f"{r['mispredict']:>11}  {r['control']:>10}  {acc:>10.1f}%")

    # memory system
    print(f"\nData memory system (5-stage, fwd, BHT+BTB; main memory latency 10 cycles)\n")
    print(f"  {'benchmark':<9}  {'config':<8}  {'accesses':>8}  {'misses':>6}  {'miss rate':>9}  "
          f"{'writebacks':>10}  {'stall cyc':>9}  {'AMAT':>6}  {'cycles':>7}  {'speedup':>7}")
    for b in benches:
        base = results[(b, "nocache")]["cycles"]
        for c in ("nocache", "cache"):
            r = results[(b, c)]
            n = r["access"]
            rate = 100.0 * r["miss"] / n if n else 0.0
            # AMAT in cycles: 1 cycle in MEM plus the average stall per access
            amat = 1.0 + r["stall_cycles"] / n if n else 0.0
            sp = base / r["cycles"] if r["cycles"] else 0.0
            print(f"  {b:<9}  {c:<8}  {n:>8}  {r['miss']:>6}  {rate:>8.1f}%  "
                  f"{r['writeback']:>10}  {r['stall_cycles']:>9}  {amat:>6.2f}  {r['cycles']:>7}  {sp:>6.2f}x")

    # custom instructions: baseline vs the version using DOT4 / TMAC
    pairs = [(base, new) for base, new in (("dot", "dot4"), ("tmac_base", "tmac"))
             if base in benches and new in benches]
    if pairs:
        print(f"\nCustom instructions (whole program, including data setup; same result,")
        print(f"checked against the host reference)\n")
        print(f"  {'kernel':<22}  {'config':<8}  {'baseline instr':>14}  {'custom instr':>12}  "
              f"{'baseline cyc':>12}  {'custom cyc':>10}  {'speedup':>7}")
        for base, new in pairs:
            for c in ("fwd_bp", "cache"):
                rb, rn = results[(base, c)], results[(new, c)]
                sp = rb["cycles"] / rn["cycles"] if rn["cycles"] else 0.0
                name = f"{base} -> {new}"
                print(f"  {name:<22}  {c:<8}  {rb['instr']:>14}  {rn['instr']:>12}  "
                      f"{rb['cycles']:>12}  {rn['cycles']:>10}  {sp:>6.2f}x")

    # sanity: the same program must retire the same instructions on every core
    problems = [b for b in benches
                if len({results[(b, c)]["instr"] for c, _ in CONFIGS}) != 1
                or not all(results[(b, c)]["ok"] for c, _ in CONFIGS)]
    print()
    if problems:
        print(f"  PROBLEM: failed or mismatched instruction counts: {', '.join(problems)}")
    else:
        print("  All benchmarks passed on every configuration, with identical "
              "instruction counts.")

    with open(f"{build}/bench_results.csv", "w") as f:
        f.write("benchmark,config,pass,cycles,instr,cpi,load_use,raw_stall,mispredict,"
                "control,dc_access,dc_miss,dc_writeback,dc_stall_cycles\n")
        for (b, c), r in results.items():
            f.write(f"{b},{c},{int(r['ok'])},{r['cycles']},{r['instr']},{r['cpi']},"
                    f"{r['load_use']},{r['raw_stall']},{r['mispredict']},{r['control']},"
                    f"{r['access']},{r['miss']},{r['writeback']},{r['stall_cycles']}\n")
    print(f"  Full results: {build}/bench_results.csv\n")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
