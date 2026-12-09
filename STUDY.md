# Study notes: Lab 3 MLP classifier

Notes for the demo, the report and the exam.

1. [The problem, the numbers and the bit widths](#1-the-problem-the-numbers-and-the-bit-widths)
2. [Layer-0 datapath](#2-layer-0-datapath)
3. [Control: FSM, counters, flag chain](#3-control-fsm-counters-flag-chain)
4. [Layer 1 and argmax](#4-layer-1-and-argmax)
5. [The top level: circuito](#5-the-top-level-circuito)
6. [The testbench](#6-the-testbench)
7. [Extreme-case memory sets](#7-extreme-case-memory-sets)
8. [The board top](#8-the-board-top)
9. [Simulating without Vivado](#9-simulating-without-vivado)
10. [Common mistakes](#common-mistakes)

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

## 4. Layer 1 and argmax

`src/datapath.vhd`, bottom half, driven by `ld_q`, `ld_o`, `clr_o` and the argmax signals from
`control.vhd`. Each `h[m]` is added into the 10 scores as soon as it comes out of layer 0, and
after the last one the circuit picks the biggest score.

### Theory
- **Overlap.** A new `h[m]` arrives every 7 cycles, and layer 1 needs one cycle per stage for it.
  Layer 1 has its own multipliers and its own memory (WM1), so it never stops layer 0. The only
  cost is one cycle at the end: `h[127]` comes out at tick 902 and the last `o` update is at 903.
- **Stage Q** (`ld_q = l(6)`, the `hValid` cycle): `q_reg[j] <= (w1[j][m] * h[m]) >> 5` for the
  10 digits at once. `h` gets a `'0'` in front to become signed (22 bits); 22 x 8 gives 30 bits,
  the real range fits in 29, and `>> 5` keeps bits 28..5, which is 24 bits.
- **Stage O** (`ld_o = l(7)`, one cycle later): `o_reg[j] <= o_reg[j] + q_reg[j]`, 31 bits each.
  `clr_o` (the cycle `start` is accepted) sets all ten to 0 and has priority.
- **WM1 timing.** The WM1 address is `hcnt`, the index of the next `h`. It changes right after
  `h[m-1]` comes out, and WM1 answers one cycle later, so row `m` is ready 5 cycles before
  `ld_q` needs it.
- **Argmax**, in state ARGMAX, counter `k` = 0..9. A 10:1 mux picks `o[k]`. At `k = 0`
  (`amax_first`) the best value becomes `o[0]` and the best index 0; at `k = 1..9` (`amax_step`)
  the best is replaced only if `o[k] > best`. `result` is the best index.

### Decisions
- **`h` in one register, no memory.** Each `h[m]` is used by layer 1 right away and never again.
  A 128-entry memory would only be needed if layer 1 ran after layer 0.
- **`o` in ten registers, no memory.** All ten are updated in the same cycle; a memory has one or
  two ports, so it could not take ten writes at once. Cost: 310 flip-flops, out of about 41 600.
- **Sequential argmax with one comparator.** 10 cycles out of 914 (about 1 %), one 31-bit
  comparator and a mux. A tree of 9 comparators would save about 6 cycles for much more logic.
- **Strict `>`.** On a tie the older, lower index stays, so the first maximum wins, as in the PDF.
- **The mux returns 0 for `k > 9`.** For one cycle after the scan `k` reaches 10 while the FSM
  enters DONE; the guard keeps the mux from indexing an `o` that does not exist.
- **`result` is only meaningful while `done = 1`.** During the scan it changes (for image 0:
  0, 3, 6) while `done` is still 0.
- **10 DSPs.** The 22 x 8 products of layer 1 are big enough that Vivado maps each one to a DSP.

## 5. The top level: circuito

`src/circuito.vhd` is wiring only: control, datapath, IMem, WMem0 and WMem1, with the ports the
PDF asks for (`clk`, `reset`, `start`, `img`, `done`, `result`, `hValid`, `hAddr`, `hOut`).

### Theory
- **A structural architecture** only instantiates entities and connects them with signals; it
  has no processes and no logic of its own. All behaviour is in `control` and `datapath`.
- **The IM half swap.** `IMem` is built from Vivado's `BRAM_SINGLE_MACRO` with 64-bit words. For
  that width the macro connects the BRAM outputs the wrong way round: the lower 32 bits of each
  stored word (pixels `k..k+7`) come out on bits 63..32, and the upper 32 bits on 31..0. Each
  pixel was then multiplied by the wrong weight.
- How it was found: image 0 gave `h[5] = 78` (expected 0) and `h[10] = 0` (expected 1708).
  Recomputing in Python under several guesses, only "halves swapped" gave exactly those values.
  Vivado's own `BRAM_SINGLE_MACRO.vhd` confirms it.

### Decisions
- **Fixed with wiring (`im_fix`).** The loop crosses the two halves of each bank back before the
  datapath, so the datapath still sees pixel `p` in bits `4p+3..4p`. It costs no hardware. WMem0
  is not affected, because 32-bit words use a different part of the macro.
- **`hAddr` also drives the WM1 address.** It is the same counter, so no extra logic is needed.
- **Extra ports `oValid`, `oAddr`, `oOut`.** They let the testbench check every `o[j]` during the
  argmax scan. They are not in the PDF list and are marked temporary; the board top leaves them
  unconnected.

## 6. The testbench

`sim/circuito_tb.vhd` classifies the 16 images back to back with no reset in between and checks
everything against `sim/mlp_expected_pkg.vhd`, which `scripts/gen_expected.py` generates from the
course Python model.

### Theory
- **Self-checking testbench:** it compares the outputs with known right answers, reports every
  mismatch and ends with PASSED or FAILED, so nobody has to read waveforms to know the result.
  (GHDL stops at the first `severity error`; Vivado keeps going and counts.)
- **Stimulus and monitors are separate processes.** `stimulus` drives the inputs and waits for
  `done`; `h_monitor` and `o_monitor` only watch the outputs on every rising edge with `hValid` or
  `oValid` = 1 and check the value and the index order (0..127, 0..9).
- **Inputs change on the falling edge**, half a cycle away from the rising edge where the
  circuit samples them, so there is never a race between the testbench and the circuit.

### Decisions
- **The monitors don't assume when a value appears.** They check every value that comes out,
  whenever it comes out. The same testbench keeps working if pipeline stages are added, and in
  the post-implementation timing simulation.
- **One error counter per process.** In VHDL a signal written by two processes has two drivers,
  which does not work for an integer, so each process counts its own errors and `stimulus` adds
  them up at the end.
- **Two kinds of correct.** `result = RESULT_EXP` means the circuit matches the model (the test
  passes); `result = TRUE_DIGIT` is the PDF's "number of correct classifications", 14 of 16,
  because the model itself gets images 2 and 7 wrong.
- **Timeout of 2000 cycles** for `done`, so a stuck FSM ends the simulation with a message
  instead of running forever.

### Restart tests (piece 3)
After the 16 images, four tests check what one run cannot show: that a new `start` works with no
reset, that a `start` during a run does nothing, and that `reset` works at any moment.

1. The same image twice (`classify(7)` twice).
2. `start` pressed again at cycle 400 with another image (`classify(3, 400, 12)`): must be
   ignored. A different image is used so that accepting it would change `result` (5 instead of 2).
3. `reset` for 2 cycles at cycle 300 of image 9 (`reset_mid_run`), then image 4 must be fully
   correct, so nothing from the interrupted run survives.
4. `hold_check(50)`: with no new start, `done` stays 1 and `result` stays the same.

Every run also checks two things:
- **`done` = 0 one cycle after `start`.** Without it, test 1 would pass even if the circuit never
  started again, because `done` and `result` would still hold the first run's (correct) values.
- **The same latency as the previous run.** A start that secretly restarted the run, or a flag
  left over from the last one, would change the cycle count. It compares with the previous run
  instead of a fixed 914, so it still works if pipeline stages are added.

Decisions:
- **`run_start`, not `start`, resets the monitors.** In test 2 the circuit correctly ignores the
  second `start`, but a monitor that reset on `start` would restart its count and report a
  correct `h[56]` as out of order. A testbench signal should say what the testbench means (a real
  run starts), not copy an input pin.
- **The tests were checked by breaking the circuit on purpose.** Accepting `start` during a run
  fails test 2 (`hAddr = 0, expected 56`); ignoring `reset` in the FSM fails test 3; never
  leaving DONE fails the `done` check (`done still 1 after start`).
- **The "14 of 16" report comes before the restart tests**, so the extra runs are not counted.

## 7. Extreme-case memory sets

`scripts/gen_extreme.py` writes 5 memory sets into `mems/<set>/`, each with its expected values;
`./run_sets.sh` runs `circuito_tb` on the course memories and on every set.

### Theory
- **Why the course images are not enough.** The course weights are small (w0 between -32 and 15,
  w1 between -32 and 40), so the real sums stay far from the limits the bit widths were chosen
  for (section 1): image 0's largest `acc` is 1 708, against a possible 1 493 520. A register one bit
  too narrow, or a `>=` where `>` belongs, gives the same results on all 16 course images. Only
  inputs built to reach the limits can show those bugs.
- **What each set reaches:**

  | Set | Built so that | Checks |
  |---|---|---|
  | `maxacc` | all w0 = 127, image 0 all 15; w1 rows 0/1 all -128/127 | `acc`, `h` max (1 493 520); `o` min/max (-764 682 240, 758 708 096); all-zero image: ten-way tie |
  | `minacc` | all w0 = -128, image 0 all 15 | `acc` min (-1 505 280); ReLU of negatives: every `h` = 0, result 0 |
  | `tie` | w1 rows 3 and 7 equal and largest | `o[3] = o[7]` is the maximum, result must be 3 |
  | `edge` | single pixels/weights at lanes 0 and 111, pixels 0, 111, 112, 783 | each pixel meets its own weight; `acc` = +1, -1, 0 |
  | `random` | everything random over the full ranges | general case |

### Decisions
- **Our own generator instead of the course `gen_mem.py`.** It was not available. The generator
  copies each course file line by line and only replaces the data, so Vivado reads the new files
  exactly like the course ones. Given the course images and weights, it reproduces the three course
  files exactly, which shows the format is right.
- **Expected values from the course model.** `gen_extreme.py` uses `run_model` from
  `gen_expected.py` (the course `layer1`), and reads its own files back with Isam's
  `check_memories`, which is separate code: if the writer put a weight in the wrong place, the
  check would fail.
- **Each set checks its own purpose** (`check_purpose`): if a change ever stopped `maxacc` from
  reaching the maximum, the script stops instead of writing a set that tests nothing.
- **Proof that they matter.** A `>=` in the argmax passes the course images and fails `tie`. A
  21-bit `acc` passes the course images and fails `maxacc` and `minacc`.
- **`run_sets.sh` switches sets by rewriting `sim_sources.txt`** during the run and restoring it
  at the end, so the committed file always points at the course memories.

## 8. The board top

`board/board_top.vhd` connects `circuito` to the Basys 3; `board/btn_pulse.vhd` turns a button
press into one start pulse. `sim/board_top_tb.vhd` tests both.

### Theory
- **Metastability.** A button or switch can change at any moment, also just at a clock edge. The
  flip-flop that samples it can then take longer than normal to settle on 0 or 1. A second
  flip-flop after it (a 2-flip-flop synchroniser) gives that settling a whole clock period, so the
  rest of the circuit only sees clean values.
- **Bounce.** A mechanical button opens and closes several times for a few milliseconds when
  pressed or released. Without debounce, one press is many presses (the test without debounce saw
  9 start pulses). `btn_pulse` accepts a new value only after 1 000 000 equal cycles (10 ms).
- **Edge detection.** `pulse = stable and not stable_d` is 1 only in the clock where the
  debounced button goes from 0 to 1, so holding the button down starts one classification only.
- **Multiplexed display.** The four digits share the segment lines, so only one is lit at a time.
  A free-running counter's top bit selects AN3 or AN0, each for 2^17 clocks (1.3 ms). That is fast
  enough that the eye sees both at once.

### Decisions
- **No divided clock.** The PDF asks for one global clock, so the counter bit is a select signal
  for a mux, and every register still runs on the 100 MHz clock.
- **BTNU is synchronised but not debounced.** A bouncing reset only resets the circuit a few more
  times, which does no harm.
- **AN0 is off while `done` = 0.** After a reset there is no result yet, and during a run the
  result changes during the argmax scan; showing it would display a meaningless digit.
- **AN3 shows the switches as they are now**, as the PDF says ("the selected image"). If the
  switches move after a classification, the left digit changes while the right one still shows the
  old result; LD0 stays on until the next press.
- **Images 10..15 as A..F**, the usual hex digits.
- **Generics for the testbench.** `DEBOUNCE` and `REFRESH_BITS` are 1 000 000 and 17 on the board
  and 20 and 3 in `board_top_tb`, so the simulation takes 30 us instead of seconds.
- **The testbench counts pulses with a second `btn_pulse`** on the same button, because VHDL-93
  cannot look inside `board_top` from the testbench. It checks one 1-clock pulse per bouncy press,
  LD0, the digit on AN3 and AN0 for three images with no reset, and that BTNU turns LD0 and AN0
  off.
- **Not tested here:** the real board (piece 4 is only done when the 16 images classify on it)
  and Vivado synthesis. GHDL synthesis of `board_top` finds no errors and no latches.

## 9. Simulating without Vivado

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
