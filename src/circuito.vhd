-------------------------------------------------------------------------------
-- circuito: the MLP circuit (top of the FSMD, PDF interface).
-- Structural only: control unit + datapath + course memories, no logic here.
-- Piece 1: layer 0. WMem1, layer 1 and result are added in piece 2.
-------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity circuito is
  port (
    clk    : in  std_logic;
    reset  : in  std_logic;                        -- synchronous, active high
    start  : in  std_logic;
    img    : in  std_logic_vector(3 downto 0);     -- image to classify, 0..15
    done   : out std_logic;
    result : out std_logic_vector(3 downto 0);     -- recognised digit
    -- for the testbench: each new h[m]
    hValid : out std_logic;
    hAddr  : out std_logic_vector(6 downto 0);
    hOut   : out std_logic_vector(20 downto 0)
    );
end circuito;

architecture structural of circuito is

  -- memory addresses (control -> memories)
  signal addr_im  : std_logic_vector(6 downto 0);
  signal addr_wm0 : std_logic_vector(9 downto 0);

  -- memory data (memories -> datapath)
  signal im_data  : std_logic_vector(447 downto 0);
  signal wm0_data : std_logic_vector(895 downto 0);

  -- datapath control (control -> datapath)
  signal ld_p, ld_t, ld_s, ld_acc, first, ld_h : std_logic;

begin

  -- Control unit: the FSM, counters and flag chain.
  u_control : entity work.control
    port map (
      clk      => clk,
      reset    => reset,
      start    => start,
      img      => img,
      addr_im  => addr_im,
      addr_wm0 => addr_wm0,
      ld_p     => ld_p,
      ld_t     => ld_t,
      ld_s     => ld_s,
      ld_acc   => ld_acc,
      first    => first,
      ld_h     => ld_h,
      hValid   => hValid,
      hAddr    => hAddr,
      done     => done);

  -- Datapath: products, adder tree, accumulator, ReLU, h register.
  u_datapath : entity work.datapath
    port map (
      clk      => clk,
      im_data  => im_data,
      wm0_data => wm0_data,
      ld_p     => ld_p,
      ld_t     => ld_t,
      ld_s     => ld_s,
      ld_acc   => ld_acc,
      first    => first,
      ld_h     => ld_h,
      hOut     => hOut);

  -- Course memories, as given (materials/).
  u_imem : entity work.IMem
    port map (
      clk  => clk,
      addr => addr_im,
      data => im_data);

  u_wmem0 : entity work.WMem0
    port map (
      clk  => clk,
      addr => addr_wm0,
      data => wm0_data);

  -- Layer 1 and argmax come in piece 2.
  result <= (others => '0');

end structural;