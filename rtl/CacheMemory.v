`timescale 1ns / 1ps
module CacheMemory #(
    parameter DATA_WIDTH  = 8,
    parameter ADDR_WIDTH  = 8,
    parameter INDEX_BITS  = 1,
    parameter OFFSET_BITS = 2, 
    parameter MISS_CYCLES = 0
)(
    input  wire                   clk,
    input  wire                   reset,
    input  wire                   mem_read,
    input  wire                   mem_write,
    input  wire [ADDR_WIDTH-1:0]  address,
    input  wire [DATA_WIDTH-1:0]  write_data,
    output reg  [DATA_WIDTH-1:0]  read_data,
    output wire                   stall
);

    localparam WAYS        = 4;
    localparam BLOCK_BYTES = (1 << OFFSET_BITS);
    localparam TAG_BITS    = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS;
    localparam NUM_SETS    = (1 << INDEX_BITS);

    localparam S_IDLE   = 3'd0, S_LOOK   = 3'd1, S_WRITEB = 3'd2, S_FILL   = 3'd3, S_REPLAY = 3'd4;

    reg [2:0] state;
    reg [ADDR_WIDTH-1:0] req_addr;
    reg [DATA_WIDTH-1:0] req_wdata;
    reg                  req_write;

    wire [TAG_BITS-1:0]   addr_tag    = req_addr[ADDR_WIDTH-1 : OFFSET_BITS+INDEX_BITS];
    wire [INDEX_BITS-1:0]  addr_index  = req_addr[OFFSET_BITS+INDEX_BITS-1 : OFFSET_BITS];
    wire [OFFSET_BITS-1:0] addr_offset = req_addr[OFFSET_BITS-1 : 0];

    reg [TAG_BITS-1:0]   tag_array    [0:WAYS-1][0:NUM_SETS-1];
    reg [WAYS-1:0]       valid_array [0:NUM_SETS-1];
    reg [WAYS-1:0]       dirty_array [0:NUM_SETS-1];
    reg [DATA_WIDTH-1:0] data_array  [0:WAYS-1][0:NUM_SETS*BLOCK_BYTES-1];
    reg [1:0]            lru_array   [0:WAYS-1][0:NUM_SETS-1];

    reg hit;
    reg [1:0] hit_way, victim_way;
    integer i, s_idx, w_idx;

    always @(*) begin
        hit = 0; hit_way = 0; victim_way = 0;
        for (i = 0; i < WAYS; i = i + 1) begin
            if (valid_array[addr_index][i] && (tag_array[i][addr_index] == addr_tag)) begin
                hit = 1; hit_way = i[1:0];
            end
            if (lru_array[i][addr_index] == 2'd3) victim_way = i[1:0];
        end
    end

    reg mm_read_en, mm_write_en;
    reg [ADDR_WIDTH-1:0] mm_addr;
    reg [DATA_WIDTH-1:0] mm_wdata;
    wire [DATA_WIDTH-1:0] mm_rdata;

    DataMemory main_mem (
        .clk(clk), .mem_write(mm_write_en), .mem_read(mm_read_en),
        .address(mm_addr), .write_data(mm_wdata), .read_data(mm_rdata)
    );

    assign stall = (state != S_IDLE && !(state == S_LOOK && hit));

    reg [7:0] counter;
    reg [OFFSET_BITS:0] burst_ptr;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= S_IDLE; burst_ptr <= 0; counter <= 0;
            read_data <= 0; mm_read_en <= 0; mm_write_en <= 0;
            for (s_idx = 0; s_idx < NUM_SETS; s_idx = s_idx + 1) begin
                valid_array[s_idx] <= 0; dirty_array[s_idx] <= 0;
                for (w_idx = 0; w_idx < WAYS; w_idx = w_idx + 1) lru_array[w_idx][s_idx] <= w_idx[1:0];
            end
        end else begin
            mm_read_en <= 0; mm_write_en <= 0;
            case (state)
                S_IDLE: if (mem_read || mem_write) begin
                    req_addr <= address; 
                    req_wdata <= write_data; // Capture data to prevent bleeding
                    req_write <= mem_write;
                    burst_ptr <= 0;          // Reset burst_ptr early
                    state <= S_LOOK;
                end
                S_LOOK: if (hit) begin
                    if (req_write) begin
                        data_array[hit_way][addr_index * BLOCK_BYTES + addr_offset] <= req_wdata; // Use captured data
                        dirty_array[addr_index][hit_way] <= 1;
                    end else begin
                        read_data <= data_array[hit_way][addr_index * BLOCK_BYTES + addr_offset];
                    end
                    for (i = 0; i < WAYS; i = i + 1) begin
                        if (i[1:0] == hit_way) lru_array[i][addr_index] <= 2'd0;
                        else if (lru_array[i][addr_index] < lru_array[hit_way][addr_index])
                            lru_array[i][addr_index] <= lru_array[i][addr_index] + 1;
                    end
                    state <= S_IDLE;
                end else begin
                    burst_ptr <= 0; counter <= 0; // Ensure reset before miss states
                    state <= (valid_array[addr_index][victim_way] && dirty_array[addr_index][victim_way]) ? S_WRITEB : S_FILL;
                end
                
                S_WRITEB: begin
                    mm_addr <= {tag_array[victim_way][addr_index], addr_index, burst_ptr[OFFSET_BITS-1:0]};
                    mm_wdata <= data_array[victim_way][addr_index * BLOCK_BYTES + burst_ptr[OFFSET_BITS-1:0]];
                    mm_write_en <= 1;
                    if (counter < MISS_CYCLES) counter <= counter + 1;
                    else begin
                        counter <= 0;
                        if (burst_ptr == BLOCK_BYTES - 1) begin
                            burst_ptr <= 0;
                            state <= S_FILL; 
                        end else burst_ptr <= burst_ptr + 1;
                    end
                end

                S_FILL: begin
                    mm_addr <= {addr_tag, addr_index, burst_ptr[OFFSET_BITS-1:0]};
                    mm_read_en <= 1;
                    if (counter < MISS_CYCLES) counter <= counter + 1;
                    else begin
                        data_array[victim_way][addr_index * BLOCK_BYTES + burst_ptr[OFFSET_BITS-1:0]] <= mm_rdata;
                        counter <= 0;
                        if (burst_ptr == BLOCK_BYTES - 1) begin
                            tag_array[victim_way][addr_index] <= addr_tag;
                            valid_array[addr_index][victim_way] <= 1;
                            dirty_array[addr_index][victim_way] <= 0;
                            state <= S_REPLAY;
                        end else burst_ptr <= burst_ptr + 1;
                    end
                end
                S_REPLAY: state <= S_LOOK;
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule