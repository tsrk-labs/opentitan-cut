"""top_ics55 boot tests (Verilator + cocotb).

Run:
  python3 sim/top/test_top.py                          # all images
  python3 sim/top/test_top.py cheriot_smoketest        # one image
  python3 sim/top/test_top.py jtag_debug               # one cocotb test
  python3 sim/top/test_top.py --no-otbn [...]          # the SoC without OTBN
The flash image for a test is chosen with the +flash plusarg (no rebuild).
"""

import os
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer, with_timeout

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "common"))
IMAGES_DIR = ROOT / "sim" / "images"      # prebuilt boot ROM and flash images
if "--no-otbn" in sys.argv:                # child processes and cocotb see the variable
    sys.argv.remove("--no-otbn")
    os.environ["NO_OTBN"] = "1"
NO_OTBN = bool(os.environ.get("NO_OTBN"))
if NO_OTBN:
    os.environ["SIM_DIR_SUFFIX"] = "_no_otbn"      # its own build directory


class UartLog:
    """Collects the chip's UART output (decoded by the SV bench)."""

    def __init__(self, dut):
        self.dut = dut
        self.text = ""
        cocotb.start_soon(self._run())

    async def _run(self):
        while True:
            await RisingEdge(self.dut.uart_rx_valid)
            self.text += chr(int(self.dut.uart_rx_byte.value))

    async def wait_for(self, *needles: str, timeout_ms: float = 50.0) -> str:
        async def poll():
            # Timer, not ClockCycles: ClockCycles costs one Python callback
            # per clock edge.
            while not any(n in self.text for n in needles):
                await Timer(20, "us")
        await with_timeout(poll(), timeout_ms, "ms")
        return next(n for n in needles if n in self.text)


async def heartbeat(dut, every_us: int = 100) -> None:
    """Log simulated time and simulation speed every `every_us` of chip time.

    cocotb logging is not buffered like the simulator's $write, so this shows
    progress of long runs (e.g. tail -f build/runs/sim_top.log).
    """
    import time
    t0 = time.monotonic()
    cycles_per_tick = every_us * 50                          # 50 MHz
    n = 0
    while True:
        await Timer(every_us, "us")
        n += 1
        wall = time.monotonic() - t0
        dut._log.info(f"heartbeat: {n * every_us} us simulated, {wall:.0f} s wall, "
                      f"{n * cycles_per_tick / max(wall, 1e-9):.0f} cycles/s")


async def start(dut, boot_mode: int = 0) -> UartLog:
    cocotb.start_soon(heartbeat(dut))
    cocotb.start_soon(Clock(dut.clk_i, 20, unit="ns").start())   # 50 MHz
    # Reset 1 -> 0 -> 1. Verilator models asynchronous resets by their falling
    # edge; flops behind a clock gate that does not run during reset (Ibex)
    # are only reset if the pad reset, and the derived rst_por/rst_sys from
    # sysctrl, actually fall. In silicon the reset is level-sensitive.
    dut.rst_ni.value = 1
    await ClockCycles(dut.clk_i, 5)
    dut.rst_ni.value = 0
    dut.boot_mode_i.value = boot_mode
    dut.uart_host_tx.value = 1
    dut.jtag_tck_i.value = 0
    dut.jtag_tms_i.value = 1
    dut.jtag_tdi_i.value = 0
    dut.jtag_trst_ni.value = 0
    log = UartLog(dut)
    await ClockCycles(dut.clk_i, 10)
    dut.rst_ni.value = 1
    return log


# Flash image -> (pass string, failure strings, timeout in ms of simulated time)
IMAGES = {
    "hello": ("PASS", ("FAIL", "trap"), 40),
    "otbn_smoke": ("PASS", ("FAIL", "trap"), 80),
    "irq_no_otbn" if NO_OTBN else "irq": ("PASS", ("FAIL", "trap"), 60),
    "cheriot_tags": ("TAGS PASS!", ("FAIL ", "CTRAP"), 40),
    "cheriot_smoketest": ("CHERIoT PASS!", ("FAIL ", "RTRAP ", "CTRAP "), 30),
    "cheriot_smoketest_epmp": ("ePMP PASS!", ("FAIL ", "RTRAP ", "CTRAP "), 30),
    "trng_dump": ("PASS", ("FAIL", "trap"), 400),
}
if NO_OTBN:
    del IMAGES["otbn_smoke"]

@cocotb.test()
async def boot_image(dut):
    """ROM -> SPI NOR -> RAM -> test image; image chosen by TEST_IMAGE (+flash plusarg)."""
    name = os.environ.get("TEST_IMAGE", "hello")
    ok, bad, timeout_ms = IMAGES[name]
    log = await start(dut)
    await log.wait_for("ICS55 boot ROM", timeout_ms=10)
    try:
        res = await log.wait_for(ok, *bad, "ROM trap", "CRC mismatch", timeout_ms=timeout_ms)
    except Exception:
        dut._log.error(f"[{name}] timeout, UART so far:\n" + log.text)
        raise
    if res != ok:
        # Let the failure report finish its line (UART: ~87 us per character).
        pos = log.text.index(res)
        for _ in range(200):
            if "\n" in log.text[pos:]:
                break
            await Timer(50, "us")
    await Timer(400, "us")
    dut._log.info(f"[{name}] UART:\n" + log.text)
    assert res == ok, log.text


