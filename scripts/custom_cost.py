#!/usr/bin/env python3
"""Hardware cost of the custom instructions: synthesise core_pipeline with
DOT4 / TMAC each on or off and report Yosys generic cell counts and the
longest combinational path in gates (a rough timing indicator; real timing
comes from OpenROAD in Phase 5).

usage: custom_cost.py <build_dir> <rtl files...>
"""

import re
import subprocess
import sys


def run(build: str, rtl: list[str], dot4: int, tmac: int) -> tuple[int, int, str]:
    out = f"{build}/cost_{dot4}{tmac}.txt"
    script = (f"read_verilog -sv -I rtl {' '.join(rtl)}; "
              f"chparam -set DOT4_EN {dot4} -set TMAC_EN {tmac} core_pipeline; "
              f"synth -flatten -top core_pipeline; "
              f"tee -o {out} stat; tee -a {out} ltp -noff")
    subprocess.run(["yosys", "-q", "-p", script], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    text = open(out).read()
    # "Number of cells: N" (older Yosys) or "N cells" (newer)
    m = re.search(r"Number of cells:\s+(\d+)", text) or re.search(r"^\s+(\d+) cells$", text, re.M)
    cells = int(m[1]) if m else -1
    m = re.search(r"Longest topological path in \S+ \(length=(\d+)\)", text)
    depth = int(m[1]) if m else -1
    ends = re.findall(r"^\s+\d+: (\S+(?: \[\d+\])?)", text, re.M)
    path = f"{ends[0]} -> {ends[-1]}" if ends else "?"
    return cells, depth, path


def main() -> None:
    build, rtl = sys.argv[1], sys.argv[2:]
    rows = [(d, t) for d in (0, 1) for t in (0, 1)]
    res = {r: run(build, rtl, *r) for r in rows}
    base = res[(0, 0)][0]
    print("\nCustom instruction cost (core_pipeline, Yosys generic cells)\n")
    print(f"  {'DOT4':>4}  {'TMAC':>4}  {'cells':>7}  {'added':>7}  {'gate depth':>10}  longest path")
    for (d, t), (cells, depth, path) in res.items():
        print(f"  {d:>4}  {t:>4}  {cells:>7}  {cells - base:>+7}  {depth:>10}  {path}")
    shared_plus_t = res[(0, 1)][0] - base
    shared_plus_d = res[(1, 0)][0] - base
    both = res[(1, 1)][0] - base
    t_only = both - shared_plus_d
    shared = shared_plus_t - t_only
    d_only = shared_plus_d - shared
    print(f"\n  split: shared (3rd read port, rd forwarding, accumulator) ~{shared}, "
          f"DOT4 ~{d_only}, TMAC ~{t_only} cells\n")


if __name__ == "__main__":
    main()
