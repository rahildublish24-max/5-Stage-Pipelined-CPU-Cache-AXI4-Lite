`timescale 1ns / 1ps

module axi_lite_master
  #(
    parameter AXI_ADDR_WIDTH = 32,
    parameter AXI_DATA_WIDTH = 32
  )
  (
    input wire init_transaction,
    output wire busy,
    output reg read_data_valid, // High for one cycle when all reads are done

    input wire M_AXI_ACLK,
    input wire M_AXI_ARESETN,

    // Write Address Channel
    output reg [AXI_ADDR_WIDTH-1 : 0] M_AXI_AWADDR,
    output wire [2 : 0] M_AXI_AWPROT,
    output reg M_AXI_AWVALID,
    input  wire M_AXI_AWREADY,

    // Write Data Channel
    output reg [AXI_DATA_WIDTH-1 : 0] M_AXI_WDATA,
    output wire [AXI_DATA_WIDTH/8-1 : 0] M_AXI_WSTRB,
    output reg M_AXI_WVALID,
    input  wire M_AXI_WREADY,

    // Write Response Channel
    input  wire [1 : 0] M_AXI_BRESP,
    input  wire M_AXI_BVALID,
    output wire M_AXI_BREADY,

    // Read Address Channel
    output reg [AXI_ADDR_WIDTH-1 : 0] M_AXI_ARADDR,
    output wire [2 : 0] M_AXI_ARPROT,
    output reg M_AXI_ARVALID,
    input  wire M_AXI_ARREADY,

    // Read Data Channel
    input  wire [AXI_DATA_WIDTH-1 : 0] M_AXI_RDATA,
    input  wire [1 : 0] M_AXI_RRESP,
    input  wire M_AXI_RVALID,
    output wire M_AXI_RREADY
  );

    localparam HSIZE = 640;
    localparam VSIZE = 480;

    // FSM states
    localparam IDLE               = 3'd0,
               WR_REG_VDMACR      = 3'd1,
               WR_REG_MM2S_HSIZE  = 3'd2,
               WR_REG_MM2S_VSIZE  = 3'd3,
               RD_REG_VDMACR      = 3'd4,
               RD_REG_MM2S_HSIZE  = 3'd5,
               RD_REG_MM2S_VSIZE  = 3'd6;

    reg [2:0] current_state;
    reg aw_done, w_done, ar_done;

    // Storage for read-back values
    reg [AXI_DATA_WIDTH-1:0] reg_vdmacr_val;
    reg [AXI_DATA_WIDTH-1:0] reg_hsize_val;
    reg [AXI_DATA_WIDTH-1:0] reg_vsize_val;

    // Handshake helpers
    wire aw_hs = M_AXI_AWVALID & M_AXI_AWREADY;
    wire w_hs  = M_AXI_WVALID  & M_AXI_WREADY;
    wire ar_hs = M_AXI_ARVALID & M_AXI_ARREADY;
    wire b_hs  = M_AXI_BVALID  & M_AXI_BREADY;
    wire r_hs  = M_AXI_RVALID  & M_AXI_RREADY;

    // Edge detector for init
    reg init_ff;
    always @(posedge M_AXI_ACLK) init_ff <= init_transaction;
    wire start_trigger = (init_transaction && !init_ff);

    // --- State Machine ---
    always @(posedge M_AXI_ACLK) begin
        if (!M_AXI_ARESETN) begin
            current_state <= IDLE;
        end else begin
            case (current_state)
                IDLE:               if (start_trigger) current_state <= WR_REG_VDMACR;
                WR_REG_VDMACR:      if (b_hs) current_state <= WR_REG_MM2S_HSIZE;
                WR_REG_MM2S_HSIZE: if (b_hs) current_state <= WR_REG_MM2S_VSIZE;
                WR_REG_MM2S_VSIZE: if (b_hs) current_state <= RD_REG_VDMACR;
                RD_REG_VDMACR:      if (r_hs) current_state <= RD_REG_MM2S_HSIZE;
                RD_REG_MM2S_HSIZE: if (r_hs) current_state <= RD_REG_MM2S_VSIZE;
                RD_REG_MM2S_VSIZE: if (r_hs) current_state <= IDLE;
                default:           current_state <= IDLE;
            endcase
        end
    end

    // --- Data Capture Logic ---
    always @(posedge M_AXI_ACLK) begin
        if (!M_AXI_ARESETN) begin
            reg_vdmacr_val  <= 0;
            reg_hsize_val   <= 0;
            reg_vsize_val   <= 0;
            read_data_valid <= 0;
        end else begin
            read_data_valid <= (current_state == RD_REG_MM2S_VSIZE && r_hs);
            if (r_hs) begin
                case (current_state)
                    RD_REG_VDMACR:     reg_vdmacr_val <= M_AXI_RDATA;
                    RD_REG_MM2S_HSIZE: reg_hsize_val  <= M_AXI_RDATA;
                    RD_REG_MM2S_VSIZE: reg_vsize_val  <= M_AXI_RDATA;
                endcase
            end
        end
    end

    // --- Internal Phase Completion Logic ---
    always @(posedge M_AXI_ACLK) begin
        if (!M_AXI_ARESETN || b_hs || r_hs || current_state == IDLE) begin
            aw_done <= 0;
            w_done  <= 0;
            ar_done <= 0;
        end else begin
            if (aw_hs) aw_done <= 1;
            if (w_hs)  w_done  <= 1;
            if (ar_hs) ar_done <= 1;
        end
    end

    // --- Registered Output Logic ---
    always @(posedge M_AXI_ACLK) begin
        if (!M_AXI_ARESETN || b_hs || r_hs) begin
            M_AXI_AWVALID <= 0;
            M_AXI_WVALID  <= 0;
            M_AXI_ARVALID <= 0;
        end else begin
            case (current_state)
                WR_REG_VDMACR, WR_REG_MM2S_HSIZE, WR_REG_MM2S_VSIZE: begin
                    M_AXI_AWVALID <= !aw_done && !aw_hs;
                    M_AXI_WVALID  <= !w_done  && !w_hs;
                end
                RD_REG_VDMACR, RD_REG_MM2S_HSIZE, RD_REG_MM2S_VSIZE: begin
                    M_AXI_ARVALID <= !ar_done && !ar_hs;
                end
            endcase
        end
    end

    // Address and Data Muxing
    always @(*) begin
        M_AXI_AWADDR = 0; M_AXI_WDATA = 0; M_AXI_ARADDR = 0;
        case (current_state)
            WR_REG_VDMACR:      begin M_AXI_AWADDR = 32'h30; M_AXI_WDATA = 32'h03; end
            WR_REG_MM2S_HSIZE:  begin M_AXI_AWADDR = 32'hA4; M_AXI_WDATA = HSIZE;  end
            WR_REG_MM2S_VSIZE:  begin M_AXI_AWADDR = 32'hA0; M_AXI_WDATA = VSIZE;  end
            RD_REG_VDMACR:      begin M_AXI_ARADDR = 32'h30; end
            RD_REG_MM2S_HSIZE:  begin M_AXI_ARADDR = 32'hA4; end
            RD_REG_MM2S_VSIZE:  begin M_AXI_ARADDR = 32'hA0; end
        endcase
    end

    assign busy         = (current_state != IDLE);
    assign M_AXI_AWPROT = 3'b000;
    assign M_AXI_WSTRB  = 4'b1111;
    assign M_AXI_BREADY = 1'b1;
    assign M_AXI_ARPROT = 3'b000;
    assign M_AXI_RREADY = 1'b1;

endmodule