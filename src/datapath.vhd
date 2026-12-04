-------------------------------------------------------------------------------
-- Datapath of the MLP: layer 0 (piece 1), layer 1 and argmax (piece 2).
-- Only registers and operators; every decision comes from control.
--
-- One memory row (112 pixels from IM, 112 weights from WM0) goes in per clock
-- and moves through 4 pipeline stages, one register after each:
--
--   P  112 products pixel x w0 (4b unsigned x 8b signed)   -> p_reg  112 x 12b
--   T  adder tree levels 1-3 (112 -> 56 -> 28 -> 14)        -> t_reg   14 x 15b
--   S  adder tree levels 4-7 (14 -> 7 -> 4 -> 2 -> 1)       -> rowsum       19b
--   A  acc <= (first ? 0 : acc) + rowsum, 7 rows/neuron    -> acc          22b
--
-- When acc holds a finished neuron (ld_h), h_reg <= ReLU(acc) (21b unsigned),
-- which drives hOut. At the same edge acc starts the next neuron (first = 1).
--
-- Layer 1, two stages for each h[m] (WM1 row m gives w1[0..9][m]):
--   Q  (ld_q, the hValid tick)  q_reg[j] <= (w1[j][m] * h[m]) >> 5    10 x 24b
--   O  (ld_o, one tick later)   o_reg[j] <= o_reg[j] + q_reg[j]        10 x 31b
-- o is cleared by clr_o (start accepted). ">> 5" = division by 32, mode 'shift'.
--
-- Argmax, sequential, one comparator (control gives k = amax_sel, 0..9):
--   k=0 (amax_first)   best_val <= o[0], best_idx <= 0
--   k=1..9 (amax_step) if o[k] > best_val: best_val <= o[k], best_idx <= k
-- Strict ">" keeps the first maximum on a tie. result = best_idx, oOut = o[k].
--
-- Latency: memory data -> p_reg 1 clock, -> t_reg 2, -> rowsum 3, -> acc 4.
-- Bit widths are the minimum for no loss of precision (see README).
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity datapath is
  port (
    clk      : in  std_logic;
    -- memory data (one row = 112 values)
    im_data  : in  std_logic_vector(447 downto 0);   -- 112 pixels  x 4 bits
    wm0_data : in  std_logic_vector(895 downto 0);   -- 112 weights x 8 bits
    -- control signals (from control)
    ld_p     : in  std_logic;   -- stage P holds a real row: load the products
    ld_s     : in  std_logic;   -- stage S holds a real row: load the row sum
    ld_acc   : in  std_logic;   -- stage A holds a real row: update acc
    first    : in  std_logic;   -- that row is row 0 of a neuron: acc <= 0 + row sum
    ld_h     : in  std_logic;   -- acc holds a finished neuron: h <= ReLU(acc)
    ld_t     : in  std_logic;   -- stage T holds a real row: load the 14 partial sums
    -- result of layer 0
    hOut     : out std_logic_vector(20 downto 0);

      -- layer 1 (piece 2)
    wm1_data : in  std_logic_vector(79 downto 0);   -- 10 weights x 8 bits: w1[j][m] in bits 8j+7..8j
    ld_q     : in  std_logic;   -- h_reg holds h[m]: q[j] <= (w1[j][m] * h[m]) >> 5
    ld_o     : in  std_logic;   -- q holds neuron m's terms: o[j] <= o[j] + q[j]
    clr_o    : in  std_logic;   -- start accepted: o[j] <= 0
    -- argmax (piece 2)
    amax_first : in  std_logic;                     -- scan tick k=0: best <= o[0]
    amax_step  : in  std_logic;                     -- scan ticks k=1..9: keep o[k] if bigger
    amax_sel   : in  std_logic_vector(3 downto 0);  -- k: which o is read this tick
    oOut       : out std_logic_vector(30 downto 0); -- o[amax_sel] (testbench, temporary)
    result     : out std_logic_vector(3 downto 0)   -- index of the first maximum
    );
end datapath;

