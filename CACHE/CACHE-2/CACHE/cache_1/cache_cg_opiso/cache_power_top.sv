// EDIT: Put the cache below an always-on parent. The four PMU inputs are real ports.
module cache_power_top (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req_valid,
    input  wire [31:0]  req_addr,
    input  wire         req_size,
    output wire         req_ready,
    output wire         resp_valid,
    output wire         hit,
    output wire [31:0]  rd_data,
    output wire         mem_req_valid,
    output wire [31:0]  mem_req_addr,
    input  wire         mem_req_ready,
    input  wire         mem_resp_valid,
    input  wire [255:0] mem_resp_data,
    input  wire         cache_sleep,
    input  wire         cache_iso,
    input  wire         cache_save,
    input  wire         cache_restore
);
  // EDIT: The PMU must first drain the outstanding miss. Block new transfers on both sides.
  wire run_cache = !(cache_sleep || cache_iso || cache_save || cache_restore);
  wire [67:0] core_bus;
  wire [67:0] safe_bus;

  cache_2way_clock_gated_oi u_cache (
      .clk(clk), .rst_n(rst_n),
      .req_valid(req_valid && run_cache), .req_addr(req_addr), .req_size(req_size),
      .req_ready(core_bus[67]), .resp_valid(core_bus[66]), .hit(core_bus[65]),
      .rd_data(core_bus[64:33]), .mem_req_valid(core_bus[32]),
      .mem_req_addr(core_bus[31:0]), .mem_req_ready(mem_req_ready),
      .mem_resp_valid(mem_resp_valid), .mem_resp_data(mem_resp_data)
  );

  // EDIT: Select exactly one implementation of the output isolation boundary.
`ifdef UPF_NATIVE
  // The UPF tool inserts the cells at the u_cache boundary.
  assign safe_bus = core_bus;
`elsif SKY130_ISO
  // Explicit mapping for the separate Yosys flow, which does not read UPF.
  // EDIT: Buffer the 68 isolation enables in groups of at most 17.
  wire [3:0] iso_en;
  wire [67:0] clamped;
  genvar i, bank;
  generate
    for (bank = 0; bank < 4; bank = bank + 1) begin : gen_iso_enable
      sky130_fd_sc_hd__buf_8 u_buf (.A(cache_iso), .X(iso_en[bank]));
    end
    for (i = 0; i < 68; i = i + 1) begin : gen_iso
      sky130_fd_sc_hd__lpflow_inputiso0p_1 u_iso (
          .A(core_bus[i]), .SLEEP(iso_en[i/17]), .X(clamped[i])
      );
      // EDIT: Drive the external 50 fF load from a dedicated output buffer.
      sky130_fd_sc_hd__buf_8 u_output (.A(clamped[i]), .X(safe_bus[i]));
    end
  endgenerate
`else
  // Functional clamp for ordinary RTL simulation. Power loss requires a separate model.
  assign safe_bus = cache_iso ? 68'b0 : core_bus;
`endif

  assign req_ready = safe_bus[67] && run_cache;
  assign {resp_valid, hit, rd_data, mem_req_valid, mem_req_addr} = safe_bus[66:0];
endmodule
