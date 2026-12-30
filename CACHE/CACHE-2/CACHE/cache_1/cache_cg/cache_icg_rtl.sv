// EDIT: Only update the enable while CLK is low, even when reset asserts.
// This prevents reset from shortening an active clock pulse.
module icg_latched (
    input  logic clk,
    input  logic en,
    input  logic rst_n,
    output wire  gclk
);
`ifdef SKY130_ICG
  // EDIT: Use the characterized cell for SKY130 technology mapping.
  sky130_fd_sc_hd__dlclkp_1 u_gate (.CLK(clk), .GATE(en && rst_n), .GCLK(gclk));
`else
  logic en_latched;
  always_latch begin
    if (!clk)
      en_latched = en && rst_n;
  end
  assign gclk = clk && en_latched;
`endif
endmodule

// EDIT: Give the five-gate implementation a distinct top for joint simulation.
module cache_2way_clock_gated_icg (
    input logic clk,
    input logic rst_n,

    // CPU-side read interface
    input logic        req_valid,
    input logic [31:0] req_addr,
    input logic        req_size,
    output logic       req_ready,
    output logic       resp_valid,
    output logic       hit,
    output logic [31:0] rd_data,

    // Memory-side line-fill interface
    output logic        mem_req_valid,
    output logic [31:0] mem_req_addr,
    input logic         mem_req_ready,
    input logic         mem_resp_valid,
    input logic [255:0] mem_resp_data
);

  // Cache storage: 2 ways x 4 sets
  logic        valid_arr [1:0][3:0];
  logic [24:0] tag_arr   [1:0][3:0];
  logic [255:0] data_arr [1:0][3:0];
  logic        lru_arr   [3:0];

  // Address fields
  wire [24:0] req_tag      = req_addr[31:7];
  wire [1:0]  req_index    = req_addr[6:5];
  wire [2:0]  req_word_off = req_addr[4:2];
  wire [1:0]  req_byte_off = req_addr[1:0];

  // EDIT: Preserve the two match signals for the final 32-bit selection.
  (* keep *) wire way0_hit;
  assign way0_hit = valid_arr[0][req_index] &&
                  (tag_arr[0][req_index] == req_tag);

  (* keep *) wire way1_hit;
  assign way1_hit = valid_arr[1][req_index] &&
                  (tag_arr[1][req_index] == req_tag);

  wire lookup_hit = way0_hit | way1_hit;
  wire hit_way    = way1_hit;

  // EDIT: Prepare both results in parallel with tag comparison.
  wire [255:0] line0 = data_arr[0][req_index];
  wire [255:0] line1 = data_arr[1][req_index];
  wire [31:0] word0 = line0[32*req_word_off +: 32];
  wire [31:0] word1 = line1[32*req_word_off +: 32];
  wire [7:0] byte0 = word0[8*req_byte_off +: 8];
  wire [7:0] byte1 = word1[8*req_byte_off +: 8];
  (* keep *) wire [31:0] result0;
  assign result0 = req_size ? word0 : {24'b0, byte0};
  (* keep *) wire [31:0] result1;
  assign result1 = req_size ? word1 : {24'b0, byte1};
  wire [31:0] hit_data = ({32{way0_hit}} & result0) |
                         ({32{way1_hit}} & result1);

  // FSM states
  typedef enum logic [1:0] {
      IDLE,
      MISS_REQ,
      MISS_WAIT,
      FILL
  } state_t;

  state_t state, state_n;

  // Latched miss information
  logic [1:0]  miss_index_q;
  logic [24:0] miss_tag_q;
  logic        victim_way_q;
  logic [2:0]  miss_word_off_q;
  logic [1:0]  miss_byte_off_q;
  logic        miss_size_q;

  // Registered memory response
  logic [255:0] mem_resp_data_q;

  // Select requested data from filled cache line
  wire [31:0] fill_word =
              mem_resp_data_q[32*miss_word_off_q +: 32];

  wire [7:0] fill_byte =
              fill_word[8*miss_byte_off_q +: 8];

  wire [31:0] fill_data =
              miss_size_q ? fill_word :
                            {24'b0, fill_byte};

  // Existing control conditions
  wire fill_wr_en =
              (state == FILL);

  wire miss_accept_en =
              rst_n && (state == IDLE) &&
              req_valid &&
              !lookup_hit;

  wire hit_en =
              rst_n && (state == IDLE) &&
              req_valid &&
              lookup_hit;

  // Clock-gating enables

  // EDIT: Keep the state flops idle on hits and during memory stalls.
  wire fsm_clk_en = (state_n != state);

  // Miss-context registers clock enable
  wire miss_ctx_clk_en =
              miss_accept_en;

  // Memory-response register clock enable
  // EDIT: Capture exactly when the FSM enters FILL, including fast returns.
  wire mem_resp_clk_en = mem_resp_valid &&
                         ((state == MISS_WAIT) ||
                          ((state == MISS_REQ) && mem_req_ready));

  // Cache-array clock enable
  wire cache_array_clk_en =
              fill_wr_en;

  // LRU clock enable
  wire lru_clk_en =
              hit_en ||
              fill_wr_en;

  // Gated clocks
  logic fsm_clk;
  logic miss_ctx_clk;
  logic mem_resp_clk;
  logic cache_array_clk;
  logic lru_clk;

  icg_latched u_icg_fsm (
      .clk   (clk),
      .en    (fsm_clk_en),
      .rst_n (rst_n),
      .gclk  (fsm_clk)
  );

  icg_latched u_icg_miss_ctx (
      .clk   (clk),
      .en    (miss_ctx_clk_en),
      .rst_n (rst_n),
      .gclk  (miss_ctx_clk)
  );

  icg_latched u_icg_mem_resp (
      .clk   (clk),
      .en    (mem_resp_clk_en),
      .rst_n (rst_n),
      .gclk  (mem_resp_clk)
  );

  icg_latched u_icg_cache_array (
      .clk   (clk),
      .en    (cache_array_clk_en),
      .rst_n (rst_n),
      .gclk  (cache_array_clk)
  );

  icg_latched u_icg_lru (
      .clk   (clk),
      .en    (lru_clk_en),
      .rst_n (rst_n),
      .gclk  (lru_clk)
  );

  integer wi, si;
  // EDIT: Only the LRU process writes this loop counter.
  integer li;

  // Combinational FSM and output logic
  always_comb begin
    state_n       = state;
    req_ready     = 1'b0;
    resp_valid    = 1'b0;
    hit           = 1'b0;
    rd_data       = '0;
    mem_req_valid = 1'b0;
    mem_req_addr  = '0;

    case (state)

      IDLE: begin
        // EDIT: An asserted reset must never acknowledge a CPU transfer.
        req_ready = rst_n;
        if (rst_n && req_valid) begin
          rd_data = hit_data;
          if (lookup_hit) begin
            resp_valid = 1'b1;
            hit        = 1'b1;
          end
          else begin
            state_n = MISS_REQ;
          end

        end
      end

      MISS_REQ: begin
        mem_req_valid = 1'b1;

        mem_req_addr = {
            miss_tag_q,
            miss_index_q,
            5'b00000
        };

        // EDIT: A response can arrive on the request handshake itself.
        if (mem_req_ready) begin
          if (mem_resp_valid)
            state_n = FILL;
          else
            state_n = MISS_WAIT;
        end
      end

      MISS_WAIT: begin
        if (mem_resp_valid)
          state_n = FILL;
      end

      FILL: begin
        resp_valid = 1'b1;
        hit        = 1'b0;
        rd_data    = fill_data;
        state_n    = IDLE;
      end

      default: state_n = IDLE;
    endcase
  end

  // FSM state register
  always_ff @(posedge fsm_clk or negedge rst_n) begin
    if (!rst_n)
      state <= IDLE;
    else
      state <= state_n;
  end

  // Miss-context registers
  always_ff @(posedge miss_ctx_clk or negedge rst_n) begin
    if (!rst_n) begin
      miss_index_q    <= '0;
      miss_tag_q      <= '0;
      victim_way_q    <= 1'b0;
      miss_word_off_q <= '0;
      miss_byte_off_q <= '0;
      miss_size_q     <= 1'b0;
    end
    else begin
      miss_index_q    <= req_index;
      miss_tag_q      <= req_tag;
      victim_way_q    <= lru_arr[req_index];
      miss_word_off_q <= req_word_off;
      miss_byte_off_q <= req_byte_off;
      miss_size_q     <= req_size;
    end
  end

  // Memory-response register
  always_ff @(posedge mem_resp_clk or negedge rst_n) begin
    if (!rst_n)
      mem_resp_data_q <= '0;
    else
      mem_resp_data_q <= mem_resp_data;
  end

  // Cache arrays
  always_ff @(posedge cache_array_clk or negedge rst_n) begin
    if (!rst_n) begin
      for (wi = 0; wi < 2; wi = wi + 1)
        for (si = 0; si < 4; si = si + 1)
          valid_arr[wi][si] <= 1'b0;
    end
    else begin
      valid_arr[victim_way_q][miss_index_q] <= 1'b1;
    end
  end

  // LRU register
  always_ff @(posedge lru_clk or negedge rst_n) begin
    if (!rst_n) begin
      for (li = 0; li < 4; li = li + 1)
        lru_arr[li] <= 1'b0;
    end
    else begin
      if (hit_en)
        lru_arr[req_index] <= ~hit_way;
      else if (fill_wr_en)
        lru_arr[miss_index_q] <= ~victim_way_q;
    end
  end

  // EDIT: Reset the validity flags separately and leave tag and data flops reset-free.
  always_ff @(posedge cache_array_clk) begin
    tag_arr[victim_way_q][miss_index_q]  <= miss_tag_q;
    data_arr[victim_way_q][miss_index_q] <= mem_resp_data_q;
  end
endmodule