architecture behavioral of datapath is

  constant LANES : integer := 112;

  -- one memory row, cut into 112 numbers
  type pix_array_t is array (0 to LANES - 1) of unsigned(3 downto 0);
  type w_array_t   is array (0 to LANES - 1) of signed(7 downto 0);

  signal pix : pix_array_t;
  signal w   : w_array_t;

  -- stage P: products
  type prod_array_t is array (0 to LANES - 1) of signed(11 downto 0);
  signal p_reg : prod_array_t := (others => (others => '0'));

    -- adder tree: one array type per level (the width grows by 1 bit per level)
  type l1_t is array (0 to 55) of signed(12 downto 0);
  type l2_t is array (0 to 27) of signed(13 downto 0);
  type l3_t is array (0 to 13) of signed(14 downto 0);
  type l4_t is array (0 to 6)  of signed(15 downto 0);
  type l5_t is array (0 to 3)  of signed(16 downto 0);
  type l6_t is array (0 to 1)  of signed(17 downto 0);

  signal l1 : l1_t;
  signal l2 : l2_t;
  signal l3 : l3_t;
  signal l4 : l4_t;
  signal l5 : l5_t;
  signal l6 : l6_t;
  signal l7 : signed(18 downto 0);

  -- pipeline registers inside the tree
  signal t_reg  : l3_t                := (others => (others => '0'));  -- 14 partial sums
  signal rowsum : signed(18 downto 0) := (others => '0');              -- sum of one row

    -- stage A: accumulator of one neuron (7 rows)
  constant ACC_W : integer := 22;
  signal acc_op : signed(ACC_W - 1 downto 0);                     -- 0 or acc
  signal acc    : signed(ACC_W - 1 downto 0) := (others => '0');

  -- h[m] after ReLU
  signal h_reg  : unsigned(20 downto 0) := (others => '0');

    -- layer 1: the 10 weights of WM1 row m, one per digit j
  type w1_array_t is array (0 to 9) of signed(7 downto 0);
  signal w1 : w1_array_t;

  -- stage Q: (w1 * h) >> 5 for each digit (24 bits)
  type q_array_t is array (0 to 9) of signed(23 downto 0);
  signal q_reg : q_array_t := (others => (others => '0'));

  -- stage O: the 10 scores (31 bits)
  type o_array_t is array (0 to 9) of signed(30 downto 0);
  signal o_reg : o_array_t := (others => (others => '0'));

  -- argmax
  signal o_sel    : signed(30 downto 0);                       -- o[amax_sel] (10:1 mux)
  signal best_val : signed(30 downto 0) := (others => '0');    -- biggest o seen so far
  signal best_idx : unsigned(3 downto 0) := (others => '0');   -- its index (= result)

