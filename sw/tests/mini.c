// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Minimal image (small, for the UART loader test): prints a line and PASS.
#include "testlib.h"

int main(void) {
  puts_("mini image running\r\n");
  return 0;
}
