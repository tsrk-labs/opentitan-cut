#!/usr/bin/env python3
"""Binary -> 32-bit little-endian word-per-line hex ($readmemh), padded to N words."""
import sys
from pathlib import Path

data = Path(sys.argv[1]).read_bytes()
words = int(sys.argv[3]) if len(sys.argv) > 3 else (len(data) + 3) // 4
data = data.ljust(4 * words, b"\0")
if len(data) > 4 * words:
    sys.exit(f"{sys.argv[1]}: {len(data)} bytes do not fit in {words} words")
Path(sys.argv[2]).write_text(
    "".join(f"{int.from_bytes(data[i:i + 4], 'little'):08x}\n" for i in range(0, 4 * words, 4)))
