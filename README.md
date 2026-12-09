# 5-Stage Pipelined RISC-V Processor on FPGA

A 5-stage pipelined RISC-V (RV32I + multiply/divide) processor written in Verilog, running at **100 MHz** on a Digilent **Nexys 4** (Artix-7 XC7A100T).

The demo program is a **Sudoku solver** written in RISC-V assembly. It takes puzzles over UART, draws the board on the PmodOLEDrgb, and reports solve time measured with a hardware cycle counter. It was chosen because a backtracking solver is almost entirely branches, which makes the branch predictor's effect easy to see.

Currently, work is being done to be able to run Doom: adding instruction/data caches, an external PSRAM memory controller and a VGA display interface, while optimizing critical paths to raise the clock frequency beyond 100 MHz.

## Features

- **Classic 5-stage pipeline:** IF → ID → EX → MEM → WB.
- **Hazard unit:** full forwarding (MEM→EX, WB→EX, WB→MEM for stores), load-use stalls, and flushing on branch mispredicts.
- **Dynamic branch prediction:** 64-entry 2-bit BHT plus BTB, looked up in fetch and resolved in EX. It can be switched off at runtime with **DIP[15]** to compare against static not-taken. Table updates are registered one cycle after resolve to keep the late branch outcome off the critical path.
- **Multi-cycle unit (MCycle):**
  - Multiply on the FPGA's DSP48E1 slices: a 33×33 signed multiplier covers all signedness cases, pipelined so Vivado packs it into 4 DSPs at 100 MHz. Commented out code of the original Booth Algorithm also exists which also closed the 100MHz timing.
  - Iterative restoring divider for signed and unsigned operands, with RISC-V divide-by-zero and overflow semantics.
  - The pipeline stalls on `Busy` while a multi-cycle operation runs.
- **Byte/halfword memory access:** `lb/lbu/lh/lhu/sb/sh` using byte-enable writes and lane-select with sign/zero extension.
- **Memory-mapped I/O:** UART, LEDs, DIP switches, push buttons, 7-segment display, PmodOLEDrgb, ADXL362 accelerometer, and a free-running cycle counter.

## Building

Requires Vivado (developed with 2025.2).

```
vivado -mode batch -source scripts/create_project.tcl
```

This creates `vivado/RISCV_Pipeline.xpr`. Open it, then run synthesis, implementation and bitstream generation as usual.

## Programs and testing

Programs are assembled with [RARS](https://github.com/TheThirdOne/rars) and dumped as hex text (`.text` → `AA_IROM.mem`, `.data` → `AA_DMEM.mem`, default memory configuration: text at `0x00400000`, data at `0x10010000`, MMIO at `0xFFFF0000`). To run a different program, replace the two files in `mem/` and re-run synthesis or simulation.

### Sudoku demo controls

| Input | Action |
|---|---|
| DIP[1:0] | preset: 0 easy, 1 hard, 2 brutal, 3 heavy |
| BTNC | load the selected preset and solve |
| UART RX | type 81 characters (`1`-`9`, `0` or `.` for blank) to solve a custom puzzle |
| BTNL | discard a half-typed UART puzzle |
| DIP[15] | 1 = branch prediction off |

Outputs: the board on the OLED (white = clue, green = solved), the solution and statistics over UART, and solve time in ms on the 7-segment display.

## Acknowledgements

The base templates (`Wrapper.v`, `TOP_Nexys.vhd`, the peripheral controllers and the module **skeletons**) are provided by the CG3207 teaching team (Dr. Rajesh C Panicker, NUS). Their license notices are kept in the files. Parts of the test programs and testbenches were written with AI assistance, as declared in those files.
