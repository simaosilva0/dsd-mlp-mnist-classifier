-------------------------------------------------------------------------------
-- board_top: the MLP circuit (circuito) on the Basys 3 board (PDF, Figure 5).
--   SW3..SW0  image to classify (img), synchronised with 2 flip-flops
--   BTNU      reset (synchronous, active high), synchronised with 2 flip-flops
--   BTNC      start: synchronised, debounced, one 1-clock pulse per press (btn_pulse)
--   LD0       done
--   display   AN3 (leftmost): the selected image, 0..F
--             AN0 (rightmost): result, only while done = 1 (blank before)
--             AN2, AN1 and the decimal point are off
-- One global clock (100 MHz). The display is multiplexed by a counter whose top
-- bit selects the digit: it is a select signal, not a clock.
-- Ports as in board/basys3.xdc.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity board_top is
  generic (
    DEBOUNCE     : positive := 1_000_000;   -- BTNC debounce: 10 ms at 100 MHz
    REFRESH_BITS : positive := 17           -- each digit lit for 2^17 clocks (1.3 ms)
    );
  port (
    clk  : in  std_logic;                     -- 100 MHz
    btnU : in  std_logic;                     -- reset
    btnC : in  std_logic;                     -- start
    sw   : in  std_logic_vector(3 downto 0);  -- img
    led0 : out std_logic;                     -- done
    seg  : out std_logic_vector(6 downto 0);  -- segments g..a, active low
    dp   : out std_logic;                     -- decimal point, active low
    an   : out std_logic_vector(3 downto 0)   -- digit enables, active low
    );
end board_top;

architecture structural of board_top is

  -- synchronisers (the buttons and switches are not synchronous to clk)
  signal rst_s1, reset : std_logic := '0';
  signal sw_s1, img    : std_logic_vector(3 downto 0) := (others => '0');

  signal start  : std_logic;
  signal done   : std_logic;
  signal result : std_logic_vector(3 downto 0);

  -- display
  signal refresh : unsigned(REFRESH_BITS - 1 downto 0) := (others => '0');
  signal value   : std_logic_vector(3 downto 0);   -- hex digit shown now

begin

  -- BTNU and the switches: 2 flip-flops each. Reset needs no debounce: a bouncing
  -- reset only resets the circuit a few more times.
  sync : process (clk)
  begin
    if rising_edge(clk) then
      rst_s1 <= btnU;
      reset  <= rst_s1;
      sw_s1  <= sw;
      img    <= sw_s1;
    end if;
  end process;

  -- BTNC: one start pulse per press
  u_start : entity work.btn_pulse
    generic map (
      DEBOUNCE => DEBOUNCE)
    port map (
      clk   => clk,
      btn   => btnC,
      pulse => start);

  -- The MLP circuit. The testbench ports are not used on the board.
  u_mlp : entity work.circuito
    port map (
      clk    => clk,
      reset  => reset,
      start  => start,
      img    => img,
      done   => done,
      result => result,
      hValid => open,
      hAddr  => open,
      hOut   => open,
      oValid => open,
      oAddr  => open,
      oOut   => open);

  led0 <= done;

  -- Display: the counter's top bit chooses the digit (0: AN3 = img, 1: AN0 = result).
  refresh_counter : process (clk)
  begin
    if rising_edge(clk) then
      refresh <= refresh + 1;
    end if;
  end process;

  digit_select : process (refresh, img, result, done)
  begin
    if refresh(REFRESH_BITS - 1) = '0' then
      an    <= "0111";
      value <= img;
    else
      value <= result;
      if done = '1' then
        an <= "1110";
      else
        an <= "1111";           -- no result yet: digit off
      end if;
    end if;
  end process;

  -- Hex digit to segments (bit 6 = g ... bit 0 = a, 0 = segment on).
  decoder : process (value)
  begin
    case value is
      when "0000" => seg <= "1000000";   -- 0
      when "0001" => seg <= "1111001";   -- 1
      when "0010" => seg <= "0100100";   -- 2
      when "0011" => seg <= "0110000";   -- 3
      when "0100" => seg <= "0011001";   -- 4
      when "0101" => seg <= "0010010";   -- 5
      when "0110" => seg <= "0000010";   -- 6
      when "0111" => seg <= "1111000";   -- 7
      when "1000" => seg <= "0000000";   -- 8
      when "1001" => seg <= "0010000";   -- 9
      when "1010" => seg <= "0001000";   -- A
      when "1011" => seg <= "0000011";   -- b
      when "1100" => seg <= "1000110";   -- C
      when "1101" => seg <= "0100001";   -- d
      when "1110" => seg <= "0000110";   -- E
      when others => seg <= "0001110";   -- F
    end case;
  end process;

  dp <= '1';

end structural;
