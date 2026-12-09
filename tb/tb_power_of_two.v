`timescale 1ns / 1ps
// Self-checking testbench: runs the embedded power-of-two program for
// N = 1..32 and compares R5 against the expected answer.
// R5 = 1 if N is a power of two, 0 otherwise.

module tb_power_of_two;

    reg clk = 0, reset = 1, axi_init = 0;
    always #5 clk = ~clk;

    wire [15:0] pc_out, instruction;
    wire [7:0]  alu_result;

    ProcessorCache uut (
        .clk(clk), .reset(reset), .axi_init(axi_init),
        .pc_out(pc_out), .instruction(instruction), .alu_result(alu_result),
        .M_AXI_AWADDR(), .M_AXI_AWPROT(), .M_AXI_AWVALID(), .M_AXI_AWREADY(1'b1),
        .M_AXI_WDATA(),  .M_AXI_WSTRB(),  .M_AXI_WVALID(),  .M_AXI_WREADY(1'b1),
        .M_AXI_BRESP(2'b00), .M_AXI_BVALID(1'b1), .M_AXI_BREADY(),
        .M_AXI_ARADDR(), .M_AXI_ARPROT(), .M_AXI_ARVALID(), .M_AXI_ARREADY(1'b1),
        .M_AXI_RDATA(32'h0), .M_AXI_RRESP(2'b00), .M_AXI_RVALID(1'b1), .M_AXI_RREADY()
    );

    integer n, k, pass = 0, fail = 0;
    reg expected;

    task run_case(input [7:0] N);
        begin
            reset = 1;
            @(negedge clk);
            // Load operands while the pipeline is held in reset
            for (k = 3; k < 8; k = k + 1) uut.rf.registers[k] = 8'd0;
            uut.rf.registers[1] = N;
            uut.rf.registers[2] = 8'd1;
            repeat (2) @(negedge clk);
            reset = 0;
            repeat (30) @(negedge clk);   // program settles into its halt loop

            expected = (N != 0) && ((N & (N - 1)) == 0);
            if (uut.rf.registers[5] === {7'd0, expected}) begin
                pass = pass + 1;
                $display("PASS  N=%0d  R5=%0d", N, uut.rf.registers[5]);
            end else begin
                fail = fail + 1;
                $display("FAIL  N=%0d  R5=%0d  expected=%0d", N, uut.rf.registers[5], expected);
            end
        end
    endtask

    initial begin
        for (n = 1; n <= 32; n = n + 1) run_case(n[7:0]);
        $display("----------------------------------------");
        $display("%0d passed, %0d failed", pass, fail);
        if (fail == 0) $display("ALL TESTS PASSED");
        $finish;
    end

endmodule
