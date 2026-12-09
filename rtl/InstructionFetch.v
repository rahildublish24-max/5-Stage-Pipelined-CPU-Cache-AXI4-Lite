`timescale 1ns / 1ps

module InstructionFetch #(
    parameter WIDTH = 16,
    parameter DEPTH = 256
)(
    input wire clk,
    input wire reset,
    input wire en,
    input wire branch_taken,      // From EX stage
    input wire [WIDTH-1:0] br_target, // From EX stage
    output wire [WIDTH-1:0] instruction,
    output wire [WIDTH-1:0] pc_out
);

    reg [WIDTH-1:0] memory [0:DEPTH-1];
    reg [WIDTH-1:0] pc_reg;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            pc_reg <= 0;
        end else if (branch_taken) begin
            pc_reg <= br_target; // Jump!
        end else if (en) begin
            pc_reg <= pc_reg + 1; 
        end
    end

    // --- Program: Check Power of 2 ---
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) memory[i] = 16'h0000;
        
        // Setup (from RegisterFile): R0 = 0, R1 = N (e.g., 8), R2 = 1
        // Assembly mapping:
        // Addr 0: SUB R3, R1, R2   -> R3 = N - 1
        // Addr 1: AND R4, R1, R3   -> R4 = N & (N - 1)
        // Addr 2: BEQ R4, R0, +3   -> If R4 == 0 (Power of 2), jump to Addr 5
        // Addr 3: ADD R5, R0, R0   -> R5 = 0 (False state: Not a power of 2)
        // Addr 4: BEQ R0, R0, +2   -> Unconditional jump to end (Addr 6)
        // Addr 5: ADD R5, R0, R2   -> R5 = 1 (True state: Is a power of 2)
        // Addr 6: BEQ R0, R0, +0   -> Infinite loop (End of program)
        
        // Format: [15:12] Op | [11:9] rs1 | [8:6] rs2 | [5:3] rd | [2:0] unused
        memory[0] = 16'b0001_001_010_011_000; // SUB R3, R1, R2
        memory[1] = 16'b0010_001_011_100_000; // AND R4, R1, R3
        
        // Branch Format: [15:12] 0110 | [11:9] rs1 | [8:6] rs2 | [5:0] imm
        memory[2] = 16'b0110_100_000_000_011; // BEQ R4, R0, +3
        memory[3] = 16'b0000_000_000_101_000; // ADD R5, R0, R0 (False)
        memory[4] = 16'b0110_000_000_000_010; // BEQ R0, R0, +2 (Skip True block)
        memory[5] = 16'b0000_000_010_101_000; // ADD R5, R0, R2 (True, load 1)
        memory[6] = 16'b0110_000_000_000_000; // BEQ R0, R0, +0 (Halt/Loop)
    end

    assign instruction = memory[pc_reg];
    assign pc_out = pc_reg;

endmodule