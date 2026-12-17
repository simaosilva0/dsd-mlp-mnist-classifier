## Clock-only constraint for the post-implementation timing simulation of circuito.
## Used ONLY in the constraint set "timing_sim", with circuito as the top.
## Not a board file: no pins (Vivado places them), never used for a bitstream.
## The board build (board_top) uses board/basys3.xdc in constraint set constrs_1.
create_clock -period 10.000 -name clk -waveform {0.000 5.000} [get_ports clk]