@cocotb.test()
async def jtag_debug(dut):
    """JTAG -> jtag_dtm_sync -> rv_dm: IDCODE, halt/resume the hart, SBA read."""
    from ics55_tb.jtag import DMCONTROL, DMSTATUS, JtagHost
    log = await start(dut)
    await log.wait_for("jump", timeout_ms=20)
    jtag = JtagHost(dut)
    await jtag.reset()
    idcode = await jtag.idcode()
    dut._log.info(f"IDCODE 0x{idcode:08x}")
    assert idcode == 0x1C550CDF, f"IDCODE 0x{idcode:08x}"
    await jtag.dmi_write(DMCONTROL, 1)                       # dmactive
    st = await jtag.dmi_read(DMSTATUS)
    dut._log.info(f"dmstatus 0x{st:08x}")
    assert st & 0xF == 2, f"debug spec version {st & 0xF}"
    await jtag.dmi_write(DMCONTROL, (1 << 31) | 1)           # haltreq
    for _ in range(20):
        st = await jtag.dmi_read(DMSTATUS)
        if st & (1 << 9):                                    # allhalted
            break
    assert st & (1 << 9), f"hart did not halt, dmstatus 0x{st:08x}"
    chip = await jtag.sba_read32(0x40460000)                 # sysctrl CHIP_ID
    dut._log.info(f"SBA chip id 0x{chip:08x}")
    assert chip == 0x1C550001
    await jtag.dmi_write(DMCONTROL, (1 << 30) | 1)           # resumereq
    for _ in range(20):
        st = await jtag.dmi_read(DMSTATUS)
        if st & (1 << 17):                                   # allresumeack
            break
    assert st & (1 << 17), f"hart did not resume, dmstatus 0x{st:08x}"
    res = await log.wait_for("PASS", "FAIL", "trap", timeout_ms=40)
    assert res == "PASS", log.text


async def uart_send(dut, data: bytes, bit_ns: int = 8680) -> None:
    """Host -> chip UART, 8N1, 115200 baud (the ROM's NCO at 50 MHz)."""
    for b in data:
        for bit in [0] + [(b >> k) & 1 for k in range(8)] + [1]:
            dut.uart_host_tx.value = bit
            await Timer(bit_ns, "ns")


@cocotb.test()
async def uart_boot(dut):
    """Corrupted flash image -> ROM reports the CRC error and falls back to the
    UART loader -> a valid image (mini) is sent over the UART and runs."""
    log = await start(dut)
    await log.wait_for("image CRC mismatch", timeout_ms=40)
    await log.wait_for("UART load", timeout_ms=10)
    img = (IMAGES_DIR / "mini.bin").read_bytes()
    length = int.from_bytes(img[12:16], "little")
    await uart_send(dut, img[:64] + img[0x100:0x100 + length])
    res = await log.wait_for("PASS", "FAIL", "trap", "bad header", timeout_ms=40)
    await Timer(400, "us")
    dut._log.info("UART:\n" + log.text)
    assert res == "PASS", log.text
    assert log.text.count("CRC mismatch") == 1, "UART image rejected"
    assert "mini image running" in log.text


# (image, cocotb test) pairs run by default.
RUNS = [(img, "boot_image") for img in IMAGES] + [("hello", "jtag_debug"),
                                                  ("mini_corrupt", "uart_boot")]


def _run(image: str | None, test: str | None, build: bool) -> None:
    from ics55_tb.runner import run
    if image:
        os.environ["TEST_IMAGE"] = image
    run(name="top", toplevel="top_ics55_tb",
        filelist=ROOT / ("filelists/sim_no_otbn.f" if NO_OTBN else "filelists/sim.f"),
        extra_sources=[ROOT / "sim/models/psram_opi_model.sv",
                       ROOT / "sim/models/spi_nor_model.sv",
                       HERE / "xbar_main_bind.sv",
                       HERE / "top_ics55_bind.sv", HERE / "top_ics55_tb.sv"],
        test_module="test_top", test_dir=HERE,
        extra_args=[f'-GRomInitFile="{IMAGES_DIR}/rom.vmem"']
        + (["-GEnableOtbn=0"] if NO_OTBN else []),
        # +disable_assert_final_checks: the bench stops the simulation while the
        # CPU still runs, so OpenTitan's end-of-simulation checks (e.g. no
        # outstanding TL-UL request) do not apply.
        plusargs=[f"+flash={IMAGES_DIR}/{image}.hex", "+disable_assert_final_checks"]
        if image else [],
        waves=bool(os.environ.get("WAVES")), testcase=test,
        results=f"results_{image}_{test}.xml" if image else None,
        build=build, test=bool(image))


if __name__ == "__main__":
    # Build once, then run the selected (image, test) pairs as parallel
    # processes (each simulation is single-threaded). Per-run logs:
    # build/sim/top/run_<image>_<test>.log
    import subprocess
    if os.environ.get("ICS55_CHILD"):
        _run(os.environ["ICS55_IMAGE"], os.environ["ICS55_TEST"], build=False)
        sys.exit(0)
    sel = sys.argv[1:]
    runs = [r for r in RUNS if not sel or r[0] in sel or r[1] in sel]
    _run(None, None, build=True)
    logdir = ROOT / "build" / "sim" / ("top" + ("_pub" if os.environ.get("SIM_PUBLIC")
                                                else os.environ.get("SIM_DIR_SUFFIX", "")))
    procs = []
    for image, test in runs:
        log = open(logdir / f"run_{image}_{test}.log", "w")
        env = dict(os.environ, ICS55_CHILD="1", ICS55_IMAGE=image, ICS55_TEST=test)
        procs.append(((image, test), log.name,
                      subprocess.Popen([sys.executable, __file__], env=env,
                                       stdout=log, stderr=subprocess.STDOUT)))
    failed = []
    for (image, test), logname, pr in procs:
        pr.wait()
        txt = open(logname).read()
        ok = "FAIL=0" in txt and "PASS=1" in txt
        print(f"{image:28s} {test:12s} {'PASS' if ok else 'FAIL'}   {logname}", flush=True)
        if not ok:
            failed.append((image, test))
    sys.exit(1 if failed else 0)
