// Baseline read-only cache, two ways and four 32-byte lines per way.
module cache_2way_baseline (
    input logic clk,
    input logic rst_n,

    // CPU-side read interface
    input  logic        req_valid,
    input  logic [31:0] req_addr,
    input  logic        req_size,       // 1 = word, 0 = byte
    output logic        req_ready,
    output logic        resp_valid,
    output logic        hit,
    output logic [31:0] rd_data,

    // Memory-side line-fill interface
    output logic        mem_req_valid,
    output logic [31:0] mem_req_addr,
    input  logic         mem_req_ready,
    input  logic         mem_resp_valid,
    input  logic [255:0] mem_resp_data
);

  // Cache storage: 2 ways x 4 sets
  logic        valid_arr [1:0][3:0];
  logic [24:0] tag_arr   [1:0][3:0];
  logic [255:0] data_arr  [1:0][3:0];
  logic        lru_arr   [3:0];

  // Address fields: tag [31:7], index [6:5], word offset [4:2], byte offset [1:0]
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

  // Select requested data from the filled cache line
  wire [31:0] fill_word = mem_resp_data_q[32*miss_word_off_q +: 32];
  wire [7:0]  fill_byte = fill_word[8*miss_byte_off_q +: 8];

  wire [31:0] fill_data =
                miss_size_q ? fill_word : {24'b0, fill_byte};

  // EDIT: Ignore early responses until memory accepts our request.
  wire take_response = mem_resp_valid &&
                       ((state == MISS_WAIT) ||
                        ((state == MISS_REQ) && mem_req_ready));

  // Cache write occurs during FILL
  wire fill_wr_en = (state == FILL);

  integer wi, si;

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
            resp_valid = 1'b1;                  // Hit response valid
            hit        = 1'b1;                  // Request was a hit
          end
          else begin
            state_n = MISS_REQ;                 // Start miss handling
          end

        end
      end

      MISS_REQ: begin
        mem_req_valid = 1'b1;                   // Request missing line

        mem_req_addr = {
            miss_tag_q,
            miss_index_q,
            5'b00000
        };                                       // 32-byte aligned address

        // EDIT: A response can arrive on the request handshake itself.
        if (mem_req_ready) begin
          if (mem_resp_valid)
            state_n = FILL;
          else
            state_n = MISS_WAIT;
        end
      end

      MISS_WAIT: begin                          // Wait till the mem sends the data

        if (mem_resp_valid)
          state_n = FILL;                       // Memory returned cache line
      end

      FILL: begin
        resp_valid = 1'b1;                      // Return data after miss
        hit        = 1'b0;                      // Original access was a miss
        rd_data    = fill_data;                 // Select requested word/byte
        state_n    = IDLE;                      // Return to idle
      end

      default: state_n = IDLE;                 // Recover to idle
    endcase
  end

  // State, miss context, response and metadata
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= IDLE;                             // FSM state reset

      mem_resp_data_q <= '0;                    // Memory response reset

      miss_index_q    <= '0;                    // Miss index reset
      miss_tag_q      <= '0;                    // Miss tag reset
      victim_way_q    <= 1'b0;                  // Victim way reset
      miss_word_off_q <= '0;                    // Word offset reset
      miss_byte_off_q <= '0;                    // Byte offset reset
      miss_size_q     <= 1'b0;                  // Request size reset

      for (wi = 0; wi < 2; wi = wi + 1)
        for (si = 0; si < 4; si = si + 1)
          valid_arr[wi][si] <= 1'b0;             // All entries invalid

      for (si = 0; si < 4; si = si + 1)
        lru_arr[si] <= 1'b0;                     // Way0 initially LRU
    end
    else begin
      state <= state_n;                          // Update FSM state

      if (take_response)
        mem_resp_data_q <= mem_resp_data;        // Capture memory response

      if (state == IDLE && req_valid && !lookup_hit) begin
        miss_index_q    <= req_index;            // Save miss set index
        miss_tag_q      <= req_tag;              // Save requested tag
        victim_way_q    <= lru_arr[req_index];  // Save LRU victim way
        miss_word_off_q <= req_word_off;         // Save word offset
        miss_byte_off_q <= req_byte_off;         // Save byte offset
        miss_size_q     <= req_size;             // Save byte/word request
      end

      if (fill_wr_en)
        valid_arr[victim_way_q][miss_index_q] <= 1'b1;  // Set valid bit

      if (state == IDLE && req_valid && lookup_hit)
        lru_arr[req_index] <= ~hit_way;           // Other way becomes LRU
      else if (fill_wr_en)
        lru_arr[miss_index_q] <= ~victim_way_q;   // Filled way becomes MRU
    end
  end

  // EDIT: Reset the validity flags separately and leave tag and data flops reset-free.
  always_ff @(posedge clk) begin
    if (fill_wr_en) begin
      tag_arr[victim_way_q][miss_index_q]  <= miss_tag_q;
      data_arr[victim_way_q][miss_index_q] <= mem_resp_data_q;
    end
  end
endmodule
