#!/usr/bin/env python3
"""Flip bits in one payload byte of a flash image (.hex), for the uart_boot test."""
import sys

lines = open(sys.argv[1]).read().split()
k = 0x100 + 0x40                       # inside the payload
lines[k] = f"{int(lines[k], 16) ^ 0x5A:02x}"
open(sys.argv[2], "w").write("\n".join(lines) + "\n")
