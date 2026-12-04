-------------------------------------------------------------------------------
-- Control unit of the MLP: the only FSM of the design.
-- Layer 0 (piece 1): row counters, IM/WM0 addresses, stage enables, hValid.
-- Layer 1 (piece 2): ld_q, ld_o, clr_o. WM1 address = hAddr (wired in circuito).
-- Argmax (piece 2): ARGMAX state, counter k, amax_first/amax_step/amax_sel, oValid/oAddr.
--
-- FSM (5 states):  IDLE --start--> RUN --row 895--> DRAIN --last o update-->
--                  ARGMAX --k = 9--> DONE
--                  DONE --start--> RUN   (new classification, no reset needed)
--   start is accepted only in IDLE or DONE (go); it latches img and clears
--   the counters. done = 1 only in DONE.
--
-- Counters (no multipliers):
--   row  0..895, +1 per RUN tick  -> WM0 address (= 7*m + r)
--   r    0..6, row in the neuron  -> IM address img_reg & r (= 8*img + r)
--   hcnt 0..127, +1 per hValid    -> hAddr (and WM1 address)
--   k    0..9, +1 per ARGMAX tick -> amax_sel, oAddr (0 outside ARGMAX)
--
-- Flag chain: in the RUN tick that presents a row, v0 (valid), f0 (row 0 of a
-- neuron) and l0 (row 6) are computed, then shifted one flip-flop per tick so
-- each arrives at a datapath stage together with its row:
--   ld_p = v(1)  ld_t = v(2)  ld_s = v(3)  ld_acc = v(4)  first = f(4)
--   ld_h = l(5)  hValid = ld_q = l(6)  ld_o = l(7)    clr_o = go
--   o_last = h_last delayed 1 tick (the last o update, tick 903)
--
-- Timing: start accepted at tick 0, row 0 presented at tick 1, h[m] valid at
-- tick 7m + 13, h[127] at tick 902, last o update at tick 903, ARGMAX at ticks
-- 904 (k=0) .. 913 (k=9), done = 1 from tick 914.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity control is
  port (
    clk      : in  std_logic;
    reset    : in  std_logic;                       -- synchronous, active high
    start    : in  std_logic;
    img      : in  std_logic_vector(3 downto 0);
    -- memory addresses
    addr_im  : out std_logic_vector(6 downto 0);    -- 8*img + r
    addr_wm0 : out std_logic_vector(9 downto 0);    -- 7*m + r = row
    -- datapath control
    ld_p     : out std_logic;
    ld_t     : out std_logic;
    ld_s     : out std_logic;
    ld_acc   : out std_logic;
    first    : out std_logic;
    ld_h     : out std_logic;
    -- outputs of the MLP
    hValid   : out std_logic;
    hAddr    : out std_logic_vector(6 downto 0);
    done     : out std_logic;
    -- layer 1 (piece 2)
    ld_q     : out std_logic;   -- layer 1 stage Q: q <= (w1 * h) >> 5
    ld_o     : out std_logic;   -- layer 1 stage O: o <= o + q
    clr_o    : out std_logic;   -- clear o (start accepted)
    -- argmax (piece 2)
    amax_first : out std_logic;                      -- ARGMAX tick k=0: best <= o[0]
    amax_step  : out std_logic;                      -- ARGMAX ticks k=1..9: compare o[k]
    amax_sel   : out std_logic_vector(3 downto 0);   -- k
    -- o for the testbench (temporary)
    oValid     : out std_logic;                      -- oOut holds o[oAddr]
    oAddr      : out std_logic_vector(3 downto 0)    -- k
    );
end control;

