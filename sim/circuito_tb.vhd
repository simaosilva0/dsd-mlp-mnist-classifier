-------------------------------------------------------------------------------
-- Testbench of circuito (piece 1: layer 0).
-- Classifies the 16 images back to back (no reset in between) and checks
-- every h[m] on hValid against the software model (mlp_expected_pkg):
-- the value, and that hAddr comes out in order 0..127.
-- Does not assume any latency: it waits for done (timeout 2000 cycles).
-- result and o are checked from piece 2 on.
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

  -- shared between stimulus and monitor
  signal cur_img  : integer range 0 to NUM_IMAGES - 1 := 0;   -- image being classified
  signal h_count  : integer := 0;                             -- h values seen in this run
  signal h_errors : integer := 0;                             -- errors found by the monitor
  signal sim_end  : boolean := false;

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
      hOut   => hOut);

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
      if start = '1' then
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

  -- Stimulus: reset, then classify the 16 images one after the other.
  stimulus : process
    variable run_errors : integer := 0;
    variable latency    : integer := 0;
    variable total      : integer;

    -- One classification: start pulse, wait for done, check the number of h.
    procedure classify(n : integer) is
      variable cycles : integer := 0;
    begin
      wait until falling_edge(clk);              -- change inputs away from the clock edge
      img     <= std_logic_vector(to_unsigned(n, 4));
      cur_img <= n;
      start   <= '1';
      wait until falling_edge(clk);
      start   <= '0';
      cycles  := 1;
      while done /= '1' loop
        wait until falling_edge(clk);
        cycles := cycles + 1;
        if cycles > TIMEOUT then
          report "img " & integer'image(n) & ": timeout, done never went high" severity failure;
        end if;
      end loop;
      if h_count /= 128 then
        report "img " & integer'image(n) & ": " & integer'image(h_count)
          & " h values, expected 128" severity error;
        run_errors := run_errors + 1;
      end if;
      latency := cycles;
      report "img " & integer'image(n) & ": done after " & integer'image(cycles)
        & " cycles, " & integer'image(h_count) & " h checked";
    end procedure;

  begin
    -- synchronous reset for 5 cycles
    reset <= '1';
    for i in 1 to 5 loop
      wait until rising_edge(clk);
    end loop;
    wait until falling_edge(clk);
    reset <= '0';

    -- 16 classifications, no reset in between
    for n in 0 to NUM_IMAGES - 1 loop
      classify(n);
    end loop;

    -- summary
    wait until falling_edge(clk);
    total := h_errors + run_errors;
    if total = 0 then
      report "circuito_tb PASSED (layer 0): 16 images x 128 h match the model, latency "
        & integer'image(latency) & " cycles = "
        & integer'image(latency * (CLK_PERIOD / 1 ps) / 1000) & " ns at "
        & integer'image(CLK_PERIOD / 1 ps) & " ps clock";
    else
      report "circuito_tb FAILED: " & integer'image(total) & " errors" severity failure;
    end if;
    sim_end <= true;
    wait;
  end process;

end behavior;