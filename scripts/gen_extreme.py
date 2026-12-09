# Piece 3: memory sets with extreme values, to test the cases the PDF asks for (maximum and
# minimum accumulations, ReLU of negative values, ties in argmax). For each set it writes, in
# mems/<set>/, the three memory files in the course format (Vivado can use them as they are),
# the GHDL models and the expected values (computed with the course model) in mems/<set>/sim/.
#
# Usage (from the repository root):  python3 scripts/gen_extreme.py
# Then: ./run_sets.sh  (runs circuito_tb on every set)

import re
import sys
from datetime import date
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parent.parent
TEMPLATES = REPO / "materials"
MEMS = REPO / "mems"

sys.path.insert(0, str(REPO / "scripts"))
import gen_expected   # noqa: E402  (course model, memory reader, package writer)
import gen_ghdl_mems  # noqa: E402  (GHDL models of IMem and WMem0)

NUM_IMAGES = 16
N_IN = 784
N_HID = 128
N_OUT = 10

H_MAX = 784 * 15 * 127              # 1 493 520: all pixels 15, all weights 127
ACC_MIN = 784 * 15 * -128           # -1 505 280
O_MAX = 128 * ((127 * H_MAX) >> 5)  # 758 708 096
O_MIN = 128 * ((-128 * H_MAX) >> 5) # -764 682 240


# Random pixels 0..15 for all 16 images (one image per row).
def random_images(rng):
    return rng.integers(0, 16, size=(NUM_IMAGES, N_IN))


# maxacc: all w0 = 127, so image 0 (all pixels 15) gives the largest acc and h possible,
# and w1 rows 0 and 1 (all -128, all 127) give the smallest and largest o.
def set_maxacc(rng):
    images = random_images(rng)
    images[0, :] = 15
    images[1, :] = 0                 # all h = 0, all o = 0: a tie of all ten, result 0
    w0 = np.full((N_HID, N_IN), 127)
    w1 = rng.integers(-128, 128, size=(N_OUT, N_HID))
    w1[0, :] = -128
    w1[1, :] = 127
    return images, w0, w1


# minacc: all w0 = -128, so every acc is negative (image 0 reaches the minimum), ReLU
# makes every h = 0 and every o = 0, and argmax must return 0 (the first of a tie).
def set_minacc(rng):
    images = random_images(rng)
    images[0, :] = 15
    w0 = np.full((N_HID, N_IN), -128)
    w1 = rng.integers(-128, 128, size=(N_OUT, N_HID))
    return images, w0, w1


# tie: w1 rows 3 and 7 are equal and hold the largest weight, so o[3] = o[7] is the maximum
# and argmax must return 3 (the first maximum), never 7.
def set_tie(rng):
    images = random_images(rng)
    w0 = rng.integers(-128, 128, size=(N_HID, N_IN))
    w1 = rng.integers(-128, 127, size=(N_OUT, N_HID))
    w1[3, :] = 127
    w1[7, :] = 127
    return images, w0, w1


# edge: single pixels and single weights at the edges of the memory rows (lanes 0 and 111,
# the first and the last pixel), acc = +1, -1 and exactly 0. Checks that every pixel meets its
# own weight (a wrong lane or a wrong half of an IM word changes these h).
def set_edge(rng):
    images = random_images(rng)
    images[0, :] = 15
    images[1, :] = 0
    for i in range(2, 7):
        images[i, :] = 0
    images[2, 0] = 15                # only the first pixel (row 0, lane 0)
    images[3, 783] = 15              # only the last pixel (row 6, lane 111)
    images[4, 111] = 15              # last lane of row 0
    images[5, 112] = 15              # first lane of row 1
    images[6, 0] = 1                 # pixel 0 = 1: acc = +1 and -1 below
    for k in range(N_IN):
        if k % 2 == 1:
            images[7, k] = 15        # every other pixel
        else:
            images[7, k] = 0

    w0 = rng.integers(-128, 128, size=(N_HID, N_IN))
    w0[0:10, :] = 0
    w0[0, 0] = 1                     # acc = pixel 0
    w0[1, 0] = -1                    # acc = -pixel 0
    w0[2, 783] = 1                   # acc = last pixel
    w0[3, 111] = -128                # acc = -128 * pixel 111 + 127 * pixel 112
    w0[3, 112] = 127
    # neuron 4 stays all 0: acc = 0, h = 0
    for k in range(N_IN):
        if k % 2 == 0:
            w0[5, k] = 127           # with all pixels 15: acc = 0 exactly
            w0[6, k] = 127
        else:
            w0[5, k] = -127
            w0[6, k] = -128          # with all pixels 15: acc = -5880
    w0[7, 336:448] = 127             # only one memory row (row 3) of the neuron
    w0[8, :] = 1                     # acc = sum of the pixels
    w0[9, :] = -1                    # acc = minus the sum of the pixels
    w1 = rng.integers(-128, 128, size=(N_OUT, N_HID))
    return images, w0, w1


