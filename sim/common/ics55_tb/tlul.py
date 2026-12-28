"""TL-UL host driver for cocotb, talking to flattened TL-UL ports (sim/common/tl_port.svh).

A port-name prefix lets one test bench expose several TL-UL ports.

Supports Get / PutFullData / PutPartialData with full TL-UL bus integrity
(command + data integrity on the A channel, response + data integrity checks
on the D channel). Integrity can be corrupted on purpose for negative tests.
One transaction is outstanding at a time and the D channel is only sampled
while a transaction is in flight, so the host costs nothing when idle.
"""

from dataclasses import dataclass

from cocotb.triggers import Lock, ReadOnly, RisingEdge

from . import secded
MUBI4_FALSE = 0x9

OP_PUT_FULL_DATA = 0
OP_PUT_PARTIAL_DATA = 1
OP_GET = 4

OP_ACCESS_ACK = 0
OP_ACCESS_ACK_DATA = 1


class TlulError(Exception):
    """A TL-UL response came back with d_error set (and it was not allowed)."""


class TlulIntegrityError(Exception):
    """A D-channel response failed its integrity check."""


@dataclass
class TlResponse:
    opcode: int
    size: int
    source: int
    data: int
    error: bool
    rsp_intg: int
    data_intg: int

    @property
    def rsp_intg_ok(self) -> bool:
        return self.rsp_intg == secded.rsp_intg(self.opcode, self.size,
                                                 int(self.error))

    @property
    def data_intg_ok(self) -> bool:
        return self.data_intg == secded.data_intg(self.data)


class _Prefixed:
    """Attribute access d.tl_a_valid -> dut.<prefix>a_valid."""

    def __init__(self, dut, prefix: str):
        object.__setattr__(self, "_dut", dut)
        object.__setattr__(self, "_prefix", prefix)

    def __getattr__(self, name: str):
        if name.startswith("tl_"):
            name = self._prefix + name[3:]
        return getattr(self._dut, name)


class TlulHost:
    def __init__(self, dut, clk, prefix: str = "tl_", check_rsp_intg: bool = True,
                 check_data_intg: bool = True):
        self.dut = _Prefixed(dut, prefix)
        self.clk = clk
        self.check_rsp_intg = check_rsp_intg
        self.check_data_intg = check_data_intg
        self._lock = Lock()
        self._source = 0
        self.idle()

    def idle(self) -> None:
        d = self.dut
        d.tl_a_valid.value = 0
        d.tl_a_opcode.value = 0
        d.tl_a_param.value = 0
        d.tl_a_size.value = 0
        d.tl_a_source.value = 0
        d.tl_a_address.value = 0
        d.tl_a_mask.value = 0
        d.tl_a_data.value = 0
        d.tl_a_user_instr_type.value = MUBI4_FALSE
        d.tl_a_user_cmd_intg.value = 0
        d.tl_a_user_data_intg.value = 0
        d.tl_d_ready.value = 1

    def flush(self) -> None:
        """Kept for API compatibility (no response queue any more)."""

    def _sample_d(self) -> TlResponse:
        d = self.dut
        return TlResponse(
            opcode=int(d.tl_d_opcode.value),
            size=int(d.tl_d_size.value),
            source=int(d.tl_d_source.value),
            data=int(d.tl_d_data.value),
            error=bool(d.tl_d_error.value),
            rsp_intg=int(d.tl_d_user_rsp_intg.value),
            data_intg=int(d.tl_d_user_data_intg.value))

    async def transaction(self, opcode: int, address: int, data: int = 0,
                          mask: int = 0xF, size: int = 2,
                          instr_type: int = MUBI4_FALSE,
                          corrupt_cmd_intg: int = 0,
                          corrupt_data_intg: int = 0,
                          timeout_cycles: int = 10000) -> TlResponse:
        """Issue one A-channel request and wait for its D-channel response.

        corrupt_cmd_intg / corrupt_data_intg are XOR masks applied to the
        computed integrity bits (non-zero values produce a bad integrity).
        """
        async with self._lock:
            d = self.dut
            source = self._source
            self._source = (self._source + 1) & 0xFF

            await RisingEdge(self.clk)
            d.tl_a_opcode.value = opcode
            d.tl_a_param.value = 0
            d.tl_a_size.value = size
            d.tl_a_source.value = source
            d.tl_a_address.value = address
            d.tl_a_mask.value = mask
            d.tl_a_data.value = data
            d.tl_a_user_instr_type.value = instr_type
            d.tl_a_user_cmd_intg.value = \
                secded.cmd_intg(instr_type, address, opcode, mask) ^ corrupt_cmd_intg
            d.tl_a_user_data_intg.value = \
                secded.data_intg(data) ^ corrupt_data_intg
            d.tl_a_valid.value = 1

            accepted = False
            rsp = None
            for _ in range(timeout_cycles):
                await ReadOnly()
                accept_now = not accepted and d.tl_a_ready.value == 1
                # d_ready is always 1, so a valid D beat completes at the
                # next edge. It can at the earliest coincide with acceptance.
                if (accepted or accept_now) and d.tl_d_valid.value == 1:
                    rsp = self._sample_d()
                await RisingEdge(self.clk)
                if accept_now:
                    accepted = True
                    d.tl_a_valid.value = 0
                if rsp is not None:
                    break
            else:
                d.tl_a_valid.value = 0
                raise TimeoutError(f"TL-UL timeout @0x{address:x} "
                                   f"({'no response' if accepted else 'a_ready low'})")
            if rsp.source != source:
                raise AssertionError(
                    f"TL-UL d_source mismatch: sent {source}, got {rsp.source}")
            if self.check_rsp_intg and not rsp.rsp_intg_ok:
                raise TlulIntegrityError(
                    f"bad rsp_intg @0x{address:x}: {rsp}")
            if (self.check_data_intg and rsp.opcode == OP_ACCESS_ACK_DATA
                    and not rsp.data_intg_ok):
                raise TlulIntegrityError(
                    f"bad d_user.data_intg @0x{address:x}: {rsp}")
            return rsp

    async def read32(self, address: int, allow_error: bool = False,
                     **kwargs) -> int:
        rsp = await self.transaction(OP_GET, address, **kwargs)
        if rsp.error and not allow_error:
            raise TlulError(f"d_error on read @0x{address:x}")
        return rsp.data

    async def write32(self, address: int, data: int, mask: int = 0xF,
                      allow_error: bool = False, **kwargs) -> TlResponse:
        opcode = OP_PUT_FULL_DATA if mask == 0xF else OP_PUT_PARTIAL_DATA
        rsp = await self.transaction(opcode, address, data & 0xFFFF_FFFF,
                                     mask=mask, **kwargs)
        if rsp.error and not allow_error:
            raise TlulError(f"d_error on write @0x{address:x}")
        return rsp
