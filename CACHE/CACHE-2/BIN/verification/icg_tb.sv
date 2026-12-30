`timescale 1ns/1ps
module icg_tb;
  reg clk, rst_n=1, en=0;
  wire gclk;
  icg_latched dut(.*);
  initial begin
    clk=0;
    #1 rst_n=0; #1 clk=1; #1;
    if (gclk !== 0) $fatal(1, "Clock active in reset");
    rst_n=1; en=1; #1;
    if (gclk !== 0) $fatal(1, "Enable created late clock edge");
    clk=0; #4 clk=1; #1;
    if (gclk !== 1) $fatal(1, "No clock pulse");
    en=0; rst_n=0; #2;
    if (gclk !== 1) $fatal(1, "Reset truncated high pulse");
    clk=0; #2 clk=1; #2;
    if (gclk !== 0) $fatal(1, "Extra pulse after reset");
    $display("PASS low-phase clock gating and reset during high pulse");
    $finish;
  end
endmodule
