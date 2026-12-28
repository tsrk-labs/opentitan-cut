"""trng_edn standalone: the simulation ring model converges and the core fills
its 512-bit word (run: python3 sim/trng/test_trng.py)."""
import os
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "common"))


@cocotb.test()
async def fills_word(dut):
    cocotb.start_soon(Clock(dut.clk_i, 20, unit="ns").start())
    dut.tl_i.value = 0
    dut.edn_i.value = 0
    dut.rst_ni.value = 0
    await ClockCycles(dut.clk_i, 5)
    dut.rst_ni.value = 1
    for _ in range(40):
        await Timer(20, "us")
        if int(dut.buf_valid.value):
            break
    assert int(dut.buf_valid.value), "no 512-bit word after 800 us"
    assert not int(dut.core_fail.value), "health test failed"
    dut._log.info(f"word 0 = 0x{int(dut.cur_word.value):08x}")


if __name__ == "__main__":
    os.environ["SIM_PUBLIC"] = "1"      # the test reads internal signals
    from ics55_tb.runner import ROOT, run
    run(name="trng", toplevel="trng_edn", filelist=ROOT / "filelists/sim.f",
        extra_sources=[], test_module="test_trng", test_dir=HERE)
