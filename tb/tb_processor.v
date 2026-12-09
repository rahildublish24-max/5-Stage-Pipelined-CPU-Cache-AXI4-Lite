`timescale 1ns / 1ps

module ProcessorCache_tb();

    // Clock and Reset
    reg clk;
    reg reset;
    reg axi_init;

    // Monitoring Outputs
    wire [15:0] pc_out;
    wire [15:0] instruction;
    wire [7:0]  alu_result;

    // AXI Lite Signals
    wire [31:0] m_axi_awaddr, m_axi_wdata, m_axi_araddr;
    wire m_axi_awvalid, m_axi_awready, m_axi_wvalid, m_axi_wready, m_axi_bvalid, m_axi_bready;
    wire m_axi_arvalid, m_axi_arready, m_axi_rvalid, m_axi_rready;
    wire [1:0] m_axi_bresp, m_axi_rresp;
    wire [2:0] m_axi_awprot, m_axi_arprot;
    wire [3:0] m_axi_wstrb;

    // Instantiate Unit Under Test (UUT)
    ProcessorCache uut (
        .clk(clk),
        .reset(reset),
        .axi_init(axi_init),
        .pc_out(pc_out),
        .instruction(instruction),
        .alu_result(alu_result),
        .M_AXI_AWADDR(m_axi_awaddr),
        .M_AXI_AWPROT(m_axi_awprot),
        .M_AXI_AWVALID(m_axi_awvalid),
        .M_AXI_AWREADY(m_axi_awready),
        .M_AXI_WDATA(m_axi_wdata),
        .M_AXI_WSTRB(m_axi_wstrb),
        .M_AXI_WVALID(m_axi_wvalid),
        .M_AXI_WREADY(m_axi_wready),
        .M_AXI_BRESP(m_axi_bresp),
        .M_AXI_BVALID(m_axi_bvalid),
        .M_AXI_BREADY(m_axi_bready),
        .M_AXI_ARADDR(m_axi_araddr),
        .M_AXI_ARPROT(m_axi_arprot),
        .M_AXI_ARVALID(m_axi_arvalid),
        .M_AXI_ARREADY(m_axi_arready),
        .M_AXI_RDATA(32'h0),
        .M_AXI_RRESP(2'b00),
        .M_AXI_RVALID(1'b0),
        .M_AXI_RREADY(m_axi_rready)
    );

    // Dummy AXI Ready Signals
    assign m_axi_awready = 1'b1;
    assign m_axi_wready  = 1'b1;
    assign m_axi_arready = 1'b1;
    assign m_axi_bvalid  = 1'b1; 

    // Clock Generation
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        reset = 1;
        axi_init = 0;

        #100;
        reset = 0;
        
        #700;
        axi_init = 1;
        #10;
        axi_init = 0;

        #2000; // Increased time to allow for Cache Miss Fill cycles
        $display("Simulation Finished at %t", $time);
        $finish;
    end

    // --- NEW: Internal Monitoring ---
    wire internal_full_stall = uut.full_stall;
    wire internal_load_stall = uut.load_use_stall;

initial begin
        $display("---------------------------------------------------------------------------------------");
        $display("Time | PC | Instr | ALU Res | Stall | R1 | R2 | R3 | R4 | R5 | Cache[0] | MainMem[16]");
        $display("---------------------------------------------------------------------------------------");
        $monitor("%0t | %h | %h | %d | %b | %d | %d | %d | %d | %d | %d | %d", 
                 $time, 
                 pc_out, 
                 instruction, 
                 alu_result, 
                 internal_full_stall,
                 uut.rf.registers[1], // Source 1 (10)
                 uut.rf.registers[2], // Source 2 (42)
                 uut.rf.registers[3], // Sum Result (52)
                 uut.rf.registers[4], // Loaded from Cache (52)
                 uut.rf.registers[5], // Final Verification (62)
                                  uut.rf.registers[6], // Final Verification (62)
                 uut.cache_inst.main_mem.memory[16] // Will likely stay 0
        );
end
endmodule