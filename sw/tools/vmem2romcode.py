#!/usr/bin/env python3
"""Boot ROM image (one hex word per line) -> .romcode of ics55_ecos_rom_2048x32_m8_b1:
one 32-digit binary word per line, MSB first, ascending addresses."""
import sys

words = open(sys.argv[1]).read().split()
assert len(words) == 2048, len(words)
open(sys.argv[2], "w").write("".join(f"{int(w, 16):032b}\n" for w in words))
