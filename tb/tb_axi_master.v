`timescale 1ns / 1ps
// Self-checking testbench for the AXI4-Lite master: a simple register-file
// slave captures the VDMA configuration writes, then serves the read-backs.

module tb_axi_master;

    reg clk = 0, resetn = 0, init = 0;
    always #5 clk = ~clk;

    wire [31:0] awaddr, wdata, araddr;
    wire [2:0]  awprot, arprot;
    wire [3:0]  wstrb;
    wire awvalid, wvalid, bready, arvalid, rready, busy;

    reg awready = 1, wready = 1, arready = 1;
    reg bvalid = 0, rvalid = 0;
    reg [31:0] rdata = 0;

    axi_lite_master dut (
        .init_transaction(init), .busy(busy), .M_AXI_ACLK(clk), .M_AXI_ARESETN(resetn),
        .M_AXI_AWADDR(awaddr), .M_AXI_AWPROT(awprot), .M_AXI_AWVALID(awvalid), .M_AXI_AWREADY(awready),
        .M_AXI_WDATA(wdata), .M_AXI_WSTRB(wstrb), .M_AXI_WVALID(wvalid), .M_AXI_WREADY(wready),
        .M_AXI_BRESP(2'b00), .M_AXI_BVALID(bvalid), .M_AXI_BREADY(bready),
        .M_AXI_ARADDR(araddr), .M_AXI_ARPROT(arprot), .M_AXI_ARVALID(arvalid), .M_AXI_ARREADY(arready),
        .M_AXI_RDATA(rdata), .M_AXI_RRESP(2'b00), .M_AXI_RVALID(rvalid), .M_AXI_RREADY(rready)
    );

    // Tiny slave: 256 x 32-bit register space
    reg [31:0] regs [0:255];
    integer writes = 0, reads = 0, errors = 0;

    always @(posedge clk) begin
        bvalid <= 0; rvalid <= 0;
        if (awvalid && awready && wvalid && wready) begin
            regs[awaddr[7:0]] <= wdata;
            bvalid <= 1;
            writes = writes + 1;
            $display("%0d ns  WRITE addr=0x%02h data=%0d", $time, awaddr[7:0], wdata);
        end
        if (arvalid && arready && !rvalid) begin
            rdata  <= regs[araddr[7:0]];
            rvalid <= 1;
            reads = reads + 1;
            $display("%0d ns  READ  addr=0x%02h data=%0d", $time, araddr[7:0], regs[araddr[7:0]]);
        end
    end

    initial begin
        repeat (5) @(negedge clk);
        resetn = 1;
        repeat (2) @(negedge clk);
        init = 1; @(negedge clk); init = 0;   // drive on falling edge to avoid races
        wait (busy);
        wait (!busy);
        repeat (3) @(posedge clk);

        if (regs[8'h30] !== 32'h3)  begin errors = errors + 1; $display("FAIL VDMACR"); end
        if (regs[8'hA4] !== 32'd640) begin errors = errors + 1; $display("FAIL MM2S_HSIZE"); end
        if (regs[8'hA0] !== 32'd480) begin errors = errors + 1; $display("FAIL MM2S_VSIZE"); end
        $display("----------------------------------------");
        $display("%0d writes, %0d reads, %0d errors", writes, reads, errors);
        if (errors == 0 && writes == 3 && reads == 3) $display("ALL TESTS PASSED");
        $finish;
    end

    initial begin #20000; $display("TIMEOUT"); $finish; end
endmodule
