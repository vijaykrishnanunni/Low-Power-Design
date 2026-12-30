`timescale 1ns/1ps
module cache_tb;
  reg clk = 0;
  reg rst_n = 1;
  reg req_valid, req_size, mem_req_ready, mem_resp_valid;
  reg [31:0] req_addr;
  reg [255:0] mem_resp_data;
  wire req_ready, resp_valid, hit, mem_req_valid;
  wire [31:0] rd_data, mem_req_addr;
  wire [67:0] actual = {req_ready, resp_valid, hit, rd_data, mem_req_valid, mem_req_addr};
  reg [67:0] expected;
  integer fd, n, count = 0;
`ifdef POWER
  wire cache_sleep = 0, cache_iso = 0, cache_save = 0, cache_restore = 0;
`endif
  `DUT dut (.*);
  initial begin
    fd = $fopen("build/trace.txt", "r");
    if (fd == 0) $fatal(1, "Missing stimulus");
    #1;
    while (!$feof(fd)) begin
      n = $fscanf(fd, "%h %h %h %h %h %h %h %h\n",
                   rst_n, req_valid, req_addr, req_size, mem_req_ready,
                   mem_resp_valid, mem_resp_data, expected);
      if (n != 8) $fatal(1, "Malformed vector %0d", count+1);
      count = count + 1;
      #4;
      if (actual !== expected)
        $fatal(1, "cycle %0d req_addr=%h got=%h expected=%h", count, req_addr, actual, expected);
`ifdef CHECK_OI
      if (dut.iso_req_addr !== ((req_valid && req_ready) ? req_addr : 32'b0) ||
          dut.iso_req_size !== (req_valid && req_ready && req_size))
        $fatal(1, "Lookup operand mismatch on cycle %0d",count);
`endif
      #1 clk = 1;
      #5 clk = 0;
    end
    $fclose(fd);
    if (count < 1000) $fatal(1, "Short test");
    $display("PASS %0d cycles, all 68 output bits checked per cycle",count);
    $finish;
  end
endmodule