# random: everything random over the full ranges (pixels 0..15, weights -128..127).
def set_random(rng):
    images = random_images(rng)
    w0 = rng.integers(-128, 128, size=(N_HID, N_IN))
    w1 = rng.integers(-128, 128, size=(N_OUT, N_HID))
    return images, w0, w1


# Hex string of an INIT_xx value: the given words, first word on the right.
def init_hex(words, width):
    value = 0
    for i in range(len(words)):
        value = value + (int(words[i]) << (width * i))
    return f"{value:064X}"


# 64-bit word of IM bank j at row a: 16 pixels of 4 bits, pixel p in bits 4p+3..4p.
def im_word(images, bank, a):
    img = a // 8
    r = a % 8
    word = 0
    if img >= NUM_IMAGES or r == 7:
        return 0                     # unused rows and the blank row of each image
    for p in range(16):
        k = 112 * r + 16 * bank + p
        word = word + (int(images[img, k]) << (4 * p))
    return word


# 32-bit word of WM0 bank b at row a: 4 weights of 8 bits (two's complement).
def wm0_word(w0, bank, a):
    m = a // 7
    r = a % 7
    word = 0
    if m >= N_HID:
        return 0
    for q in range(4):
        k = 112 * r + 4 * bank + q
        word = word + ((int(w0[m, k]) & 0xFF) << (8 * q))
    return word


# Copy a course memory file (kind "im" or "wm0"), replacing the header command and the INIT
# value of every bank with the words of these images or weights.
def write_bram_file(template, out_file, kind, data, set_name):
    width = 32
    if kind == "im":
        width = 64
    rows_per_init = 256 // width
    lines = template.read_text().splitlines()
    bank = -1
    new_lines = []
    for line in lines:
        if line.startswith("-- Command:"):
            line = f"-- Command: scripts/gen_extreme.py (extreme-case set '{set_name}')"
        elif line.startswith("-- Date:"):
            line = f"-- Date: {date.today().isoformat()}"
        found = re.match(r"\s*BANK(\d+)\s*:", line)
        if found:
            bank = int(found.group(1))
        init = re.match(r'(\s*INIT_([0-9A-F]{2}) => X")([0-9A-F]{64})(".*)', line)
        if init:
            first = int(init.group(2), 16) * rows_per_init
            words = []
            for a in range(first, first + rows_per_init):
                if kind == "im":
                    words.append(im_word(data, bank, a))
                else:
                    words.append(wm0_word(data, bank, a))
            line = init.group(1) + init_hex(words, width) + init.group(4)
        new_lines.append(line)
    out_file.write_text("\n".join(new_lines) + "\n")


# Copy WMem1.vhd, replacing every row m with the 10 weights of column m of w1.
def write_wmem1(template, out_file, w1, set_name):
    lines = template.read_text().splitlines()
    new_lines = []
    for line in lines:
        if line.startswith("-- Command:"):
            line = f"-- Command: scripts/gen_extreme.py (extreme-case set '{set_name}')"
        elif line.startswith("-- Date:"):
            line = f"-- Date: {date.today().isoformat()}"
        row = re.match(r'(\s*(\d+) => X")([0-9A-F]{20})(".*)', line)
        if row:
            m = int(row.group(2))
            value = 0
            for j in range(N_OUT):
                value = value + ((int(w1[j, m]) & 0xFF) << (8 * j))
            line = row.group(1) + f"{value:020X}" + row.group(4)
        new_lines.append(line)
    out_file.write_text("\n".join(new_lines) + "\n")


