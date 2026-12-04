-------------------------------------------------------------------------------
-- circuito: the MLP circuit (top of the FSMD, PDF interface).
-- Structural only: control unit + datapath + course memories, no logic here.
-- Piece 1: layer 0. Piece 2: WMem1, layer 1, argmax, result.
-- oValid/oAddr/oOut: extra testbench ports for o (temporary, not in the PDF list).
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
    hOut   : out std_logic_vector(20 downto 0);
    -- for the testbench: o[0..9] during the argmax scan (temporary, not in the PDF list)
    oValid : out std_logic;
    oAddr  : out std_logic_vector(3 downto 0);
    oOut   : out std_logic_vector(30 downto 0)
    );
end circuito;

architecture structural of circuito is

  -- memory addresses (control -> memories)
  signal addr_im  : std_logic_vector(6 downto 0);
  signal addr_wm0 : std_logic_vector(9 downto 0);

  -- memory data (memories -> datapath)
  signal im_data  : std_logic_vector(447 downto 0);
  signal im_row   : std_logic_vector(447 downto 0);   -- IM data with the 32-bit halves put back
  signal wm0_data : std_logic_vector(895 downto 0);

  -- datapath control (control -> datapath)
  signal ld_p, ld_t, ld_s, ld_acc, first, ld_h : std_logic;
    -- layer 1 and argmax (control -> datapath)
  signal ld_q, ld_o, clr_o         : std_logic;
  signal amax_first, amax_step     : std_logic;
  signal amax_sel                  : std_logic_vector(3 downto 0);

  -- WM1: address = h index (control), data = 10 weights (WMem1 -> datapath)
  signal h_addr   : std_logic_vector(6 downto 0);
  signal wm1_data : std_logic_vector(79 downto 0);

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
      hAddr      => h_addr,
      done       => done,
      ld_q       => ld_q,
      ld_o       => ld_o,
      clr_o      => clr_o,
      amax_first => amax_first,
      amax_step  => amax_step,
      amax_sel   => amax_sel,
      oValid     => oValid,
      oAddr      => oAddr);

  -- Datapath: products, adder tree, accumulator, ReLU, h register.
  u_datapath : entity work.datapath
    port map (
      clk      => clk,
      im_data  => im_row,
      wm0_data => wm0_data,
      ld_p     => ld_p,
      ld_t     => ld_t,
      ld_s     => ld_s,
      ld_acc   => ld_acc,
      first    => first,
      ld_h     => ld_h,
      hOut       => hOut,
      wm1_data   => wm1_data,
      ld_q       => ld_q,
      ld_o       => ld_o,
      clr_o      => clr_o,
      amax_first => amax_first,
      amax_step  => amax_step,
      amax_sel   => amax_sel,
      oOut       => oOut,
      result     => result);

  -- Course memories, as given (materials/).
  u_imem : entity work.IMem
    port map (
      clk  => clk,
      addr => addr_im,
      data => im_data);

  -- IMem fix: for 64-bit words, BRAM_SINGLE_MACRO outputs the two 32-bit halves of each
  -- bank swapped (stored bits 31..0 come out on 63..32 and vice versa). Swap them back,
  -- so pixel p is again in im_row(4p+3 downto 4p). Wiring only, no logic.
  im_fix : for j in 0 to 6 generate
    im_row(64*j + 31 downto 64*j)      <= im_data(64*j + 63 downto 64*j + 32);
    im_row(64*j + 63 downto 64*j + 32) <= im_data(64*j + 31 downto 64*j);
  end generate;
  u_wmem0 : entity work.WMem0
    port map (
      clk  => clk,
      addr => addr_wm0,
      data => wm0_data);

  -- WM1: row m = the 10 weights w1[0..9][m]. Address = the h counter, so row m is at the
  -- output when h[m] comes out (hValid). Each 8-bit output goes to its slice of wm1_data.
  u_wmem1 : entity work.WMem1
    port map (
      clk   => clk,
      addr  => h_addr,
      data0 => wm1_data( 7 downto  0),
      data1 => wm1_data(15 downto  8),
      data2 => wm1_data(23 downto 16),
      data3 => wm1_data(31 downto 24),
      data4 => wm1_data(39 downto 32),
      data5 => wm1_data(47 downto 40),
      data6 => wm1_data(55 downto 48),
      data7 => wm1_data(63 downto 56),
      data8 => wm1_data(71 downto 64),
      data9 => wm1_data(79 downto 72));

  -- hAddr: the same h index, also sent out for the testbench.
  hAddr <= h_addr;

end structural;