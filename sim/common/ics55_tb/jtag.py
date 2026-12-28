"""Bit-banged JTAG + RISC-V debug (DMI) host for cocotb.

Drives jtag_tck_i/tms_i/tdi_i/trst_ni and samples jtag_tdo_o of top_ics55_tb.
TCK is slow (half period = `half` clk cycles) because the chip samples TCK on
its system clock (jtag_dtm_sync: TCK <= clk/8).
"""

from cocotb.triggers import ClockCycles, ReadOnly, RisingEdge

IR_IDCODE, IR_DTMCS, IR_DMI = 0x01, 0x10, 0x11
DMI_OP_NOP, DMI_OP_READ, DMI_OP_WRITE = 0, 1, 2
ABITS = 7

# Debug module registers (RISC-V debug spec 0.13)
DMCONTROL, DMSTATUS, SBCS, SBADDRESS0, SBDATA0 = 0x10, 0x11, 0x38, 0x39, 0x3C


class JtagHost:
    def __init__(self, dut, half: int = 5):
        self.dut = dut
        self.clk = dut.clk_i
        self.half = half

    async def _clock(self, tms: int, tdi: int) -> int:
        d = self.dut
        d.jtag_tms_i.value = tms
        d.jtag_tdi_i.value = tdi
        await ClockCycles(self.clk, self.half)
        d.jtag_tck_i.value = 1
        await ClockCycles(self.clk, self.half)
        await ReadOnly()
        tdo = int(d.jtag_tdo_o.value)      # valid since the previous falling edge
        await RisingEdge(self.clk)
        d.jtag_tck_i.value = 0
        return tdo

    async def reset(self) -> None:
        d = self.dut
        d.jtag_trst_ni.value = 1
        d.jtag_tck_i.value = 0
        await ClockCycles(self.clk, 4)
        for _ in range(6):
            await self._clock(1, 0)          # Test-Logic-Reset
        await self._clock(0, 0)              # Run-Test/Idle

    async def _scan(self, value: int, length: int, ir: bool) -> int:
        # From Run-Test/Idle: Select-DR (-> Select-IR) -> Capture -> Shift
        await self._clock(1, 0)
        if ir:
            await self._clock(1, 0)
        await self._clock(0, 0)              # Capture
        await self._clock(0, 0)              # Shift
        out = 0
        for i in range(length):
            last = i == length - 1
            # TDO before this edge holds bit i (shifted out at the previous falling edge)
            tdo = await self._clock(1 if last else 0, (value >> i) & 1)
            out |= tdo << i
        await self._clock(1, 0)              # Exit1 -> Update
        await self._clock(0, 0)              # Run-Test/Idle
        return out

    async def ir(self, value: int) -> None:
        await self._scan(value, 5, ir=True)

    async def dr(self, value: int, length: int) -> int:
        return await self._scan(value, length, ir=False)

    async def idcode(self) -> int:
        await self.ir(IR_IDCODE)
        return await self.dr(0, 32)

    async def _dmi(self, addr: int, data: int, op: int) -> int:
        return await self.dr((addr << 34) | ((data & 0xFFFFFFFF) << 2) | op, ABITS + 34)

    async def dmi_read(self, addr: int, retries: int = 20) -> int:
        await self.ir(IR_DMI)
        await self._dmi(addr, 0, DMI_OP_READ)
        for _ in range(retries):
            await ClockCycles(self.clk, 50)
            r = await self._dmi(0, 0, DMI_OP_NOP)
            if r & 3 == 0:
                return (r >> 2) & 0xFFFFFFFF
            await self.dmireset()
            await self.ir(IR_DMI)
            await self._dmi(addr, 0, DMI_OP_READ)
        raise TimeoutError(f"DMI read 0x{addr:x} busy")

    async def dmi_write(self, addr: int, data: int) -> None:
        await self.ir(IR_DMI)
        await self._dmi(addr, data, DMI_OP_WRITE)
        await ClockCycles(self.clk, 50)
        r = await self._dmi(0, 0, DMI_OP_NOP)
        if r & 3:
            raise RuntimeError(f"DMI write 0x{addr:x} status {r & 3}")

    async def dmireset(self) -> None:
        await self.ir(IR_DTMCS)
        await self.dr(1 << 16, 32)

    async def sba_read32(self, addr: int) -> int:
        # sbaccess=2 (32 bit), sbreadonaddr=1
        await self.dmi_write(SBCS, (2 << 17) | (1 << 20))
        await self.dmi_write(SBADDRESS0, addr)
        await ClockCycles(self.clk, 100)
        return await self.dmi_read(SBDATA0)
