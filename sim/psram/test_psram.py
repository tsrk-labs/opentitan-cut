"""psram_tlul (ECOS octal PSRAM controller) against the APS6408L model.

Run: python3 sim/psram/test_psram.py
"""

import os
import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "common"))

from ics55_tb.tlul import TlulHost  # noqa: E402

# Controller registers (rtl/psram_define.sv)
CTRL, CMD, CCMD, WAIT, ADDR, DATA, RDAT, STAT = (4 * i for i in range(8))
PSCR_DIV8 = 1
# PSRAM_PSCR: SCK divider code (0:/4 1:/8 2:/16 3:/32); default /8.
PSCR = int(os.environ.get("PSRAM_PSCR", str(PSCR_DIV8)))
# Settings under test (also what the boot ROM will use, via the flash header).
RLC = int(os.environ.get("PSRAM_RLC", "1"))
# The controller starts write data WAIT.WLC + 1 clocks after the address phase;
# the model (sim/models/psram_opi_model.sv, ASSUME) expects WL clocks: WLC = WL - 1.
WLC = int(os.environ.get("PSRAM_WLC", "2"))
MR0 = 0x01        # variable latency, LC code 000 (LC=3), half drive
MR4 = 0x00        # WLC code 000 (WL=3)


def ctrl_word(en=1, cflg=0, pscr=PSCR, recy=4, tcsp=1, tchd=1, dqspn=PSCR):
    return (en | cflg << 1 | pscr << 2 | recy << 4 | tcsp << 12 | tchd << 14
            | dqspn << 16)


async def wait_done(cfg, dut, limit=2000):
    for _ in range(limit):
        if (await cfg.read32(STAT)) & 0x4:
            return
    raise TimeoutError("PSRAM controller never idle")


async def init(dut):
    cocotb.start_soon(Clock(dut.clk_i, 20, unit="ns").start())   # 50 MHz
    dut.rst_ni.value = 1          # 1 -> 0 -> 1: Verilator async resets need an edge
    await ClockCycles(dut.clk_i, 2)
    dut.rst_ni.value = 0
    mem = TlulHost(dut, dut.clk_i, prefix="mem_")
    cfg = TlulHost(dut, dut.clk_i, prefix="cfg_")
    await ClockCycles(dut.clk_i, 5)
    dut.rst_ni.value = 1
    await ClockCycles(dut.clk_i, 5)
    # Config mode: commands, latencies, PSRAM mode registers.
    await cfg.write32(CTRL, ctrl_word(cflg=1))
    await cfg.write32(CMD, 0x20 << 8 | 0xA0)          # linear burst read / write
    await cfg.write32(WAIT, RLC << 8 | WLC)
    for ma, val in ((0, MR0), (4, MR4)):
        await cfg.write32(CCMD, 0xC0)
        await cfg.write32(ADDR, ma)
        await cfg.write32(DATA, val)                  # starts the MR write
        await wait_done(cfg, dut)
    await cfg.write32(CTRL, ctrl_word(cflg=0))
    return mem, cfg


@cocotb.test()
async def mode_registers(dut):
    _, cfg = await init(dut)
    assert dut.u_psram.mr0.value == MR0, f"MR0 {dut.u_psram.mr0.value}"
    assert dut.u_psram.mr4.value == MR4, f"MR4 {dut.u_psram.mr4.value}"


@cocotb.test()
async def word_rw(dut):
    mem, _ = await init(dut)
    data = {}
    for a in (0x8000, 0x8004, 0x8008, 0x800C, 0x10000, 0x7FFFF8, 0x7FFFFC):
        v = random.getrandbits(32)
        await mem.write32(a, v)
        data[a] = v
    for a, v in data.items():
        got = await mem.read32(a)
        assert got == v, f"@{a:#x}: wrote {v:#010x}, read {got:#010x}"


@cocotb.test()
async def byte_rw(dut):
    mem, _ = await init(dut)
    await mem.write32(0x9000, 0x11223344)
    await mem.write32(0x9004, 0x55667788)
    await mem.write32(0x9000, 0xAA000000, mask=0x8)
    await mem.write32(0x9004, 0x000000BB, mask=0x1)
    await mem.write32(0x9004, 0x00CC0000, mask=0x4)
    assert await mem.read32(0x9000) == 0xAA223344
    assert await mem.read32(0x9004) == 0x55CC77BB


@cocotb.test()
async def random_rw(dut):
    mem, _ = await init(dut)
    shadow = {}
    rng = random.Random(1)
    for _ in range(200):
        a = 0x8000 + 4 * rng.randrange(0, 4096)
        if rng.random() < 0.5 or a not in shadow:
            v = rng.getrandbits(32)
            m = rng.choice([0xF, 0xF, 0x1, 0x3, 0xC, 0x6])
            old = shadow.get(a, None)
            if old is None and m != 0xF:
                m = 0xF
            await mem.write32(a, v, mask=m)
            if m == 0xF:
                shadow[a] = v
            else:
                bm = sum(0xFF << (8 * i) for i in range(4) if m >> i & 1)
                shadow[a] = (old & ~bm) | (v & bm)
        else:
            got = await mem.read32(a)
            assert got == shadow[a], f"@{a:#x}: exp {shadow[a]:#010x} got {got:#010x}"


if __name__ == "__main__":
    from ics55_tb.runner import ROOT, run
    model = ROOT / "sim/models/psram_opi_model.sv"
    run(name="psram", toplevel="psram_tlul_tb",
        filelist=ROOT / "filelists/sim.f",
        extra_sources=[model, HERE / "psram_tlul_tb.sv"],
        test_module="test_psram", test_dir=HERE,
        waves=bool(os.environ.get("WAVES")), testcase=os.environ.get("TESTCASE"))
