-------------------------------------------------------------------------------
-- Testbench of board_top (piece 4), with the course memories.
-- Short debounce and refresh (generics) so the simulation stays small.
-- Presses BTNC with bounce on both edges and checks:
--   - exactly one 1-clock start pulse per press (a second btn_pulse on the same
--     button, counted by the testbench)
--   - LD0 = done, and the display: AN3 = selected image, AN0 = result only
--     after done (blank after reset, before any classification)
--   - three images in a row with no reset, then BTNU resets (LD0 off, AN0 blank)
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.mlp_expected_pkg.all;

entity board_top_tb is
end board_top_tb;

architecture behavior of board_top_tb is

  constant CLK_PERIOD : time    := 10 ns;
  constant DEBOUNCE   : integer := 20;     -- cycles (10 ms on the board)
  constant TIMEOUT    : integer := 3000;   -- cycles to wait for LD0

  signal clk  : std_logic := '0';
  signal btnU : std_logic := '0';
  signal btnC : std_logic := '0';
  signal sw   : std_logic_vector(3 downto 0) := (others => '0');
  signal led0 : std_logic;
  signal seg  : std_logic_vector(6 downto 0);
  signal dp   : std_logic;
  signal an   : std_logic_vector(3 downto 0);

  -- what the display shows, captured by the display monitor
  signal left_seg  : std_logic_vector(6 downto 0) := (others => '1');   -- AN3
  signal right_seg : std_logic_vector(6 downto 0) := (others => '1');   -- AN0
  signal right_on  : boolean := false;    -- AN0 was lit since the last clear
  signal clear_mon : boolean := false;    -- stimulus: forget what was seen

  -- start pulses made by a second btn_pulse on the same button
  signal pulse        : std_logic;
  signal pulse_count  : integer := 0;
  signal pulse_errors : integer := 0;
  signal disp_errors  : integer := 0;
  signal sim_end      : boolean := false;

  -- segments of each hex digit (bit 6 = g ... bit 0 = a, active low)
  type seg_table_t is array (0 to 15) of std_logic_vector(6 downto 0);
  constant SEGS : seg_table_t := (
    "1000000", "1111001", "0100100", "0110000", "0011001", "0010010", "0000010", "1111000",
    "0000000", "0010000", "0001000", "0000011", "1000110", "0100001", "0000110", "0001110");

begin

  uut : entity work.board_top
    generic map (
      DEBOUNCE     => DEBOUNCE,
      REFRESH_BITS => 3)
    port map (
      clk  => clk,
      btnU => btnU,
      btnC => btnC,
      sw   => sw,
      led0 => led0,
      seg  => seg,
      dp   => dp,
      an   => an);

  -- the same conditioning as inside board_top, so its pulses can be counted
  u_pulse : entity work.btn_pulse
    generic map (
      DEBOUNCE => DEBOUNCE)
    port map (
      clk   => clk,
      btn   => btnC,
      pulse => pulse);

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

  -- Count start pulses; each must last exactly one clock.
  pulse_monitor : process (clk)
    variable last : std_logic := '0';
  begin
    if rising_edge(clk) then
      if pulse = '1' then
        if last = '1' then
          report "start pulse longer than one clock" severity error;
          pulse_errors <= pulse_errors + 1;
        else
          pulse_count <= pulse_count + 1;
        end if;
      end if;
      last := pulse;
    end if;
  end process;

  -- Remember the last pattern shown on AN3 and AN0; only one digit may be lit.
  display_monitor : process (clk)
  begin
    if rising_edge(clk) then
      if clear_mon then
        right_on <= false;
      elsif an = "0111" then
        left_seg <= seg;
      elsif an = "1110" then
        right_seg <= seg;
        right_on  <= true;
      end if;
      if an = "1101" or an = "1011" or dp /= '1' then
        report "AN1, AN2 or the decimal point is on" severity error;
        disp_errors <= disp_errors + 1;
      end if;
    end if;
  end process;

  stimulus : process
    variable errors : integer := 0;

    -- Wait n clock cycles.
    procedure cycles(n : integer) is
    begin
      for i in 1 to n loop
        wait until falling_edge(clk);
      end loop;
    end procedure;

    -- Press BTNC with bounce on the press and on the release (bounces shorter than DEBOUNCE).
    procedure press is
    begin
      for i in 1 to 4 loop
        btnC <= '1';
        cycles(3);
        btnC <= '0';
        cycles(2);
      end loop;
      btnC <= '1';
      cycles(100);
      for i in 1 to 4 loop
        btnC <= '0';
        cycles(3);
        btnC <= '1';
        cycles(2);
      end loop;
      btnC <= '0';
      cycles(100);
    end procedure;

    -- Select image n, press BTNC, wait for LD0 and check the display.
    procedure classify(n : integer) is
      variable before : integer;
      variable waited : integer := 0;
    begin
      sw     <= std_logic_vector(to_unsigned(n, 4));
      before := pulse_count;
      cycles(5);
      press;
      if pulse_count /= before + 1 then
        report "img " & integer'image(n) & ": " & integer'image(pulse_count - before)
          & " start pulses for one press" severity error;
        errors := errors + 1;
      end if;
      while led0 /= '1' loop
        cycles(1);
        waited := waited + 1;
        if waited > TIMEOUT then
          report "img " & integer'image(n) & ": LD0 never lit" severity failure;
        end if;
      end loop;
      cycles(20);                        -- let the display show both digits
      if left_seg /= SEGS(n) then
        report "img " & integer'image(n) & ": AN3 does not show the image" severity error;
        errors := errors + 1;
      end if;
      if right_seg /= SEGS(RESULT_EXP(n)) then
        report "img " & integer'image(n) & ": AN0 does not show result "
          & integer'image(RESULT_EXP(n)) severity error;
        errors := errors + 1;
      end if;
      report "img " & integer'image(n) & ": LD0 on, display shows " & integer'image(n)
        & " and " & integer'image(RESULT_EXP(n));
    end procedure;

    -- After a reset: LD0 off and AN0 never lit.
    procedure check_blank(what : string) is
    begin
      clear_mon <= true;
      cycles(1);
      clear_mon <= false;
      cycles(40);
      if led0 /= '0' or right_on then
        report what & ": LD0 on or AN0 lit with no result" severity error;
        errors := errors + 1;
      end if;
    end procedure;

  begin
    -- BTNU with bounce, then released
    for i in 1 to 3 loop
      btnU <= '1';
      cycles(2);
      btnU <= '0';
      cycles(1);
    end loop;
    btnU <= '1';
    cycles(10);
    btnU <= '0';
    cycles(5);
    check_blank("after power-up reset");

    -- three images, no reset in between (img 10 shows as A on AN3)
    classify(3);
    classify(10);
    classify(7);

    -- BTNU: LD0 off and the result digit off again
    btnU <= '1';
    cycles(5);
    btnU <= '0';
    cycles(5);
    check_blank("after BTNU");

    errors := errors + pulse_errors + disp_errors;
    if errors = 0 then
      report "board_top_tb PASSED: one start per press, LD0 = done, display AN3 = img, AN0 = result";
    else
      report "board_top_tb FAILED: " & integer'image(errors) & " errors" severity failure;
    end if;
    sim_end <= true;
    wait;
  end process;

end behavior;
