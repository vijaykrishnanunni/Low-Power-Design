// Enable-based clock gating with CPU operand isolation.
// EDIT: Distinct Verilog top. All EDIT notes below match the SV implementation.
module cache_2way_clock_gated_oi_v (
    input wire  clk,
    input wire  rst_n,

    // CPU-side read interface
    input wire         req_valid,
    input wire  [31:0] req_addr,
    input wire         req_size,       // 1 = word, 0 = byte
    output reg         req_ready,
    output reg         resp_valid,
    output reg         hit,
    output reg   [31:0] rd_data,

    // Memory-side line-fill interface
    output reg          mem_req_valid,
    output reg   [31:0] mem_req_addr,
    input wire          mem_req_ready,
    input wire          mem_resp_valid,
    input wire  [255:0] mem_resp_data
);

  // Cache storage: 2 ways x 4 sets
  reg          valid_arr [1:0][3:0];
  reg   [24:0] tag_arr   [1:0][3:0];
  reg   [255:0] data_arr [1:0][3:0];
  reg          lru_arr   [3:0];

  // FSM states
  localparam IDLE = 2'b00, MISS_REQ = 2'b01, MISS_WAIT = 2'b10, FILL = 2'b11;
  reg [1:0] state, state_n;

  // Latched miss information
  reg   [1:0]  miss_index_q;
  reg   [24:0] miss_tag_q;
  reg          victim_way_q;
  reg   [2:0]  miss_word_off_q;
  reg   [1:0]  miss_byte_off_q;
  reg          miss_size_q;

  // Registered memory response
  reg   [255:0] mem_resp_data_q;

  // EDIT: Also suppress the lookup operands throughout reset.
  // Lookup logic is active only when the cache is in IDLE
  // and a valid CPU request is present.
  wire lookup_en =
              rst_n && (state == IDLE) &&
              req_valid;

  // Isolate CPU operands when lookup is inactive.
  // Real operands pass when lookup_en = 1.
  // Constant zero is supplied when lookup_en = 0.
  (* keep *) wire [31:0] iso_req_addr;
  assign iso_req_addr =
              lookup_en ? req_addr : 32'b0;

  (* keep *) wire iso_req_size;
  assign iso_req_size =
              lookup_en ? req_size : 1'b0;

  // Address fields from isolated address
  wire [24:0] req_tag =
              iso_req_addr[31:7];

  wire [1:0] req_index =
              iso_req_addr[6:5];

  wire [2:0] req_word_off =
              iso_req_addr[4:2];

  wire [1:0] req_byte_off =
              iso_req_addr[1:0];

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
  assign result0 = iso_req_size ? word0 : {24'b0, byte0};
  (* keep *) wire [31:0] result1;
  assign result1 = iso_req_size ? word1 : {24'b0, byte1};
  wire [31:0] hit_data = ({32{way0_hit}} & result0) |
                         ({32{way1_hit}} & result1);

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

  // Clock-enable conditions

  // EDIT: Keep the state flops idle on hits and during memory stalls.
  wire fsm_clk_en = (state_n != state);

  // Miss context changes only when a miss is accepted.
  wire miss_ctx_clk_en =
              miss_accept_en;

  // Memory response register changes only when a valid
  // memory response is received.
  // EDIT: Capture exactly when the FSM enters FILL, including fast returns.
  wire mem_resp_clk_en = mem_resp_valid &&
                         ((state == MISS_WAIT) ||
                          ((state == MISS_REQ) && mem_req_ready));

  // Cache arrays change only during FILL.
  wire cache_array_clk_en =
              fill_wr_en;

  // LRU changes only on hit or fill.
  wire lru_clk_en =
              hit_en ||
              fill_wr_en;

  integer wi, si;
  // EDIT: Only the LRU process writes this loop counter.
  integer li;

  // Combinational FSM and output reg  
  always @* begin
    state_n       = state;
    req_ready     = 1'b0;
    resp_valid    = 1'b0;
    hit           = 1'b0;
    rd_data       = 0;
    mem_req_valid = 1'b0;
    mem_req_addr  = 0;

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

      default: begin
        state_n = IDLE;
      end
    endcase
  end

  // FSM state register
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= IDLE;
    end
    else if (fsm_clk_en) begin
      state <= state_n;
    end
  end

  // Miss-context registers
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      miss_index_q    <= 0;
      miss_tag_q      <= 0;
      victim_way_q    <= 1'b0;
      miss_word_off_q <= 0;
      miss_byte_off_q <= 0;
      miss_size_q     <= 1'b0;
    end
    else if (miss_ctx_clk_en) begin
      miss_index_q    <= req_index;
      miss_tag_q      <= req_tag;
      victim_way_q    <= lru_arr[req_index];
      miss_word_off_q <= req_word_off;
      miss_byte_off_q <= req_byte_off;
      miss_size_q     <= iso_req_size;
    end
  end

  // Registered memory response
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mem_resp_data_q <= 0;
    end
    else if (mem_resp_clk_en) begin
      mem_resp_data_q <= mem_resp_data;
    end
  end

  // Cache arrays
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (wi = 0; wi < 2; wi = wi + 1)
        for (si = 0; si < 4; si = si + 1)
          valid_arr[wi][si] <= 1'b0;
    end
    else if (cache_array_clk_en) begin
      valid_arr[victim_way_q][miss_index_q] <= 1'b1;
    end
  end

  // LRU
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (li = 0; li < 4; li = li + 1)
        lru_arr[li] <= 1'b0;
    end
    else if (lru_clk_en) begin
      if (hit_en)
        lru_arr[req_index] <= ~hit_way;
      else if (fill_wr_en)
        lru_arr[miss_index_q] <= ~victim_way_q;
    end
  end

  // EDIT: Reset the validity flags separately and leave tag and data flops reset-free.
  always @(posedge clk) begin
    if (cache_array_clk_en) begin
      tag_arr[victim_way_q][miss_index_q]  <= miss_tag_q;
      data_arr[victim_way_q][miss_index_q] <= mem_resp_data_q;
    end
  end
endmodule
