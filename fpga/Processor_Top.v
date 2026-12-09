`timescale 1ns / 1ps

module Processor_Top (
    input wire clk,          // Physical Fast Clock (e.g., 100MHz)
    input wire reset_n,      // Physical Reset (Active Low)
    output wire [7:0] leds   // ALU Result on physical LEDs
);

    // --- Internal Wires ---
    wire reset = !reset_n;
    wire [15:0] pc_out;
    wire [15:0] instruction;
    wire [7:0]  alu_result;
    wire axi_init;
    
    // AXI Tie-offs
    wire [31:0] m_axi_awaddr, m_axi_wdata, m_axi_araddr;
    wire [2:0]  m_axi_awprot, m_axi_arprot;
    wire [3:0]  m_axi_wstrb;
    wire        m_axi_awvalid, m_axi_wvalid, m_axi_bready, m_axi_arvalid, m_axi_rready;

    // --- Clock Divider Logic (100MHz to 2Hz) ---
    reg [26:0] clk_count;
    reg slow_clk;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            clk_count <= 27'd0;
            slow_clk   <= 1'b0;
        end else begin
            // 100,000,000 / (2 * 2Hz) = 25,000,000 cycles for a half-period
            if (clk_count >= 27'd24_999_999) begin 
                clk_count <= 27'd0;
                slow_clk   <= ~slow_clk; // Toggles every 0.25s
            end else begin
                clk_count <= clk_count + 1;
            end
        end
    end

    // --- Processor Instantiation ---
    ProcessorCache cpu_core (
        .clk(slow_clk),      // Use the 2Hz clock here
        .reset(reset),
        .axi_init(axi_init), 

        .pc_out(pc_out),
        .instruction(instruction),
        .alu_result(alu_result),

        // AXI Master Inputs (Tied up)
        .M_AXI_AWREADY(1'b1), 
        .M_AXI_WREADY(1'b1),
        .M_AXI_BRESP(2'b00),
        .M_AXI_BVALID(1'b1),
        .M_AXI_ARREADY(1'b1),
        .M_AXI_RDATA(32'h0),
        .M_AXI_RRESP(2'b00),
        .M_AXI_RVALID(1'b1),

        // AXI Master Outputs (Disconnected)
        .M_AXI_AWADDR(m_axi_awaddr),
        .M_AXI_AWPROT(m_axi_awprot),
        .M_AXI_AWVALID(m_axi_awvalid),
        .M_AXI_WDATA(m_axi_wdata),
        .M_AXI_WSTRB(m_axi_wstrb),
        .M_AXI_WVALID(m_axi_wvalid),
        .M_AXI_BREADY(m_axi_bready),
        .M_AXI_ARADDR(m_axi_araddr),
        .M_AXI_ARPROT(m_axi_arprot),
        .M_AXI_ARVALID(m_axi_arvalid),
        .M_AXI_RREADY(m_axi_rready)
    );

    // Drive physical LEDs
    assign leds = alu_result;

    // --- VIO Core Instantiation ---
    // IMPORTANT: VIO must use the FAST clock to maintain JTAG communication
    vio_1 your_vio (
        .clk(clk),               // Physical Fast Clock
        .probe_in0(pc_out),      // [15:0]
        .probe_in1(instruction), // [15:0]
        .probe_in2(alu_result),  // [7:0]
        .probe_out0(axi_init)    // [0:0]
    );

endmodule