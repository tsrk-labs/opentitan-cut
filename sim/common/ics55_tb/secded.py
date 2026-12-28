"""Inverted Hsiao SECDED encoders used by TL-UL bus integrity.

Bit-exact ports of prim_secded_inv_39_32_enc / prim_secded_inv_64_57_enc from
rtl/prim_secded_pkg.sv, plus the TL-UL helpers
from tlul_pkg (get_cmd_intg, get_data_intg, get_rsp_intg).
"""

_MASKS_39_32 = (
    0x002606BD25, 0x00DEBA8050, 0x00413D89AA, 0x0031234ED1,
    0x00C2C1323B, 0x002DCC624C, 0x0098505586,
)
_INV_39_32 = 0x2A00000000

_MASKS_64_57 = (
    0x0103FFF800007FFF, 0x017C1FF801FF801F, 0x01BDE1F87E0781E1,
    0x01DEEE3B8E388E22, 0x01EF76CDB2C93244, 0x01F7BB56D5525488,
    0x01FBDDA769A46910,
)
_INV_64_57 = 0x5400000000000000


def _parity(x: int) -> int:
    return bin(x).count("1") & 1


def enc_inv_39_32(data: int) -> int:
    """Return the 39-bit codeword for 32-bit data."""
    word = data & 0xFFFF_FFFF
    for i, mask in enumerate(_MASKS_39_32):
        word |= _parity(word & mask) << (32 + i)
    return word ^ _INV_39_32


def enc_inv_64_57(data: int) -> int:
    """Return the 64-bit codeword for 57-bit data."""
    word = data & ((1 << 57) - 1)
    for i, mask in enumerate(_MASKS_64_57):
        word |= _parity(word & mask) << (57 + i)
    return word ^ _INV_64_57


def data_intg(data: int) -> int:
    """tlul_pkg::get_data_intg: 7 check bits over 32 data bits."""
    return enc_inv_39_32(data) >> 32


def cmd_intg(instr_type: int, address: int, opcode: int, mask: int) -> int:
    """tlul_pkg::get_cmd_intg over {instr_type, addr, opcode, mask}."""
    payload = ((instr_type & 0xF) << 39) | ((address & 0xFFFF_FFFF) << 7) | \
              ((opcode & 0x7) << 4) | (mask & 0xF)
    return enc_inv_64_57(payload) >> 57


def rsp_intg(opcode: int, size: int, error: int) -> int:
    """tlul_pkg::get_rsp_intg over {d_opcode, d_size, d_error}."""
    payload = ((opcode & 0x7) << 3) | ((size & 0x3) << 1) | (error & 1)
    return enc_inv_64_57(payload) >> 57
