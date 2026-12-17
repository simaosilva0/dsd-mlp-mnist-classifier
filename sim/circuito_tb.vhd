-------------------------------------------------------------------------------
-- Testbench of circuito (pieces 1 and 2).
-- Classifies the 16 images back to back (no reset in between) and checks,
-- against the software model (mlp_expected_pkg):
--   h_monitor  every h[m] on hValid: value, and hAddr in order 0..127
--   o_monitor  every o[j] on oValid: value, and oAddr in order 0..9
--   stimulus   after done: 128 h and 10 o seen, result = RESULT_EXP
-- Reports the number of correct classifications (result = digit drawn).
-- Piece 3, restart tests (after the 16 images): the same image twice, start
-- during a run (ignored), reset in the middle of a run, done/result held.
-- Every run also checks: done = 0 right after start, same latency as before.
-- Memory set: the course memories, or an extreme-case set (./run_sets.sh <set>).
-- Does not assume any latency: it waits for done (timeout 2000 cycles).
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.mlp_expected_pkg.all;

entity circuito_tb is
  generic (
    CLK_PERIOD : time := 10 ns
    );
end circuito_tb;

architecture behavior of circuito_tb is

  -- circuito ports
  signal clk    : std_logic := '0';
  signal reset  : std_logic := '1';
  signal start  : std_logic := '0';
  signal img    : std_logic_vector(3 downto 0) := (others => '0');
  signal done   : std_logic;
  signal result : std_logic_vector(3 downto 0);
  signal hValid : std_logic;
  signal hAddr  : std_logic_vector(6 downto 0);
  signal hOut   : std_logic_vector(20 downto 0);
  signal oValid : std_logic;
  signal oAddr  : std_logic_vector(3 downto 0);
  signal oOut   : std_logic_vector(30 downto 0);

  -- shared between stimulus and monitor
  signal cur_img  : integer range 0 to NUM_IMAGES - 1 := 0;   -- image being classified
  signal h_count  : integer := 0;                             -- h values seen in this run
  signal h_errors : integer := 0;                             -- errors found by the monitor
  signal o_count  : integer := 0;                             -- o values seen in this run
  signal o_errors : integer := 0;                             -- errors found by o_monitor
  signal sim_end  : boolean := false;
  signal run_start : std_logic := '0';   -- 1 with an accepted start (a start sent during a run is not)

  constant TIMEOUT : integer := 2000;     -- cycles
  constant MAC_L0  : integer := 128 * 784;

