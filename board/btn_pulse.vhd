-------------------------------------------------------------------------------
-- btn_pulse: one clean 1-clock pulse for each press of a board button.
--   sync      2 flip-flops: the button is not synchronous to clk, so its first
--             flip-flop can go metastable; the second one gives it a cycle to settle.
--   debounce  a mechanical button bounces for a few ms. The input must stay
--             different from the stable value for DEBOUNCE cycles in a row before
--             the stable value changes (1 000 000 cycles = 10 ms at 100 MHz).
--   pulse     1 for exactly one clock when the stable value goes from 0 to 1.
-- Latency: about DEBOUNCE + 3 clocks from the press to the pulse.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity btn_pulse is
  generic (
    DEBOUNCE : positive := 1_000_000   -- cycles the button must be steady (10 ms)
    );
  port (
    clk   : in  std_logic;
    btn   : in  std_logic;             -- raw button pin
    pulse : out std_logic              -- 1 for one clock per press
    );
end btn_pulse;

architecture behavioral of btn_pulse is

  signal s1, s2   : std_logic := '0';                      -- synchroniser
  signal stable   : std_logic := '0';                      -- debounced button
  signal stable_d : std_logic := '0';                      -- stable, one clock later
  signal count    : integer range 0 to DEBOUNCE - 1 := 0;  -- cycles the input differs

begin

  process (clk)
  begin
    if rising_edge(clk) then
      -- synchroniser
      s1 <= btn;
      s2 <= s1;

      -- debounce: accept a new value only after DEBOUNCE equal cycles
      if s2 = stable then
        count <= 0;
      elsif count = DEBOUNCE - 1 then
        stable <= s2;
        count  <= 0;
      else
        count <= count + 1;
      end if;

      stable_d <= stable;
    end if;
  end process;

  -- rising edge of the debounced button
  pulse <= stable and not stable_d;

end behavioral;
