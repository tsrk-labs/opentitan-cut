#!/usr/bin/env python3
"""Build a top_ics55 boot image (sw/include/boot_image.h) from an ELF.

The payload is the ELF's loadable bytes from its lowest to highest load
address (gaps zero-filled); load_addr is the lowest address, entry the ELF
entry point. Outputs the raw flash image (.bin: header, padding to 0x100,
payload) and optionally a byte-per-line hex file for the simulation flash model.
"""

import argparse
import struct
import zlib
from pathlib import Path

from elftools.elf.elffile import ELFFile

MAGIC = 0x35534349
VERSION = 1
PAYLOAD_OFFSET = 0x100
FLAG_PSRAM_INIT = 1 << 0
FLAG_PSRAM_CFG_VALID = 1 << 1


def elf_payload(path: Path) -> tuple[int, bytes, int]:
    with path.open("rb") as f:
        elf = ELFFile(f)
        segs = [s for s in elf.iter_segments()
                if s["p_type"] == "PT_LOAD" and s["p_filesz"] > 0]
        lo = min(s["p_paddr"] for s in segs)
        hi = max(s["p_paddr"] + s["p_filesz"] for s in segs)
        buf = bytearray(hi - lo)
        for s in segs:
            off = s["p_paddr"] - lo
            buf[off:off + s["p_filesz"]] = s.data()
        while len(buf) % 4:
            buf.append(0)
        return lo, bytes(buf), elf.header["e_entry"]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("elf", type=Path)
    ap.add_argument("-o", "--out", type=Path, required=True, help="flash image .bin")
    ap.add_argument("--hex", type=Path, help="also write a byte-per-line hex file")
    ap.add_argument("--psram-init", action="store_true",
                    help="initialise the PSRAM even if the image loads elsewhere")
    ap.add_argument("--psram-cfg", nargs=4, type=lambda x: int(x, 0),
                    metavar=("CTRL", "CMD", "WAIT", "MR"),
                    help="PSRAM controller settings instead of the ROM defaults")
    args = ap.parse_args()

    load, payload, entry = elf_payload(args.elf)
    flags = FLAG_PSRAM_INIT if args.psram_init else 0
    cfg = [0, 0, 0, 0]
    if args.psram_cfg:
        flags |= FLAG_PSRAM_CFG_VALID
        cfg = args.psram_cfg
    body = struct.pack("<11I4I", MAGIC, VERSION, load, len(payload), entry,
                       zlib.crc32(payload), flags, *cfg, 0, 0, 0, 0)
    hdr = body + struct.pack("<I", zlib.crc32(body))
    assert len(hdr) == 64
    image = hdr + bytes(PAYLOAD_OFFSET - len(hdr)) + payload
    args.out.write_bytes(image)
    if args.hex:
        args.hex.write_text("".join(f"{b:02x}\n" for b in image))
    print(f"{args.out}: load 0x{load:08x} len {len(payload)} entry 0x{entry:08x} "
          f"flags 0x{flags:x}")


if __name__ == "__main__":
    main()
