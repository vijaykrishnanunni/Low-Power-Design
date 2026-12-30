`timescale 1ns/1ps
module power_tb;
  reg clk=0, rst_n=1, req_valid=0, req_size=1;
  reg mem_req_ready=0, mem_resp_valid=0;
  reg cache_iso=0, cache_save=0, cache_restore=0, cache_sleep=0;
  reg [31:0] req_addr=32'hbc;
  reg [255:0] mem_resp_data={8{32'hac93527e}};
  wire req_ready, resp_valid, hit, mem_req_valid;
  wire [31:0] rd_data, mem_req_addr;
  wire [67:0] bus={req_ready,resp_valid,hit,rd_data,mem_req_valid,mem_req_addr};

  cache_power_top dut(.*);

  task automatic tick;
    begin
      #4;
      if (cache_iso && bus !== 68'b0) $fatal(1,"Isolation failed, bus %h",bus);
      #1 clk=1;
      #5 clk=0;
    end
  endtask

  task automatic check_hit;
    begin
      req_valid=1;
      #2;
      if ({req_ready,resp_valid,hit,rd_data} !== {3'b111,32'hac93527e})
        $fatal(1,"Expected a hit after the retained-state sequence");
      tick();
      req_valid=0;
    end
  endtask

  initial begin
    #1 rst_n=0; tick(); rst_n=1;
    req_valid=1; tick();
    req_valid=0; mem_req_ready=1; mem_resp_valid=1;
    #1;
    if ({mem_req_valid,mem_req_addr} !== {1'b1,32'ha0}) $fatal(1,"Wrong fetch");
    tick();
    mem_req_ready=0; mem_resp_valid=0;
    #1;
    if ({resp_valid,hit,rd_data} !== {2'b10,32'hac93527e}) $fatal(1,"Wrong fill");
    tick(); check_hit();

    // PMU sequencer test with the supply still present in zero-delay simulation.
    cache_iso=1; tick();
    cache_save=1; tick(); cache_save=0;
    cache_sleep=1; req_valid=1; req_addr=32'h1110;
`ifndef FLAT
    // Drive every child output unknown to test clamp polarity and location.
    force dut.core_bus = {68{1'bx}};
    tick();
    force dut.core_bus = {68{1'b1}};
    tick();
    release dut.core_bus;
`endif
    repeat(3) tick();
    cache_sleep=0; tick(); cache_restore=1; tick(); cache_restore=0; tick();
    req_addr=32'hbc; cache_iso=0; check_hit();

    // External switch mode discards all lines. Reset is released under isolation.
    cache_iso=1; tick(); cache_sleep=1; tick(); rst_n=0; tick();
    cache_sleep=0; tick(); rst_n=1; tick(); cache_iso=0; req_valid=1;
    #1;
    if ({req_ready,resp_valid,hit} !== 3'b100) $fatal(1,"Old line survived reset");
    tick(); req_valid=0;
    #1;
    if ({mem_req_valid,mem_req_addr} !== {1'b1,32'ha0}) $fatal(1,"Expected refetch");
    $display("PASS PMU sequencing, isolation, blocked requests, retained-state protocol and cold wake");
    $finish;
  end
endmodule