begin

   -- Unpacking: pure wiring, no logic.
  unpack : for i in 0 to LANES - 1 generate
    pix(i) <= unsigned(im_data(4*i + 3 downto 4*i));
    w(i)   <= signed(wm0_data(8*i + 7 downto 8*i));
  end generate;

  -- Stage P: 112 products pixel x weight, registered.
  -- pixel is 4-bit unsigned: put a '0' in front to make it 5-bit signed (0..15).
  -- 5 x 8 bits signed = 13 bits; the real range -1920..1905 fits in 12, so resize to 12.
  stage_p : process (clk)
  begin
    if rising_edge(clk) then
      if ld_p = '1' then
        for i in 0 to LANES - 1 loop
          p_reg(i) <= resize(signed('0' & pix(i)) * w(i), 12);
        end loop;
      end if;
    end if;
  end process;

  -- Stage T: levels 1 to 3 of the tree (112 -> 56 -> 28 -> 14), combinational.
  -- Each operand is widened by 1 bit before adding, so the sum cannot overflow.
  tree_l1 : for i in 0 to 55 generate
    l1(i) <= resize(p_reg(2*i), 13) + resize(p_reg(2*i + 1), 13);
  end generate;
  tree_l2 : for i in 0 to 27 generate
    l2(i) <= resize(l1(2*i), 14) + resize(l1(2*i + 1), 14);
  end generate;
  tree_l3 : for i in 0 to 13 generate
    l3(i) <= resize(l2(2*i), 15) + resize(l2(2*i + 1), 15);
  end generate;

  stage_t : process (clk)
  begin
    if rising_edge(clk) then
      if ld_t = '1' then
        t_reg <= l3;
      end if;
    end if;
  end process;

  -- Stage S: levels 4 to 7 of the tree (14 -> 7 -> 4 -> 2 -> 1), combinational.
  tree_l4 : for i in 0 to 6 generate
    l4(i) <= resize(t_reg(2*i), 16) + resize(t_reg(2*i + 1), 16);
  end generate;
  -- 7 values: pair 0+1, 2+3, 4+5; value 6 is passed down unchanged (only widened)
  tree_l5 : for i in 0 to 2 generate
    l5(i) <= resize(l4(2*i), 17) + resize(l4(2*i + 1), 17);
  end generate;
  l5(3) <= resize(l4(6), 17);
  tree_l6 : for i in 0 to 1 generate
    l6(i) <= resize(l5(2*i), 18) + resize(l5(2*i + 1), 18);
  end generate;
  l7 <= resize(l6(0), 19) + resize(l6(1), 19);

  stage_s : process (clk)
  begin
    if rising_edge(clk) then
      if ld_s = '1' then
        rowsum <= l7;
      end if;
    end if;
  end process;

  -- Stage A: acc <= (first ? 0 : acc) + rowsum   (the "first" trick from Lab 2)
  acc_op <= (others => '0') when first = '1' else acc;

  stage_a : process (clk)
  begin
    if rising_edge(clk) then
      if ld_acc = '1' then
        acc <= acc_op + resize(rowsum, ACC_W);
      end if;
    end if;
  end process;

  -- ReLU and h register: loaded when acc holds a finished neuron.
  -- acc(21) is the sign bit: 1 = negative -> h = 0; otherwise h = the 21 lower bits.
  h_register : process (clk)
  begin
    if rising_edge(clk) then
      if ld_h = '1' then
        if acc(ACC_W - 1) = '1' then
          h_reg <= (others => '0');
        else
          h_reg <= unsigned(acc(20 downto 0));
        end if;
      end if;
    end if;
  end process;

  hOut <= std_logic_vector(h_reg);

  -- Layer 1 unpacking: weight j is in bits 8j+7..8j (pure wiring).
  unpack_w1 : for j in 0 to 9 generate
    w1(j) <= signed(wm1_data(8*j + 7 downto 8*j));
  end generate;

  -- Stage Q: 10 products w1 x h, each shifted right by 5 (division by 32, mode 'shift').
  -- h is 21-bit unsigned: a '0' in front makes it 22-bit signed. 22 x 8 = 30 bits; the real
  -- range fits in 29, so bit 29 is just a copy of the sign. ">> 5" = keep bits 28..5 (24 bits).
  stage_q : process (clk)
    variable prod : signed(29 downto 0);
  begin
    if rising_edge(clk) then
      if ld_q = '1' then
        for j in 0 to 9 loop
          prod     := signed('0' & h_reg) * w1(j);
          q_reg(j) <= prod(28 downto 5);
        end loop;
      end if;
    end if;
  end process;

  -- Stage O: o[j] += q[j]. Cleared when a start is accepted (clr_o has priority).
  stage_o : process (clk)
  begin
    if rising_edge(clk) then
      if clr_o = '1' then
        o_reg <= (others => (others => '0'));
      elsif ld_o = '1' then
        for j in 0 to 9 loop
          o_reg(j) <= o_reg(j) + resize(q_reg(j), 31);
        end loop;
      end if;
    end if;
  end process;

  -- Argmax: 10:1 mux that picks o[k]. Indexes above 9 don't exist: give 0 instead.
  o_sel <= o_reg(to_integer(unsigned(amax_sel))) when unsigned(amax_sel) <= 9
           else (others => '0');

  -- Sequential scan, one comparator. Strict ">": on a tie the old (lower) index stays,
  -- so the first maximum wins, as in the PDF pseudocode.
  argmax : process (clk)
  begin
    if rising_edge(clk) then
      if amax_first = '1' then
        best_val <= o_sel;
        best_idx <= unsigned(amax_sel);
      elsif amax_step = '1' and o_sel > best_val then
        best_val <= o_sel;
        best_idx <= unsigned(amax_sel);
      end if;
    end if;
  end process;

  oOut   <= std_logic_vector(o_sel);
  result <= std_logic_vector(best_idx);

  end behavioral;