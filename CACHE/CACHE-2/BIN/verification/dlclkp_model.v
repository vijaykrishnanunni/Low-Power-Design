// The Liberty statetable holds M0 while CLK is high. Yosys omits this cell
// when producing functional models, so supply its zero-delay behavior here.
module sky130_fd_sc_hd__dlclkp_1(input CLK, input GATE, output GCLK);
  reg m0;
  always @(CLK or GATE)
    if (!CLK) m0 <= GATE;
  assign GCLK = CLK & m0;
endmodule
