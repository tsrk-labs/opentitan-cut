"""Build and run a cocotb test bench with Verilator.

The RTL comes from filelists/sim.f; extra sources (test bench top, models) are
appended. Results go to build/sim/.
"""

import os
import shlex
from pathlib import Path

from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parents[3]          # repo root
SIM = ROOT / "sim"


def run(*, name: str, toplevel: str, filelist: Path, extra_sources: list[Path],
        test_module: str, test_dir: Path, extra_args: list[str] | None = None,
        waves: bool = False, testcase: str | None = None,
        plusargs: list[str] | None = None, results: str | None = None,
        build: bool = True, test: bool = True) -> None:
    # SIM_PUBLIC=1: all signals VPI-visible (debug tests reading internals),
    # separate build directory. Default: only *_tb modules visible (fast).
    public = bool(os.environ.get("SIM_PUBLIC"))
    build_dir = ROOT / "build" / "sim" / (name + ("_pub" if public else os.environ.get("SIM_DIR_SUFFIX", "")))
    vis_args = [] if public else ["--no-public-flat-rw", str(SIM / "common" / "tb_public.vlt")]
    runner = get_runner("verilator")
    if build:
      runner.build(
          sources=[str(p) for p in extra_sources],
          hdl_toplevel=toplevel,
          includes=[str(SIM / "common")],
          build_args=[
              "-F", str(filelist),
              # No --timing: every model is event/clock driven; the vendored ECOS
              # PSRAM RTL's `#0.1` register delays are ignored (as in synthesis).
              "--no-timing",
              "--assert",
              "-Wno-fatal", "-Wno-lint", "-Wno-style", "-Wno-STMTDLY",
              "-Wno-UNOPTFLAT", "-Wno-MULTIDRIVEN", "-Wno-COMBDLY",
              "--x-assign", "unique", "--x-initial", "unique",
              "-O3",
              # The generated C++ is compiled with -Os by default.
              "-MAKEFLAGS", "OPT_FAST=-O2 OPT_SLOW=-O1",
              "--build-jobs", str(os.cpu_count() or 4),
              *(["--threads", os.environ["SIM_THREADS"]] if os.environ.get("SIM_THREADS") else []),
              *vis_args,
              *(extra_args or []),
              # e.g. SIM_EXTRA_ARGS="-CFLAGS -DVL_DEBUG" (trigger dump on DIDNOTCONVERGE)
              *shlex.split(os.environ.get("SIM_EXTRA_ARGS", "")),
          ],
          build_dir=str(build_dir),
          waves=waves,
          always=bool(os.environ.get("REBUILD")),
      )
    if not test:
        return
    os.environ.setdefault("PYTHONPATH", "")
    xml = runner.test(
        test_module=test_module,
        hdl_toplevel=toplevel,
        hdl_toplevel_lang="verilog",
        test_dir=str(test_dir),
        build_dir=str(build_dir),
        waves=waves,
        testcase=testcase,
        plusargs=plusargs or [],
        # results under build/, not in the source tree
        results_xml=str(build_dir / (results or "results.xml")),
        extra_env={"PYTHONPATH": f"{SIM / 'common'}:{test_dir}"},
    )
    total, failed = get_results(xml)
    if failed or not total:
        raise SystemExit(f"{name}: {failed} of {total} tests failed")