# Stop with a message if a set does not test what it is meant to test.
def require(condition, message):
    if not condition:
        sys.exit("gen_extreme.py: " + message)


# Check that each set really contains its extreme case.
def check_purpose(name, hs, os_, results, accs):
    if name == "maxacc":
        require(int(hs[0].min()) == H_MAX, "maxacc: image 0 does not reach h max")
        require(int(os_[0][0]) == O_MIN and int(os_[0][1]) == O_MAX, "maxacc: o min/max not reached")
        require(results[1] == 0 and int(os_[1].max()) == 0, "maxacc: image 1 is not an all-zero tie")
    if name == "minacc":
        require(int(accs[0].min()) == ACC_MIN, "minacc: image 0 does not reach acc min")
        for i in range(NUM_IMAGES):
            require(int(hs[i].max()) == 0 and results[i] == 0, "minacc: some h is not 0")
    if name == "tie":
        for i in range(NUM_IMAGES):
            same = os_[i][3] == os_[i][7]
            biggest = os_[i][3] == os_[i].max()
            require(same and biggest and results[i] == 3, "tie: no tie between o[3] and o[7]")
    if name == "edge":
        require(int(hs[6][0]) == 1 and int(accs[6][1]) == -1, "edge: acc +1/-1 missing")
        require(int(accs[0][5]) == 0, "edge: acc = 0 missing")
        require(int(hs[5][3]) == 127 * 15 and int(hs[4][3]) == 0, "edge: lane test missing")


# Build every set: memory files, check, expected values, GHDL models.
def main():
    makers = [("maxacc", set_maxacc), ("minacc", set_minacc), ("tie", set_tie),
              ("edge", set_edge), ("random", set_random)]
    print("set      img: result (o min .. o max, number of h = 0)")
    for seed in range(len(makers)):
        name, maker = makers[seed]
        rng = np.random.default_rng(seed)
        images, w0, w1 = maker(rng)
        set_dir = MEMS / name

        # memory files in the course format
        set_dir.mkdir(parents=True, exist_ok=True)
        write_bram_file(TEMPLATES / "IMem.vhd", set_dir / "IMem.vhd", "im", images, name)
        write_bram_file(TEMPLATES / "WMem0.vhd", set_dir / "WMem0.vhd", "wm0", w0, name)
        write_wmem1(TEMPLATES / "WMem1.vhd", set_dir / "WMem1.vhd", w1, name)

        # read the files back with the reader of gen_expected.py: they must give the same values
        errors = gen_expected.check_memories(w0, w1, list(images), set_dir)
        require(len(errors) == 0, f"{name}: memory files do not match ({errors[:3]})")

        # expected values with the course model
        hs = []
        os_ = []
        results = []
        accs = []
        for i in range(NUM_IMAGES):
            acc, h, o, result = gen_expected.run_model(w0, w1, images[i], "shift")
            accs.append(acc)
            hs.append(h)
            os_.append(o)
            results.append(result)
        check_purpose(name, hs, os_, results, accs)
        gen_expected.write_package("shift", hs, os_, results, true_digits=results,
                                   out_file=set_dir / "sim" / "mlp_expected_pkg.vhd",
                                   set_name=name, source=f"the extreme-case set '{name}'")
        gen_ghdl_mems.make_imem(set_dir, set_dir / "sim")
        gen_ghdl_mems.make_wmem0(set_dir, set_dir / "sim")

        line = f"{name:8}"
        for i in range(0, NUM_IMAGES, 4):
            line += f" {i}:{results[i]} ({int(os_[i].min())}..{int(os_[i].max())}, {int(np.sum(hs[i] == 0))})"
        print(line)
    print(f"written: {MEMS.relative_to(REPO)}/<set>/ for {len(makers)} sets")



if __name__ == "__main__":
    main()