begin

  -- Circuit under test
  uut : entity work.circuito
    port map (
      clk    => clk,
      reset  => reset,
      start  => start,
      img    => img,
      done   => done,
      result => result,
      hValid => hValid,
      hAddr  => hAddr,
      hOut   => hOut,
      oValid => oValid,
      oAddr  => oAddr,
      oOut   => oOut);

  -- Clock: runs until the stimulus says the simulation is over.
  clk_process : process
  begin
    while not sim_end loop
      clk <= '0';
      wait for CLK_PERIOD / 2;
      clk <= '1';
      wait for CLK_PERIOD / 2;
    end loop;
    wait;
  end process;

  -- Monitor: checks every h[m] when hValid = 1.
  h_monitor : process (clk)
    variable m : integer;
  begin
    if rising_edge(clk) then
      if run_start = '1' then
        h_count <= 0;                                -- new run
      elsif hValid = '1' then
        m := to_integer(unsigned(hAddr));
        if m /= h_count then
          report "img " & integer'image(cur_img) & ": hAddr = " & integer'image(m)
            & ", expected " & integer'image(h_count) & " (wrong order)" severity error;
          h_errors <= h_errors + 1;
        elsif to_integer(unsigned(hOut)) /= H_EXP(cur_img)(m) then
          report "img " & integer'image(cur_img) & ": h[" & integer'image(m) & "] = "
            & integer'image(to_integer(unsigned(hOut))) & ", expected "
            & integer'image(H_EXP(cur_img)(m)) severity error;
          h_errors <= h_errors + 1;
        end if;
        h_count <= h_count + 1;
      end if;
    end if;
  end process;

    -- Monitor: checks every o[j] when oValid = 1 (during the argmax scan).
  o_monitor : process (clk)
    variable j : integer;
  begin
    if rising_edge(clk) then
      if run_start = '1' then
        o_count <= 0;                                -- new run
      elsif oValid = '1' then
        j := to_integer(unsigned(oAddr));
        if j > 9 or j /= o_count then
          report "img " & integer'image(cur_img) & ": oAddr = " & integer'image(j)
            & ", expected " & integer'image(o_count) & " (wrong order)" severity error;
          o_errors <= o_errors + 1;
        elsif to_integer(signed(oOut)) /= O_EXP(cur_img)(j) then
          report "img " & integer'image(cur_img) & ": o[" & integer'image(j) & "] = "
            & integer'image(to_integer(signed(oOut))) & ", expected "
            & integer'image(O_EXP(cur_img)(j)) severity error;
          o_errors <= o_errors + 1;
        end if;
        o_count <= o_count + 1;
      end if;
    end if;
  end process;

  -- Stimulus: reset, then classify the 16 images one after the other.
  stimulus : process
    variable run_errors : integer := 0;
    variable correct    : integer := 0;   -- result = digit actually drawn
    variable latency    : integer := 0;
    variable total      : integer;

    -- One classification: start pulse, wait for done, check counts and result.
    -- If poke_at > 0, start is pressed again at that cycle with image poke_img:
    -- the circuit must ignore it (same result, same latency).
    procedure classify(n : integer; poke_at : integer := 0; poke_img : integer := 0) is
      variable cycles : integer := 0;
      variable r      : integer;
    begin
      wait until falling_edge(clk);              -- change inputs away from the clock edge
      img       <= std_logic_vector(to_unsigned(n, 4));
      cur_img   <= n;
      start     <= '1';
      run_start <= '1';
      wait until falling_edge(clk);
      start     <= '0';
      run_start <= '0';
      cycles    := 1;

      -- the run has started: done must be 0 now (also after a previous run)
      if done /= '0' then
        report "img " & integer'image(n) & ": done still 1 after start" severity error;
        run_errors := run_errors + 1;
      end if;

      while done /= '1' loop
        wait until falling_edge(clk);
        cycles := cycles + 1;
        if cycles > TIMEOUT then
          report "img " & integer'image(n) & ": timeout, done never went high" severity failure;
        end if;
        -- second start during the run (another image), for one cycle
        if cycles = poke_at then
          img   <= std_logic_vector(to_unsigned(poke_img, 4));
          start <= '1';
        end if;
        if cycles = poke_at + 1 then
          img   <= std_logic_vector(to_unsigned(n, 4));
          start <= '0';
        end if;
      end loop;

      if h_count /= 128 then
        report "img " & integer'image(n) & ": " & integer'image(h_count)
          & " h values, expected 128" severity error;
        run_errors := run_errors + 1;
      end if;
      if o_count /= 10 then
        report "img " & integer'image(n) & ": " & integer'image(o_count)
          & " o values, expected 10" severity error;
        run_errors := run_errors + 1;
      end if;

      r := to_integer(unsigned(result));
      if r /= RESULT_EXP(n) then
        report "img " & integer'image(n) & ": result = " & integer'image(r)
          & ", model says " & integer'image(RESULT_EXP(n)) severity error;
        run_errors := run_errors + 1;
      end if;
      if r = TRUE_DIGIT(n) then
        correct := correct + 1;
      end if;

      -- every run must take as long as the one before
      if latency /= 0 and cycles /= latency then
        report "img " & integer'image(n) & ": done after " & integer'image(cycles)
          & " cycles, the previous run took " & integer'image(latency) severity error;
        run_errors := run_errors + 1;
      end if;

      latency := cycles;
      report "img " & integer'image(n) & ": result " & integer'image(r)
        & " (model " & integer'image(RESULT_EXP(n)) & ", drawn " & integer'image(TRUE_DIGIT(n))
        & "), done after " & integer'image(cycles) & " cycles";
    end procedure;

    -- Start image n, then reset the circuit after at_cycle cycles: done must be 0.
    procedure reset_mid_run(n : integer; at_cycle : integer) is
    begin
      wait until falling_edge(clk);
      img       <= std_logic_vector(to_unsigned(n, 4));
      cur_img   <= n;
      start     <= '1';
      run_start <= '1';
      wait until falling_edge(clk);
      start     <= '0';
      run_start <= '0';
      for i in 2 to at_cycle loop
        wait until falling_edge(clk);
      end loop;

      -- synchronous reset for 2 cycles
      reset <= '1';
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      reset <= '0';
      if done /= '0' or hValid /= '0' then
        report "reset during img " & integer'image(n) & ": done or hValid not 0 after reset"
          severity error;
        run_errors := run_errors + 1;
      end if;
      report "img " & integer'image(n) & ": reset after " & integer'image(at_cycle) & " cycles";
    end procedure;

    -- After a run: done stays 1 and result stays the same for n_cycles cycles.
    procedure hold_check(n_cycles : integer) is
      variable r : std_logic_vector(3 downto 0);
    begin
      r := result;
      for i in 1 to n_cycles loop
        wait until falling_edge(clk);
        if done /= '1' or result /= r then
          report "done or result changed with no start (cycle " & integer'image(i) & ")"
            severity error;
          run_errors := run_errors + 1;
          return;
        end if;
      end loop;
      report "done and result held for " & integer'image(n_cycles) & " cycles";
    end procedure;

  begin
    -- synchronous reset for 20 cycles (200 ns). In the post-implementation timing
    -- simulation the global reset (GSR) holds every flip-flop for the first 100 ns,
    -- so the first start must come after that.
    reset <= '1';
    for i in 1 to 20 loop
      wait until rising_edge(clk);
    end loop;
    wait until falling_edge(clk);
    reset <= '0';

    -- 16 classifications, no reset in between
    for n in 0 to NUM_IMAGES - 1 loop
      classify(n);
    end loop;
    -- only the course images have drawn digits (the extreme-case sets of piece 3 don't)
    if SET_NAME = "course" then
      report integer'image(correct) & " of " & integer'image(NUM_IMAGES)
        & " images classified correctly (vs the drawn digit)";
    end if;

    -- piece 3: restart tests
    report "restart test 1: the same image twice";
    classify(7);
    classify(7);
    report "restart test 2: start pressed again during a run (cycle 400, image 12)";
    classify(3, 400, 12);
    report "restart test 3: reset in the middle of a run, then a new start";
    reset_mid_run(9, 300);
    classify(4);
    report "restart test 4: done and result held until the next start";
    hold_check(50);

    -- summary
    wait until falling_edge(clk);
    total := h_errors + o_errors + run_errors;
    if total = 0 then
      report "circuito_tb PASSED (set " & SET_NAME & "): all h, o and result match the model, restart tests pass (division "
        & DIV_MODE & "), latency " & integer'image(latency) & " cycles = "
        & integer'image(latency * (CLK_PERIOD / 1 ps) / 1000) & " ns at "
        & integer'image(CLK_PERIOD / 1 ps) & " ps clock";
    else
      report "circuito_tb FAILED: " & integer'image(total) & " errors" severity failure;
    end if;
    sim_end <= true;
    wait;
  end process;
  
end behavior;