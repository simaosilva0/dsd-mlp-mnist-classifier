# Study notes: Lab 3 MLP classifier

Notes for the demo, the report and the exam.

1. [The problem, the numbers and the bit widths](#1-the-problem-the-numbers-and-the-bit-widths)
2. [Layer-0 datapath](#2-layer-0-datapath)
3. [Control: FSM, counters, flag chain](#3-control-fsm-counters-flag-chain)
4. [Simulating without Vivado](#4-simulating-without-vivado)
5. [Common mistakes](#common-mistakes)

## 1. The problem, the numbers and the bit widths

The circuit classifies a 28x28 image with a two-layer MLP: 784 pixels, then 128 neurons with
ReLU (`h`), then 10 scores (`o`), then argmax.

### Theory
- **MAC** (multiply-accumulate): one product added to a running sum. One image needs
  128 x 784 = 100 352 MACs in layer 0 and 10 x 128 = 1 280 in layer 1, so 101 632 in all.
  Layer 0 is 98.7 % of the work.
- **Block RAM (BRAM)**: a 36 Kbit memory block inside the FPGA. It returns one word per cycle,
  at most 72 bits wide. To read more per cycle you place several side by side with the same
  address (banks). WM0 is 28 banks x 32 bits = 112 weights per read; IM is 7 banks x 64 bits =
  112 pixels. The chip has 50 BRAMs and these two memories use 35.
- Two meanings of "row": a **memory row** is one read (112 values); a **matrix row** of `w0` is
  one neuron (784 values = 7 memory rows, because 784 = 7 x 112). So the WM0 address is `7m + r`.
- **No loss of precision** means no value can overflow for any input the formats allow, so
  widths are set by the worst case, not by the real images. With `n` signed bits the range is
  -2^(n-1) .. 2^(n-1)-1.
- Rules of thumb: an `a`-bit by `b`-bit product needs at most `a + b` bits; adding 2^k values
  needs k more bits; `>> 5` removes 5 bits.

| Value | Worst case | Bits |
|---|---|---|
| pixel x w0 | -1 920 .. 1 905 | 12 |
| sum of one row (112) | -215 040 .. 213 360 | 19 |
| `acc` (784) | -1 505 280 .. 1 493 520 | 22 |
| `h` | 0 .. 1 493 520 | 21 unsigned |
| w1 x h | -191 170 560 .. 189 677 040 | 29 |
| (w1 x h) >> 5 | -5 974 080 .. 5 927 407 | 24 |
| `o` (128 terms) | -764 682 240 .. 758 708 096 | 31 |

### Decisions
- **112 multipliers.** WM0 gives 112 weights per cycle and has to be read 896 times, so 896
  cycles is the minimum for any number of multipliers. Fewer than 112 would make the memory wait
  (56 would take about 1 800 cycles); more would sit idle.
- **914 cycles per image.** Start at tick 0, rows at ticks 1..896, `h[127]` at tick 902, last `o`
  update at 903, argmax at 904..913, `done` at 914. At 100 MHz: 9.14 us, about 109 000 images/s
  and 11.1 GMAC/s (still to be confirmed by timing in piece 5).
- **Division by 32 as `>> 5`.** It is free in hardware (take bits 28..5 of the product) and is the
  Python model's default, so the testbench can compare `o` exactly. C division rounds toward zero
  and `>> 5` rounds down, so negative products can differ by one unit. That would cost an extra
  adder per digit, and none of the 16 classifications changes.

## 2. Layer-0 datapath

`src/datapath.vhd`, top half. Each cycle one memory row (112 pixels, 112 weights) enters a
pipeline and comes out as part of one neuron's sum.

### Theory
- **Pipeline**: work split into stages with a register after each, like an assembly line. A new
  row enters every cycle, and each stage only has to fit in one clock period (10 ns).
- **Adder tree**: adding 112 values in pairs (112, 56, 28, 14, 7, 4, 2, 1) takes 7 levels instead
  of the 111 adders in a row a chain would need. Each level is one bit wider, 12 to 19 bits.
- Pixels are unsigned and weights signed; `numeric_std` cannot multiply the two, so the pixel
  gets a `'0'` in front and becomes a 5-bit signed number with the same value.

### Decisions
- **Stages P, T, S, A.** Registers after the products (`p_reg`), after tree level 3 (`t_reg`),
  after level 7 (`rowsum`) and the accumulator (`acc`). Products and seven adder levels would
  not fit in 10 ns together. Each register costs one cycle of latency but none of throughput.
- **Multipliers in LUTs, 0 DSPs.** There are 112 multipliers and only 90 DSPs, and a 5 x 8
  product is small enough that LUTs are cheap. Vivado chose this by itself.
- **The `first` trick** (from Lab 2). On row 0 of a neuron the adder uses 0 instead of `acc`, so
  there is no clear cycle between neurons. Without it, `h[1]` would include the sum of neuron 0.
- **`h_reg` after ReLU.** `acc` is overwritten by the next neuron one cycle later; `h_reg` keeps
  `h[m]` for 7 cycles for layer 1 and `hOut`. ReLU is only a test of the sign bit `acc(21)`.

## 3. Control: FSM, counters, flag chain

`src/control.vhd`. Decides when everything happens: the datapath never decides by itself.

### Theory
- **FSM** with 5 states: IDLE, RUN (896 cycles, one address per cycle), DRAIN (pipeline empties),
  ARGMAX (10 cycles), DONE. Written as two processes: a state register with synchronous reset and
  combinational next-state logic. `done` depends only on the state.
- **Flag chain** ("valid bits travel with the data"). When a row's address is sent, control
  makes three flags for it: `v0` (a real row), `f0` (row 0 of a neuron), `l0` (row 6). They are
  shifted one flip-flop per cycle, so each reaches a stage in the same cycle as its row:
  `ld_p = v(1)`, `ld_t = v(2)`, `ld_s = v(3)`, `ld_acc = v(4)`, `first = f(4)`, `ld_h = l(5)`,
  `hValid = ld_q = l(6)`, `ld_o = l(7)`.

### Decisions
- **`go` = `start` only in IDLE or DONE.** A start during a run is ignored, and from DONE a new run
  begins without reset, as the PDF asks.
- **Counters instead of multipliers.** The WM0 address `7m + r` is just `row` counting 0..895; the
  IM address `8 img + r` is `img_reg & r`, which is wiring.
- **`img` latched at start (`img_reg`).** Moving a switch during a run cannot mix two images.
- **Flags instead of one counter per stage.** Adding a pipeline stage later only makes the chain
  one flip-flop longer.

## 4. Simulating without Vivado

`scripts/gen_ghdl_mems.py` writes `ghdl/IMem_ghdl.vhd` and `ghdl/WMem0_ghdl.vhd`;
`sim_sources.txt` tells `sim.sh` to compile them instead of the course files.

### Theory
- The course memories are built from Xilinx `BRAM_SINGLE_MACRO`, which only exists inside Vivado.
  Their contents are in the `INIT_xx` strings of each bank (row 0 on the right of each string).
- A behavioural stand-in only has to match what the design sees: the same entity, ports, and data
  one clock edge after the address.

### Decisions
- **The IM model swaps the 32-bit halves of each bank word**, as the real macro does with 64-bit
  words (found by Isam in piece 1). Without it the test fails with `h[5] = 78, expected 0`, the
  same error seen in Vivado, which shows the model behaves like the real memory.
- **The models stay out of Vivado.** Vivado always uses the real files in `materials/`.
- **WMem1 is used as given:** it is plain VHDL, so GHDL compiles it.

## Common mistakes

None logged yet.
