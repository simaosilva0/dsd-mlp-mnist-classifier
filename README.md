# DSD Lab 3: MLP Classifier for MNIST

Digital System Design (Projecto de Sistemas Digitais), MEEC 2026/27, lab project 3.
Target: Basys 3 board (Artix-7 xc7a35tcpg236-1), Vivado 2025.2.
Team of three: Isam Abbasi (122334), Simão Gomes Silva (110486), Simão Manuel Miranda Silveira (110049).

## Status and next steps

**Deadlines:** board demo (testing lab) **17-12-2026 16:00** · report **23-12-2026 23:59**.

| # | Piece | Status | Owner | Target |
|---|---|---|---|---|
| 0 | Expected values from the SW model | Done | Isam | 26-11 |
| 1 | Layer 0 (the 128 `h`) | Done in simulation | Isam | 03-12 |
| 2 | Layer 1, argmax, `done`/`result` | Done in simulation | Isam | 07-12 |
| 3 | [Restart and extreme cases](#piece-3-restart-and-extreme-cases) | Done in simulation | Simão Gomes Silva | 10-12 |
| 4 | [Board top and demo](#piece-4-board-top) | **Done: works on the board** | Simão Gomes Silva | 12-12 |
| 5 | [Implementation and timing](#piece-5-implementation-and-timing) | Timing met; **timing simulation still to do** | Isam | 14-12 |
| 6 | [Report (11 pages)](#piece-6-report-11-pages) | Diagrams can start now | all | 23-12 |

**Where we are** (all on `main`):
- The circuit classifies all 16 images in simulation and agrees with the Python model on every
  value: all 128 `h`, all 10 `o` and `result`, for every image.
- 14 of 16 are classified correctly (images 2 and 7 are wrong, the model gets them wrong too).
- **914 clock cycles per image**, 9.14 us at 100 MHz.
- Synthesis: 5 331 LUT, 2 030 FF, 35 BRAM, 10 DSP. Details in [Finished pieces](#finished-pieces-details).
- Restart tests and 5 extreme-case memory sets pass (piece 3); `board_top` passes its testbench
  (piece 4). Both checked in GHDL; see [Simulating without Vivado](#simulating-without-vivado-ghdl).
- **Works on the board:** the 16 images classify as in simulation, BTNC again without reset
  classifies again (board demo, 16-12).
- **Timing met at 100 MHz:** WNS +0.428 ns, WHS +0.197 ns, 0 failing endpoints, so Fmax about
  104 MHz.
- **Not done yet:** post-implementation timing simulation; the report (23-12).

**How to pick up a piece:**
1. `git pull` on `main`. In Vivado, add any file that is new since your last pull by hand (Add
   Sources, "copy" unticked). Piece 2 added `materials/WMem1.vhd`.
2. Put your name in the table above.
3. Make a branch: `git checkout -b piece3-extreme` (or `piece4-board`, ...). Commit there.
4. Before pushing, run the behavioural simulation of `circuito_tb` (`run all`). It must still end
   with `circuito_tb PASSED`.
5. When the piece's "done when" is met, merge it into `main` and update this table.

### Piece 3: restart and extreme cases

> **In short:** try to break it: press start twice, reset in the middle, use huge or negative numbers, make two digits tie. The professor explicitly asks for these tests.

- [x] Testbench: `start` while a classification is running is ignored (`done` stays 0, the
  final `result` is unchanged).
- [x] Testbench: `reset` in the middle of a run, then a new `start`: correct result.
- [x] Testbench: `done` = 0 from `start` until `result` is final, then 1 until the next `start`.
- [x] Testbench: the same image twice in a row gives the same result. (Different images back to
  back without reset already pass: `circuito_tb` does all 16 that way.)

  Done in `circuito_tb` (restart tests 1 to 4, after the 16 images); every run also checks that
  `done` drops right after `start` and that the latency equals the previous run's. Checked by
  breaking `control` on purpose: accepting `start` during a run, ignoring `reset` in the FSM and
  never leaving DONE each make the testbench fail.
- [x] Extreme memories: `scripts/gen_extreme.py` writes 5 sets into `mems/<set>/` (the three
  memory files in the course format, plus GHDL models and expected values in `mems/<set>/sim/`):
  - `maxacc`: all w0 = 127, image 0 all pixels 15: `acc` and `h` at their maximum (1 493 520),
    w1 rows 0 and 1 all -128 / all 127: `o` at its minimum and maximum (-764 682 240 and
    758 708 096); image 1 all pixels 0: all `o` = 0, a tie of ten, result 0;
  - `minacc`: all w0 = -128, image 0 all pixels 15: `acc` at its minimum (-1 505 280); every
    `acc` negative, so ReLU makes every `h` = 0 and every result 0;
  - `tie`: w1 rows 3 and 7 equal and largest: `o[3] = o[7]` is the maximum, result must be 3;
  - `edge`: single pixels and weights at the lane and row edges (lanes 0 and 111, pixels 0, 111,
    112, 783), `acc` = +1, -1 and exactly 0;
  - `random`: everything random over the full ranges.

  We wrote our own generator instead of the course `gen_mem.py`: it copies the course files and
  only replaces the data, and fed the course images and weights it reproduces the course files
  exactly. Expected values come from the course model (`gen_expected.run_model`), and the files
  are read back with `gen_expected.check_memories`. Each set also checks that it really reaches
  its extreme case. Run all sets with `./run_sets.sh` (all 6 pass, 914 cycles each).
  Checked by breaking the datapath on purpose: `>=` in the argmax passes the course images but
  fails `tie`; a 21-bit `acc` passes the course images but fails `maxacc` and `minacc`.
- Done when: all of the above pass in simulation.
- PDF: "extreme cases", "each time BTNC is pressed ... without the need for a reset".

### Piece 4: board top

> **In short:** the part you can touch: buttons, switches, the display and the LED. Can start right now: it only needs the ports of `circuito`.

- [x] `board/board_top.vhd`, with the port names used in `board/basys3.xdc` (`clk`, `btnU`, `btnC`,
  `sw`, `led0`, `seg`, `dp`, `an`).
- [x] BTNU → `reset`, BTNC → `start`: synchronise both buttons (2 flip-flops), debounce BTNC
  (10 ms at 100 MHz), and make **one** 1-cycle `start` pulse per press (`board/btn_pulse.vhd`).
- [x] `SW3..SW0` → `img` (also through 2 flip-flops).
- [x] 7-segment display: `img` on the leftmost digit (AN3), `result` on the rightmost (AN0), the
  other two off. The top bit of a counter selects the digit (each lit 1.3 ms); it is a select
  signal, not a clock. Images 10..15 are shown as A..F. AN0 stays off while `done` = 0, so no
  meaningless digit shows after a reset.
- [x] `LD0` = `done`.
- [x] Instantiate `circuito`. Leave the testbench ports (`hValid`, `hAddr`, `hOut`, `oValid`,
  `oAddr`, `oOut`) unconnected (`open`).
- [x] `sim/board_top_tb.vhd`: presses BTNC with bounce on both edges for three images with no
  reset, then BTNU. Checks one 1-clock start pulse per press, LD0, and the digit shown on AN3 and
  AN0. Passes in GHDL; without the debounce it fails (9 start pulses for one press). GHDL
  synthesis of `board_top`: no errors, no latches.
- [x] Set `board_top` as the top, enable `board/basys3.xdc`, generate the bitstream, and classify
  the 16 images on the board one after the other. **Works** (16-12): results as in simulation,
  restart with BTNC and no reset works.
- Done when: the 16 images classify on the board as in simulation (14 right, images 2 and 7 give
  9 and 8).
- PDF: board interface (Figure 5), demonstration.

### Piece 5: implementation and timing

> **In short:** make sure the real chip is fast enough at 100 MHz, and measure the numbers the report needs.

- [x] Implementation with `board_top` as the top and the board `.xdc` (clock 10 ns): **timing met**.

  | WNS | WHS | WPWS | Failing endpoints | Endpoints |
  |---|---|---|---|---|
  | +0.428 ns | +0.197 ns | +4.020 ns | 0 | 5 287 |

  Critical path 10 - 0.428 = 9.57 ns, so **Fmax about 104 MHz**. At 100 MHz: 914 cycles = **9.14 us
  per image, about 109 000 images/s, about 11.1 GMAC/s**. Still to record: which path is the
  critical one (Timing > Intra-Clock Paths > worst path).
- [x] (Not needed: WNS > 0.) If WNS < 0: add pipeline registers in layer 0 (each costs 1 cycle of latency). Last resort:
  a slower clock derived from the 100 MHz one.
- [ ] Post-implementation timing simulation of `circuito_tb` with all 16 images.

  **Why with `circuito` as the top, not `board_top`:** a timing simulation can only simulate the
  top that was implemented, with the hierarchy flattened, so `circuito_tb` needs `circuito`
  implemented on its own. `board_top_tb` is no alternative: the netlist keeps the real 10 ms
  debounce (1 000 000 cycles per press), and it only sees the display, not `h` and `o`. With
  `circuito` as the top the timing simulation checks every `h`, `o` and `result` of the 16 images
  and the restart tests, with the real gate and wire delays.

  **How (Vivado):**
  1. Keep a copy of `board_top.bit` (the board build is rebuilt afterwards).
  2. Add Sources → constraints → **Create Constraint Set** `timing_sim`, add `sim/sim_clock.xdc`
     to it (copy unticked), right-click `timing_sim` → **Make Active**. It only sets the 10 ns
     clock; no pins, never used for a bitstream.
  3. Set `circuito` as the top. Run Synthesis, Run Implementation (no bitstream); check WNS ≥ 0.
  4. Simulation top `circuito_tb`. **Run Simulation → Run Post-Implementation Timing
     Simulation**, then `run all`. Slower than behavioural (minutes). Must end with
     `circuito_tb PASSED`, 914 cycles.
  5. Switch back: `board_top` as the top, `constrs_1` (with `board/basys3.xdc`) active.

  `circuito_tb` holds `reset` for 20 cycles (200 ns): in a timing simulation the global reset
  (GSR) freezes every flip-flop for the first 100 ns.
- [ ] Resources after implementation (LUT, FF, BRAM, DSP).
- [ ] Look into the open questions from synthesis: the DSP report (was `q_reg` absorbed into the
  DSPs?), why LUTs went down with layer 1, the ~177 cells inside each IM bank.
- Done when: timing met, the timing simulation passes, and the report numbers are recorded: clock
  period, Fmax, latency, MAC/s, images/s, critical path, resources.
- PDF: performance, timing simulation, FPGA resources.

### Piece 6: report (11 pages)

> **In short:** write it up. Max 11 pages. Everyone writes the part they built.

- Block diagrams of the architecture and the datapath, with the number and size of registers,
  muxes and operators.
- FSM state diagram (5 states: IDLE, RUN, DRAIN, ARGMAX, DONE).
- CDFG and schedule (the tick tables in [Architecture](#architecture-fsmd) are the starting point).
- Number representation (table already in [Architecture](#number-representation-minimum-bits-no-loss-of-precision)).
- `h`/`o`/argmax storage, with the reasons.
- Verification, resources, clock and Fmax, latency, MAC/s, images/s, critical path.
- References: course memories, SW model, memory generator, Lab 2, any borrowed code.
- Diagrams can start now: pieces 1 and 2 are fixed.

## Start here (2-minute read)

**What we're building.** A circuit on the Basys 3 that looks at a 28x28 picture of a handwritten
digit and says which digit it is (0 to 9). You pick one of 16 stored pictures with the switches,
press the middle button, and the display shows the picture number on the left and the answer on
the right.

**How it works, in plain words.**
1. **Layer 0:** for each of 128 "hidden neurons", multiply all 784 pixels by 784 weights and add
   everything up. If the total is negative, use 0 instead (that's "ReLU"). That gives 128 numbers, `h`.
2. **Layer 1:** for each digit 0..9, multiply the 128 `h` values by 128 weights, divide by 32
   and add them up. That gives 10 scores, `o`.
3. **Answer:** the digit with the biggest score wins (the first one, if there's a tie).

**Why it's fast.** The weight memory hands us 112 weights per clock tick, so we do 112
multiplications at once. One picture takes 914 ticks, about 9 microseconds.

**What's already decided.** The design is one "brain" file (`control.vhd`, decides *when*
things happen) and one "muscle" file (`datapath.vhd`, does the maths). The professor requires
this split. We start from our Lab 2 code, which already works this way.

**What to do now.**
1. Set up Vivado: see [Setting up the Vivado project](#setting-up-the-vivado-project).
2. Pick a piece in [Status and next steps](#status-and-next-steps) and put your name on it.

Words you don't know (FSMD, BRAM, lane, CDFG, WNS...)? See the [glossary](#glossary) at the end.

## The problem

Classify a handwritten digit (0 to 9) from the MNIST dataset in hardware, using a small
two-layer multilayer perceptron (MLP):

```
Input (28x28 = 784 pixels) -> layer 0: 128 neurons, ReLU -> layer 1: 10 outputs -> argmax
```

```
h[m]   = ReLU( sum_{k=0..783} w0[m][k] * Input[k] )      m = 0..127   (layer 0)
o[j]   = sum_{m=0..127} (w1[j][m] * h[m]) / 32            j = 0..9     (layer 1)
result = argmax(o[0..9])                                   first maximum wins a tie
```

Data formats:

| Data | Size | Format |
|---|---|---|
| Pixels `Input` | 784 | 4-bit unsigned (0..15) |
| Weights `w0` | 128 x 784 | 8-bit two's complement |
| Weights `w1` | 10 x 128 | 8-bit two's complement |
| `h`, `o` | 128, 10 | as many bits as needed for no loss of precision |

The reference algorithm unrolls the layer-0 inner loop by 4 and overlaps the two layers: each
`h[m]` goes into the 10 layer-1 accumulators as soon as it is computed. The unroll by 4 describes
the algorithm, not a hardware limit: unlike Lab 2, the PDF sets no limit on multipliers, the
memories return 112 values per read, and the second objective is the highest performance. So our
datapath processes a whole memory row (112 products) per cycle. The overlap is kept exactly as in
the pseudocode.

## Given memories

All banks of a memory share one address, so a single read returns a whole row.

| Memory | Banks x rows x bits | One read | Row address |
|---|---|---|---|
| `IMem` (IM) | 7 x 128 x 64 | 112 pixels | `8*img + k/112` |
| `WMem0` (WM0) | 28 x 1024 x 32 (896 used) | 112 weights of `w0` | `7*m + k/112` |
| `WMem1` (WM1) | 1 x 128 x 80, distributed RAM | 10 weights, column `m` of `w1` | `m` |

IM holds 16 images (7 rows of pixels and 1 blank row each). How to store `h` and `o` is up to us.

## What the assignment asks for (checklist, from the Lab 3 PDF)

Priorities, as stated in the PDF: **(1) a functionally correct circuit demonstrated on the board;
(2) the highest performance possible** on the Artix-7 of the Basys 3.

Circuit (PDF, "Circuit Design"):

- [ ] **FSMD**: an FSM controller and a datapath unit, **in separate VHDL entities**, that execute
  the whole algorithm (layer 0, layer 1, argmax) and classify one selected image.
- [ ] Optimise performance by **overlapping layer 0 and layer 1** and/or **pipelining**.
- [ ] All computations in **appropriate representations, without loss of accuracy**. Calculate and
  justify the **minimum number of bits** of products, partial sums and accumulators.
- [ ] **Scheduling** of the operations, with the corresponding **CDFG** drawn.
- [ ] Use **IM, WM0 and WM1 as given**. Decide and **justify how `h` and `o` are stored** (registers or
  memory) and **how argmax() is computed**.
- [ ] MLP interface: inputs `clk`, `reset` (synchronous, active high), `start`, `img` (4 bits);
  outputs `done`, `result` (4 bits); for the testbench, `hValid`, `hAddr` (7 bits), `hOut`
  (width of our choice) for **each new `h[m]`**.
- [ ] One global clock: the 100 MHz board clock, or a **slower** clock derived from it if the
  critical path needs it. All registers positive-edge-triggered.

Board (PDF, Figure 5):

- [ ] A top-level entity connects the MLP to the board. `SW3..SW0` = `img`; `BTNU` = `reset`;
  `BTNC` = `start`. **Each BTNC press runs a new classification of the selected image, with no
  reset in between.**
- [ ] 7-segment display: the selected image on the **leftmost** digit (AN3), `result` on the
  **rightmost** digit (AN0).
- [ ] `LD0` = `done`, lit **only when the classification of an image has been completed**.
- [ ] Demo: each of the 16 images selected with the switches and classified with BTNC, one after
  the other.

Verification (PDF, page 6):

- [ ] A testbench for the MLP circuit that classifies the **16 images**, **compares `h`, `o` and
  `result` with the software model** (`materials/SW-model-2026116/mlp_model.py`) and **reports the
  number of correct classifications**.
- [ ] **Extreme cases**: maximum and minimum accumulations, ReLU of negative values, ties in
  argmax(), etc.
- [ ] Performance evaluated with **Post-Implementation Timing Simulation**.
- [ ] Circuit mapped to the FPGA and tested on the board.

Report (11 pages max, readable font):

- [ ] Block diagram of the architecture and of the datapath, with the **number and size of
  registers, multiplexers and operators**.
- [ ] FSM state diagram; CDFG and schedule.
- [ ] FPGA resources used; clock period used and maximum operating frequency.
- [ ] Performance in **MAC/s and images/s**; **latency of one image**; the **critical path**.
- [ ] Every open resource we did not fully write (course memories, SW model, memory generator,
  Lab 2 base, any board/display code) acknowledged and referenced.

## Files

Course materials, as given, are in `materials/`:

- `lab3-psd26s1-20261116.pdf`: assignment (latest version; `lab3-psd26s1-20271107.pdf` is an
  older draft that still describes 10 images)
- `IMem.vhd`, `WMem0.vhd`, `WMem1.vhd`: memories from the course page
- `SW-model-2026116/`: Python reference model (`mlp_model.py`), the 16 test images (`.pgm`) and the
  weights (`w0.txt`, `w1.txt`)
- The course memory generator `gen_mem.py` (named in the headers of the memory files) is not in
  the repo: the extreme-case memories come from our own `scripts/gen_extreme.py`.

We keep the Lab 2 names: the MLP top entity is **`circuito`** and its testbench **`circuito_tb`**.
The board top is **`board_top`** (`board/`), with the Basys 3 pins in `board/basys3.xdc`.
Create the Vivado project by hand in `vivado/` (ignored by git); do not
commit Vivado project files.

Layout of our own files (same conventions as Lab 2):

```
src/       VHDL of the design (one entity per file)
sim/       testbenches, wave configs, generated expected-value packages
scripts/   Python tools (expected values, extreme-case memories, GHDL memory models)
board/     Basys 3 top level (board_top, btn_pulse) and constraints (.xdc)
report/    LaTeX source, figures
ghdl/      GHDL-only stand-ins for IMem and WMem0 (never add these to Vivado)
mems/      extreme-case memory sets (piece 3): mems/<set>/{IMem,WMem0,WMem1}.vhd,
           mems/<set>/sim/ = GHDL models + expected values of that set
run_sets.sh  runs circuito_tb on the course memories and every set in mems/ (GHDL)
```

### Simulating without Vivado (GHDL)

GHDL can't compile `IMem` and `WMem0`: they use Xilinx `BRAM_SINGLE_MACRO`, which only exists
inside Vivado. `scripts/gen_ghdl_mems.py` reads the bank contents (`INIT_xx`) of those files and
writes plain VHDL ROMs with the same entity names, ports and 1-clock read into `ghdl/`. The IM model
reproduces the half swap of the real macro, so `circuito`'s `im_fix` is needed in GHDL too
(checked: a model without the swap fails with `h[5] = 78, expected 0`, the symptom seen in Vivado).
`sim_sources.txt` lists the files GHDL compiles. `WMem1` is plain VHDL and is used as given.

```
~/Desktop/uni/psd/tools/link.sh .             # once: links sim.sh and vcd_table.py
python3 scripts/gen_ghdl_mems.py              # only if the memory files change
./sim.sh circuito_tb 300us --no-wave          # must end with circuito_tb PASSED (set course)
./sim.sh board_top_tb 100us --no-wave         # must end with board_top_tb PASSED
python3 scripts/gen_extreme.py                # only if the extreme sets change
./run_sets.sh                                 # course + 5 extreme sets: 6 passed, 0 failed
```

## Setting up the Vivado project

The Vivado project is not in git: each of us creates it once, locally, linked to the repo files.
Vivado 2025.2.

1. **Create Project** → Next. Name `project_lab3`, location `<repo>/vivado` (this folder is
   ignored by git). RTL Project, tick *Do not specify sources at this time*.
   Part: `xc7a35tcpg236-1`. Finish.
2. **Add Sources → design sources → Add Files:** everything in `src/`, plus
   `materials/IMem.vhd`, `materials/WMem0.vhd`, `materials/WMem1.vhd`, plus `board/board_top.vhd`
   and `board/btn_pulse.vhd`.
   **Untick "Copy sources into project"**, so that edits go to the files git tracks.
3. **Add Sources → simulation sources:** the testbench(es) in `sim/`, copy unticked.
4. **Add Sources → constraints:** `board/basys3.xdc`, copy unticked. Only enable it when the board
   top is the top module (right-click → Disable File while simulating or synthesising `circuito` alone).
5. **Set as Top:** `circuito` (or `board_top` for the bitstream); simulation top: `circuito_tb`
   (or `board_top_tb`). Simulation run time: about 300 us for `circuito_tb` (the 16 images, then
   the restart tests), 40 us for `board_top_tb`.
6. After `git pull`, new files in `src/` or `sim/` must be added to the project by hand
   (Add Sources again); edited files are picked up automatically.

7. Also add `sim/mlp_expected_pkg.vhd` to the simulation sources: `circuito_tb` and
   `board_top_tb` use it.
8. An extreme-case set in Vivado (optional, GHDL already runs them all): replace the three
   `materials/` memories with `mems/<set>/IMem.vhd`, `WMem0.vhd`, `WMem1.vhd`, and
   `sim/mlp_expected_pkg.vhd` with `mems/<set>/sim/mlp_expected_pkg.vhd`. Never add the
   `*_ghdl.vhd` files to Vivado.

## Starting point: what we reuse from Lab 2 (version B)

Lab 2 version B (`src/datapath.vhd`, `src/control.vhd`, `src/circuito.vhd`, `sim/circuito_tb.vhd`)
already solves the same kind of problem on a smaller scale. Lab 3 is a wider version of it, with
the same FSMD split:

| Lab 2 version B | In Lab 3 |
|---|---|
| `control`: one small FSM (`S_IDLE`, `S_RUN`, `S_DRAIN`, `S_DONE`) plus counters outside the FSM | Still **the only** controller. The counters now walk the 896 WM0 rows, the 7 rows of each neuron and the argmax |
| `datapath`: products, pair sum, 22-bit `acc`, ReLU on `acc(21)` | Same pipeline with 112 lanes and an adder tree, plus layer 1, the `o` registers and the argmax; `acc` stays 22 bits |
| `first`: `acc_op = 0` when a new row starts | Same trick: the accumulator needs no clear state between neurons |
| Flags `v`, `f`, `l` shifted next to the data | Same; they produce `hValid`/`hAddr`, `first`, the layer-1 update and the end of the run |
| Address one cycle before its data is needed (synchronous BRAM read) | Same, for IM, WM0 and WM1 |
| `circuito`: wires control, datapath and memories | Same name and role, with the PDF's ports and the Lab 3 memories |
| `circuito_tb`: compares against a generated package | Same name and pattern, now with `h`, `o` and `result` |

New in Lab 3: 4-bit unsigned pixels (Lab 2: 8-bit signed), 112 operands per read (Lab 2: 4),
layer 1, argmax, the `start`/`img`/`done` interface with restart, and the board top level.

## Architecture (FSMD)

### Entities

The PDF asks for **one FSM controller and one datapath unit in separate entities**. All control
decisions are in `control`; `datapath` has no FSM, only registers and operators driven by
`control`. Large datapath blocks (lanes, adder tree, layer-1 MACs, argmax) may be separate entities
*instantiated inside* `datapath`; it is still one datapath unit.

```
board_top            (board/board_top.vhd)  debounce BTNU/BTNC, 1-cycle start pulse, 7-segment, LD0
 └─ circuito         (src/circuito.vhd)     the MLP circuit: ports exactly as the PDF; wiring only
     ├─ control      (src/control.vhd)      the FSM, counters, flag chain: addresses, enables,
     │                                      hValid, hAddr, done
     ├─ datapath     (src/datapath.vhd)     layer 0: 112 multipliers, adder tree, acc, ReLU, h register (hOut)
     │                                      layer 1: q_reg = 10 x (w1 * h >> 5), then o[j] += q_reg[j]
     │                                      argmax:  best_val, best_idx (= result), oOut mux
     ├─ IMem         (materials/, as given) 112 pixels per read,  address 8*img + r = img & r(2:0)
     │                                      (32-bit halves of each bank swapped back in circuito: im_fix)
     ├─ WMem0        (materials/, as given) 112 weights per read, address 7*m + r (a counter 0..895)
     └─ WMem1        (materials/, as given) 10 weights per read,  address m
```

`circuito` ports (PDF): `clk`, `reset` (sync, active high), `start`, `img(3:0)` in; `done`,
`result(3:0)`, `hValid`, `hAddr(6:0)`, `hOut(20:0)` out.

**Extra ports, for now (piece 2):** `oValid`, `oAddr(3:0)`, `oOut(30:0)`. The PDF wants the
testbench to compare `o` as well as `h` and `result`, but its port list has nothing for `o`. These
three ports show `o[0..9]` one per tick during the argmax scan, the same way `hValid`/`hAddr`/`hOut`
show `h`. They cost almost no hardware, because the scan reads `o[k]` through a mux anyway, and
they still work in the post-implementation timing simulation (piece 5). They are temporary: we
decide before the report whether to keep them.

### Schedule (what the CDFG and the timing diagram in the report show)

- **Layer 0, one WM0 row per cycle** (as built in piece 1). Each RUN cycle, `control` presents IM
  row `img & r` and WM0 row `row` (= `7*m + r`). The row then goes through 4 pipeline stages, one
  register each:

  ```
  tick:   t          t+1           t+2         t+3           t+4          t+5        t+6
          address    memory data   P: 112      T: tree       S: tree      A: acc     h_reg
          (RUN)      → p_reg       products    levels 1-3    levels 4-7   (+ ld_h    (hValid)
                                   (12b)       → t_reg 14x15b → rowsum 19b  if last row)
  ```

  The 7 row sums of a neuron go into `acc` (22 bits); `first` makes the adder use 0 instead of
  `acc` for row 0.
- **ReLU and `h[m]`.** In the tick after the last row of neuron `m` entered `acc`, `ld_h` loads
  `h_reg <= ReLU(acc)` (21 bits), and in the same tick `acc` starts neuron `m+1` (`first`), so no
  cycle is lost (as in Lab 2). One tick later `control` pulses `hValid` with `hAddr = m`.
- **Control flags.** In the RUN tick of a row, control computes `v0` (valid), `f0` (row 0) and `l0`
  (row 6) and shifts them one flip-flop per tick: `ld_p = v(1)`, `ld_t = v(2)`, `ld_s = v(3)`,
  `ld_acc = v(4)`, `first = f(4)`, `ld_h = l(5)`, `hValid = l(6)`. `hAddr` is a counter, +1 after
  each `hValid`.
- **Layer-0 timing:** `start` accepted at tick 0, row 0 at tick 1, `h[m]` valid at tick
  `7m + 13`, `h[127]` at tick 902; with layer 0 only, `done` = 1 from tick 903.
- **Layer 1, overlapped with layer 0** (the overlap the PDF asks for). Each `h[m]` is used the
  tick it comes out, while layer 0 is already computing neuron `m+1`. A new `h` arrives every 7
  ticks, so layer 1 never makes layer 0 wait. Two stages:
  - **Q** (`ld_q = l(6)`, the `hValid` tick): `q_reg[j] <= (w1[j][m] * h[m]) >> 5`, 10 in parallel.
  - **O** (`ld_o = l(7)`, one tick later): `o[j] <= o[j] + q_reg[j]`.
  
  Why two stages and not one: in one tick the signal would go through the multiplier *and* the
  31-bit adder. Splitting them halves the longest path, which helps at 10 ns, and costs nothing
  because there are 7 ticks between two `h` values (it adds 1 tick to the latency).
- **WM1 address = `hcnt`** (the counter behind `hAddr`), no new counter. `hcnt` becomes `m` about
  7 ticks before `h[m]` comes out, so WM1 row `m` is ready at its output by the `hValid` tick.
- **Clearing `o`:** `clr_o = go`, so `o` is cleared when a `start` is accepted. After `done`, `o`
  keeps its final values.
- **Argmax, after the last `o` update:** a sequential scan with one comparator. Tick k=0:
  `best <= o[0]`, `best_idx <= 0`. Ticks k=1..9: if `o[k] > best` (strict `>`, so the first
  maximum wins a tie, as in the PDF pseudocode) then `best <= o[k]`, `best_idx <= k`.
  `result = best_idx` directly: it only changes during the scan, while `done` = 0.
- **FSM:** `IDLE → RUN → DRAIN → ARGMAX → DONE`. `start` in `IDLE` or `DONE` latches `img`, clears
  `o` and `done`, and enters `RUN`; `start` during a run is ignored. `RUN` lasts 896 cycles (one row
  per cycle); `DRAIN` waits for the pipeline and the last layer-1 update; `ARGMAX` lasts 10.
- **End of a classification:**

  | Tick | What happens |
  |---|---|
  | 902 | `hValid` for `h[127]`; `q_reg` loads its 10 products |
  | 903 | last update of `o` |
  | 904 | ARGMAX k=0: `best <= o[0]` (`oValid`, `oAddr` = 0) |
  | 905 .. 913 | ARGMAX k=1..9: compare `o[k]` with `best` |
  | 914 | DONE: `done` = 1, `result` is final |

### Number representation (minimum bits, no loss of precision)

| Value | Range | Bits |
|---|---|---|
| Pixel `Input[k]` | 0 .. 15 | 4, unsigned (zero-extended to 5 bits signed before multiplying) |
| Weights `w0`, `w1` | -128 .. 127 | 8, signed |
| Product pixel x w0 | -1920 .. 1905 | 12, signed |
| Sum of the 112 products of one row | -215 040 .. 213 360 | 19, signed |
| `acc` (784 products) | -1 505 280 .. 1 493 520 | 22, signed |
| `h[m]` after ReLU | 0 .. 1 493 520 | 21, unsigned (= `hOut`) |
| `w1 * h` | -191 170 560 .. 189 677 040 | 29, signed |
| `(w1 * h) >> 5` | -5 974 080 .. 5 927 407 | 24, signed |
| `o[j]` (128 terms) | -764 682 240 .. 758 708 096 | 31, signed |

Intermediate levels of the adder tree grow by 1 bit per level: 12, 13, 14, 15, 16, 17, 18 → 19.

### Storage and argmax (the decisions the PDF asks us to justify)

- **`h`: one 21-bit register, no memory.** Each `h[m]` is used by layer 1 right after it is
  produced and is never needed again, and the next one arrives 7 cycles later. It also drives
  `hOut`.
- **`o`: ten 31-bit registers (310 FFs), no memory.** All ten are updated in the same cycle, which
  a single-port memory could not do; they are cleared on each accepted `start`.
- **Argmax: sequential, one comparator, 10 cycles (decided).** Costs 10 of about 914 cycles
  (1 %), with one 31-bit comparator and a 10:1 mux on registers that already exist. The same mux
  drives `oOut`, so checking `o` in the testbench is almost free. A comparator tree would save
  about 6 cycles but needs 9 comparators, each keeping the lower index on equality.
- **`result`: no extra register.** `result` is the argmax register `best_idx`, which only
  changes during the scan, while `done` = 0.
- **Layer-1 multipliers: 10 in parallel (decided).** One per digit, about 1 DSP48E1 each (90 on the
  chip, layer 0 uses none). The alternative is to share 2 multipliers over 5 ticks (there are 7
  ticks per `h`): it saves 8 DSPs we don't need, but adds a 10:1 weight mux and a sequencer.

### Performance target

- WM0 gives one row per cycle and an image needs 896 rows, so **896 cycles is the floor** for
  any number of multipliers. With pipeline fill, the last layer-1 update and the argmax:
  **914 cycles, measured in simulation (piece 2)**: 896 rows + 7 pipeline + 1 last `o` update +
  10 argmax.
- The PDF allows 100 MHz or a slower clock, never faster: at **10 ns → 9.14 us per image, about
  109 000 images/s** (if timing is met, piece 5).
- Work per image: 128 x 784 + 10 x 128 = **101 632 MAC**, so about **11.1 GMAC/s** at 914 cycles and 10 ns.
- If 112 lanes miss timing or area, fall back to 56 lanes (14 cycles per neuron, about 1 800
  cycles); `LANES` is a generic.

### Open decisions

- **Division by 32: `shift` (decided).** `(w1*h) >> 5` on each product: the hardware just keeps
  bits 28..5 of the product, so it costs nothing. It is the Python model's default, so `o` matches
  `mlp_expected_pkg`. For the report: the PDF pseudocode writes `(w1*h)/32`, which in C truncates
  toward zero; `shift` rounds toward minus infinity, so `o` can differ by a few units for negative
  products (same classification on all 16 images). `trunc` would add 31 to negative products
  before the shift (10 more adders); `sum` (one `>> 5` at the end) needs a 36-bit `o`.
- **Pipeline depth of layer 0** (register after the products, then every 2 or 3 tree levels; a
  register on the memory data if needed). Fixed by the timing results of piece 5. Each stage costs
  1 cycle out of about 910.
- **Layer-1 multipliers:** 10 in parallel (one DSP48E1 each, 90 available) by default; 2 shared
  would also fit in 7 cycles but needs a mux and a sequencer.

### Interface between `control` and `datapath`

Layer 0 is fixed (as built in piece 1); layer 1 and argmax are decided (piece 2):

| Signal | Direction | Meaning | Status |
|---|---|---|---|
| `addr_im(6:0)` | control → IMem | `img_reg & r` | built |
| `addr_wm0(9:0)` | control → WMem0 | `row`, 0..895 | built |
| `ld_p` = v(1) | control → datapath | memory row is at the memory output: load `p_reg` | built |
| `ld_t` = v(2) | control → datapath | row is in `p_reg`: load `t_reg` (tree levels 1-3) | built |
| `ld_s` = v(3) | control → datapath | row is in `t_reg`: load `rowsum` (tree levels 4-7) | built |
| `ld_acc` = v(4) | control → datapath | row is in `rowsum`: update `acc` | built |
| `first` = f(4) | control → datapath | that row is row 0: `acc ← 0 + rowsum` | built |
| `ld_h` = l(5) | control → datapath | `acc` holds a finished neuron: `h_reg ← ReLU(acc)` | built |
| `hValid` = l(6), `hAddr` = `hcnt` | control → `circuito` port | `h_reg` holds `h[hAddr]` | built |
| `hAddr` = `hcnt` | control → WMem1 address | WM1 row `m` | piece 2 |
| `ld_q` = l(6) | control → datapath | `h_reg` holds `h[m]`: `q_reg[j] <= (w1[j][m] * h) >> 5` | piece 2 |
| `ld_o` = l(7) | control → datapath | `o[j] <= o[j] + q_reg[j]` | piece 2 |
| `clr_o` = `go` | control → datapath | clear `o` when `start` is accepted | piece 2 |
| `amax_first`, `amax_step`, `amax_sel(3:0)` = `k` | control → datapath | argmax scan, tick k=0 / k=1..9 | piece 2 |
| `oValid` = ARGMAX, `oAddr` = `k` | control → `circuito` port (temporary) | `oOut` holds `o[oAddr]` | piece 2 |
| `oOut` = `o[amax_sel]`, `result` = `best_idx` | datapath → `circuito` port | | piece 2 |

Rule: every memory address is generated one cycle before its data is used, and each entity
documents its latency in cycles in a comment at the top.

## Finished pieces (details)

What was built in each finished piece, how it was tested, and what we found. Useful for the report.

### Piece 0: expected values

> **In short:** a Python script that writes down the correct answers (`h`, `o`, digit) for all 16 pictures, so the testbench can check our circuit against them. Small and easy: a good first task.

- `scripts/gen_expected.py` uses the course model's own functions
  (`materials/SW-model-2026116/mlp_model.py`), runs it on the 16 images and writes
  `sim/mlp_expected_pkg.vhd` with `H_EXP(img)(m)`, `O_EXP(img)(j)`, `RESULT_EXP(img)` and
  `TRUE_DIGIT(img)`.
- It first checks that `IMem.vhd`, `WMem0.vhd` and `WMem1.vhd` hold the same images and weights
  as the model's files, in the order the PDF describes. If they don't, it stops and says where.
- It prints a table per image (predicted digit, true digit, accumulator range, how many `h` are 0,
  `o` range, argmax ties) and the 16 images as ASCII art.
- **Run it** (needs Python 3 with numpy), from the repo root:
  ```
  python scripts/gen_expected.py              # division mode 'shift' (the model's default)
  python scripts/gen_expected.py --mode trunc # if the professor says so ('trunc' or 'sum')
  ```
- **True digits:** the `.pgm` files have no labels, so the script has a `TRUE_DIGIT` list read
  by eye: `6 9 7 2 9 4 4 2 7 0 1 3 5 8 0 6` for images 0..15. Check them against the ASCII art. The
  testbench will report both "matches the model" (circuit correct) and "matches the true digit"
  (the PDF's "number of correct classifications").
- Done when: the script says the memories match, and `H_EXP(0)`, `O_EXP(0)`, `RESULT_EXP(0)` (and image 5)
  are the same as the output of
  `python materials/SW-model-2026116/mlp_model.py materials/SW-model-2026116/mnist_input0.pgm materials/SW-model-2026116/w0.txt materials/SW-model-2026116/w1.txt`.
  The generated package is committed, so nobody else needs Python.
- PDF: "compares h, o and result with a software model ... and reports the number of correct
  classifications".

### Piece 1: layer 0

> **In short:** the big one. Make the circuit compute the 128 `h` values and prove every one is right in simulation. Everything else builds on this.

- Written in 8 parts, each explained before it is typed in:
  1. [x] datapath ports and unpacking the memory rows
  2. [x] stage P: 112 multipliers
  3. [x] stages T and S: the adder tree, registered after level 3 and level 7
  4. [x] stage A: accumulator with `first`, ReLU, `h` register
  5. [x] control: FSM `IDLE/RUN/DRAIN/DONE`, counters `row` (0..895), `r` (0..6), `img_reg`
  6. [x] control: flag chain, `hValid`/`hAddr`
  7. [x] `src/circuito.vhd`: wires control, datapath, `IMem` and `WMem0` (`result` = 0 until piece 2)
  8. [x] `sim/circuito_tb.vhd`: classifies the 16 images back to back and checks every `h[m]`
     (**passes**: no `h` errors in the 16 images, simulation ends with `circuito_tb PASSED`)
- **Testbench architecture: two processes.**
  - `stimulus` drives the inputs: reset, then for each image sets `img`, gives `start` a 1-cycle
    pulse (inputs change on the falling edge), waits for `done` with a 2000-cycle timeout, checks
    that 128 `h` came out, and prints the latency. The 16 runs follow each other with no reset in
    between. At the end it prints `circuito_tb PASSED` or stops with `FAILED`.
  - `h_monitor` only watches the outputs: on every rising edge with `hValid = 1` it checks that
    `hAddr` is the next index (0..127 in order) and that `hOut = H_EXP(img)(hAddr)` from
    `sim/mlp_expected_pkg.vhd`.
  - The monitor does not assume *when* each `h` appears, so the same testbench keeps working if
    pipeline stages are added, and in the post-implementation timing simulation. Each process
    has its own error counter (a signal may have only one driver); `stimulus` adds them up.
- First synthesis (layer 0 only): 0 errors, 0 critical warnings. 5 589 LUTs (27 %), 1 657 FFs,
  35 RAMB36, 0 DSPs (the 112 multipliers are in LUTs). Timing not checked yet (no clock
  constraint while the board `.xdc` is disabled).
- **Bug found and fixed: the IM memory delivers each 64-bit word with its two halves swapped.**
  - *What we saw:* the first simulation gave `h[5] = 78` (expected 0) and `h[10] = 0` (expected
    1708) for image 0. All other `h` "matched", but only because most of them are 0 anyway.
  - *Why:* `IMem` is built from Vivado's `BRAM_SINGLE_MACRO` with 64-bit words. For that width
    the macro connects the block RAM's outputs the wrong way round: the lower half of each stored
    word (pixels `k..k+7`) comes out on bits 63..32, and the upper half (pixels `k+8..k+15`) on
    bits 31..0. You can see it in Vivado's own `BRAM_SINGLE_MACRO.vhd` (`DOADO =>
    do_pattern(63 downto 32)`, `DOBDO => do_pattern(31 downto 0)`). So each pixel was multiplied
    by the wrong weight. This is the problem the professor warned about.
  - *How we found it:* recomputing image 0's `h` in Python under different assumptions ("pixels
    reversed", "rows shifted by one tick", "halves swapped", …). Only "halves swapped" gave exactly
    `h[5] = 78` and `h[10] = 0`.
  - *Fix:* in `src/circuito.vhd`, the `im_fix` loop crosses the wires back (`im_data` → `im_row`)
    before the datapath, so the datapath still sees pixel `p` in bits `4p+3 .. 4p`. Wiring only,
    no extra hardware.
  - *Not affected:* `WMem0` (32-bit words use another part of the macro) and the expected values
    (`gen_expected.py` reads the memory file's contents, which are right; the swap happens at the
    macro's output).
  - *For the report:* this is one of the "Vivado surprises" to explain.
- Done when: all 128 `h` of all 16 images match. **Met in behavioural simulation.** Timing (WNS at 10 ns) is checked in piece 5, once the board `.xdc` is in use.
- PDF: FSMD, number representation, layer 0, `hValid`/`hAddr`/`hOut`.

### Piece 2: layer 1, argmax, done/result

> **In short:** add the 10 scores and pick the winning digit. Done when the circuit gives the same answer as the Python model for all 16 pictures (the model itself only gets 14 of them right).

- Decisions (see Architecture): division `shift`; 2 layer-1 stages (Q, O); `clr_o = go`;
  sequential argmax; `result = best_idx`; 10 multipliers; temporary `oValid`/`oAddr`/`oOut` ports.
- Parts (branch `piece2-layer1`):
  1. [x] datapath, layer 1: `wm1_data`, `ld_q`, `ld_o`, `clr_o`; `q_reg` (10 x 24b), `o_reg` (10 x 31b)
  2. [x] datapath, argmax: `amax_first`, `amax_step`, `amax_sel`; `best_val`, `best_idx`; `oOut`, `result`
  3. [x] control, flags: `l` chain to 7 bits, `ld_q = l(6)`, `ld_o = l(7)`, `clr_o = go`, `o_last`
  4. [x] control, `ARGMAX` state: counter `k` 0..9, `amax_*`, `oValid`/`oAddr`, `done`
  5. [x] `circuito`: `WMem1` (address = `hAddr`), new ports, real `result`
  6. [x] `circuito_tb`: `o_monitor` (order 0..9, `oOut = O_EXP`), `result = RESULT_EXP`, number of
     correct classifications vs the drawn digits (the model gets 14/16: images 2 and 7 are misread)
  7. [x] README, simulation, merge into `main`
- Parts 1-5 fix the ports, so part 6 can be written by someone else at the same time.
- Done when: 16/16 `h`, `o` and `result` match the model; latency about 914 cycles.
  **Met in behavioural simulation:**
  - all 128 `h`, all 10 `o` and `result` of all 16 images match the model (division `shift`);
  - 14 of 16 images classified correctly against the drawn digit (images 2 and 7, as the model);
  - 914 cycles per image = 9.14 us at 10 ns, the same for every image, 16 images back to back
    with no reset in between.
  
  Timing not checked yet (piece 5).
- Synthesis with layer 1 and argmax (`circuito` as top), compared with layer 0 alone:

  | Resource | Layer 0 | Layers 0 + 1 + argmax | Available | Use |
  |---|---|---|---|---|
  | LUT | 5 589 | 5 331 | 20 800 | 25.6 % |
  | LUTRAM | | 2 | 9 600 | 0.02 % (flag chain packed into SRL16 shift registers) |
  | FF | 1 657 | 2 030 | 41 600 | 4.9 % |
  | BRAM (RAMB36) | 35 | 35 | 50 | 70 % (IM 7 + WM0 28) |
  | DSP48E1 | 0 | 10 | 90 | 11.1 % (the 10 layer-1 multipliers) |
  | IO | | 77 | 106 | 72.6 % (only because `circuito` is the top) |
  | BUFG | | 1 | 32 | 3.1 % (one global clock) |

  - **10 DSPs, no new BRAM:** the layer-1 multipliers went into DSPs and WMem1 into LUTs, as planned.
  - **Only +373 FFs**, less than the ~590 of `q_reg` + `o_reg` + `best_val`/`best_idx`. Probably
    `q_reg` (10 x 24) was absorbed into the DSPs' own internal registers; check the "DSP Report"
    in the synthesis log in piece 5.
  - **LUTs went down a little (-258)**, not up: layer 1 uses DSPs, not LUTs. Look at why in piece 5
    if it matters for the report.
  - **IO 77 of 106** comes from the testbench ports (`hOut`, `oOut`, ...) becoming pins. With
    `board_top` as the top it drops to about 20. Implementation (piece 5) must use `board_top`.
- PDF: overlap of layers, `h`/`o` storage, argmax, testbench report.

## Risks

- **Division mode**: we use `shift`. If the professor insists on the C `/32` (`trunc`), change the
  Q stage (add 31 to negative products before the shift) and rerun `gen_expected.py --mode trunc`.
- **Timing**: 112 lanes means a 7-level adder tree and wide fan-out from 35 BRAMs. The given
  BRAMs have no output register (about 2.5 ns clock-to-out), so plan the registers after the
  products from the start.
- **Area**: 112 LUT multipliers (4 x 8 bits) plus the tree should fit in 20 800 LUTs; measure in
  piece 1.
- **Vivado surprises** (explain them in the report, don't leave them unexplained):
  - from Lab 2: multipliers mapped to LUTs instead of DSPs, replica registers, enable-gating cells
    inside the BRAM macros;
  - Lab 3: **IM's 64-bit words come out with their 32-bit halves swapped** (fixed in
    `circuito.vhd`, see piece 1). The header comment of `materials/IMem.vhd` describes the stored
    order, not the order on its output;
  - Lab 3: the first synthesis reports about 177 cells inside each IM bank, though a BRAM is one
    cell (probably multiplier logic moved across the block boundary); look at it in piece 5.
- **Restart without reset**: every counter, flag and `o` register must return to its initial
  value on a new `start`; piece 3 tests it.

## Glossary

| Word | Meaning |
|---|---|
| **FSMD** | "Finite State Machine with Datapath": the design is split into a controller (the FSM, decides *when*) and a datapath (does the maths). |
| **FSM** | A circuit that is always in one "state" (IDLE, RUN, ...) and moves between them on clock ticks. |
| **BRAM** | Block RAM: memory blocks inside the FPGA. Our IM and WM0 are made of them. You give an address, and the data arrives **one clock tick later**. |
| **Distributed RAM** | Memory built from ordinary logic (LUTs) instead of BRAM. WM1 is one. |
| **Lane** | One multiplier and its pixel/weight pair. 112 lanes = 112 multiplications per tick. |
| **Adder tree** | Adding 112 numbers by pairs: 112 → 56 → 28 → ... → 1, in 7 levels. |
| **Accumulator (`acc`)** | A register that keeps a running total: `acc = acc + new value` every tick. |
| **ReLU** | "If negative, make it 0." |
| **argmax** | "Which position holds the biggest value?" Here: which digit has the highest score. |
| **Pipeline** | Splitting work into steps with registers in between, so a new item can start every tick while older items finish (like a laundry line). |
| **Register / FF** | A storage cell that updates only on the clock tick (rising edge). |
| **Signed / unsigned** | Signed numbers can be negative (two's complement); unsigned can't. Pixels are unsigned, weights are signed. |
| **DSP / DSP48E1** | Ready-made fast multiplier blocks in the FPGA (90 on ours). |
| **LUT** | The basic logic cell of the FPGA (about 20 800 on ours). |
| **CDFG** | Control/Data Flow Graph: a drawing of which operations depend on which. The report needs one. |
| **Testbench (tb)** | A VHDL file that drives the circuit in simulation and checks its outputs. |
| **Behavioural simulation** | Simulating the VHDL as written: checks the logic, not the timing. |
| **Post-implementation timing simulation** | Simulating the real placed-and-routed circuit with real delays. The PDF requires it. |
| **WNS / slack** | How much time is left over on the slowest path at our clock. Must be ≥ 0, or the chip is too slow at that clock. |
| **Critical path** | The slowest path between two registers. It sets the maximum clock speed. |
| **Latency** | How many ticks (or how long) one picture takes from `start` to `done`. |
| **MAC** | One multiply-and-add. One picture needs 101 632 of them. |
| **Debounce** | Cleaning up a button press: a real button "bounces" and would look like many presses. |