architecture behavioral of control is

  type state_t is (S_IDLE, S_RUN, S_DRAIN, S_ARGMAX, S_DONE);
  signal state, next_state : state_t := S_IDLE;

  signal img_reg : unsigned(3 downto 0) := (others => '0');   -- image latched at start
  signal row     : unsigned(9 downto 0) := (others => '0');   -- WM0 row, 0..895
  signal r       : unsigned(2 downto 0) := (others => '0');   -- row inside the neuron, 0..6

  signal go       : std_logic;   -- a start that is accepted
  signal last_row : std_logic;   -- RUN is presenting row 895 (the last one)
  signal h_last   : std_logic;   -- h[127] is out: the pipeline is empty (part 6)
  signal o_last   : std_logic := '0';   -- last o update (h[127]'s terms): one tick after h_last
  signal k         : unsigned(3 downto 0) := (others => '0');   -- argmax index, 0..9
  signal amax_last : std_logic;                                 -- ARGMAX at k = 9

  -- flags computed when a row's address is presented (RUN tick) ...
  signal v0, f0, l0 : std_logic;
  -- ... and delayed one flip-flop per tick, so they arrive with their row
  signal v : std_logic_vector(1 to 4) := (others => '0');   -- valid row
  signal f : std_logic_vector(1 to 4) := (others => '0');   -- first row of a neuron
  signal l : std_logic_vector(1 to 7) := (others => '0');   -- last row of a neuron

  signal hcnt : unsigned(6 downto 0) := (others => '0');    -- index of the next h to come out


begin

  -- start is accepted only when not running; during a run it is ignored.
  go       <= '1' when start = '1' and (state = S_IDLE or state = S_DONE) else '0';
  last_row <= '1' when state = S_RUN and row = 895 else '0';

  -- FSM state register (synchronous reset)
  state_reg : process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        state <= S_IDLE;
      else
        state <= next_state;
      end if;
    end if;
  end process;

  -- FSM next state
  next_state_logic : process (state, go, last_row, o_last, amax_last)
  begin
    case state is
      when S_IDLE =>
        if go = '1' then next_state <= S_RUN; else next_state <= S_IDLE; end if;
      when S_RUN =>
        if last_row = '1' then next_state <= S_DRAIN; else next_state <= S_RUN; end if;
      when S_DRAIN =>
        if o_last = '1' then next_state <= S_ARGMAX; else next_state <= S_DRAIN; end if;
      when S_ARGMAX =>
        if amax_last = '1' then next_state <= S_DONE; else next_state <= S_ARGMAX; end if;
      when S_DONE =>
        if go = '1' then next_state <= S_RUN; else next_state <= S_DONE; end if;
    end case;
  end process;

  -- Counters: cleared by reset or by an accepted start, advanced on every RUN tick.
  counters : process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        row     <= (others => '0');
        r       <= (others => '0');
        img_reg <= (others => '0');
      elsif go = '1' then
        row     <= (others => '0');
        r       <= (others => '0');
        img_reg <= unsigned(img);
      elsif state = S_RUN then
        row <= row + 1;
        if r = 6 then
          r <= (others => '0');
        else
          r <= r + 1;
        end if;
      end if;
    end if;
  end process;

  -- Memory addresses (no multiplier: 8*img + r is concatenation, 7*m + r is counted)
  addr_wm0 <= std_logic_vector(row);
  addr_im  <= std_logic_vector(img_reg & r);

  done <= '1' when state = S_DONE else '0';

  -- Flags of the row whose address is presented in this tick.
  v0 <= '1' when state = S_RUN else '0';
  f0 <= '1' when state = S_RUN and r = 0 else '0';
  l0 <= '1' when state = S_RUN and r = 6 else '0';

  -- Flag chain: one flip-flop per tick (shift registers).
  flag_chain : process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        v      <= (others => '0');
        f      <= (others => '0');
        l      <= (others => '0');
        o_last <= '0';
      else
        v      <= v0 & v(1 to 3);
        f      <= f0 & f(1 to 3);
        l      <= l0 & l(1 to 6);
        o_last <= h_last;
      end if;
    end if;
  end process;

  -- Neuron counter for hAddr: cleared at start, +1 after each hValid.
  h_counter : process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' or go = '1' then
        hcnt <= (others => '0');
      elsif l(6) = '1' then
        hcnt <= hcnt + 1;
      end if;
    end if;
  end process;

    -- Argmax counter: 0 outside ARGMAX, +1 per ARGMAX tick (0..9).
  amax_counter : process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' or state /= S_ARGMAX then
        k <= (others => '0');
      else
        k <= k + 1;
      end if;
    end if;
  end process;

  amax_last <= '1' when state = S_ARGMAX and k = 9 else '0';

  -- Each stage uses the flag of the row it holds now.
  ld_p   <= v(1);   -- row data is at the memory output
  ld_t   <= v(2);   -- row is in p_reg
  ld_s   <= v(3);   -- row is in t_reg
  ld_acc <= v(4);   -- row is in rowsum
  first  <= f(4);   -- that row is row 0 of a neuron
  ld_h   <= l(5);   -- acc holds a finished neuron
  hValid <= l(6);   -- h_reg holds that neuron
  hAddr  <= std_logic_vector(hcnt);
  h_last <= '1' when l(6) = '1' and hcnt = 127 else '0';
  ld_q   <= l(6);   -- h_reg holds h[m], WM1 outputs row m
  ld_o   <= l(7);   -- q_reg holds h[m]'s 10 terms
  clr_o  <= go;     -- new classification: o starts from 0
  amax_first <= '1' when state = S_ARGMAX and k = 0  else '0';
  amax_step  <= '1' when state = S_ARGMAX and k /= 0 else '0';
  amax_sel   <= std_logic_vector(k);
  oValid     <= '1' when state = S_ARGMAX else '0';
  oAddr      <= std_logic_vector(k);
  
end behavioral;