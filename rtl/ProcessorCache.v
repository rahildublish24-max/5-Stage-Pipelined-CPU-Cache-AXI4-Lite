`timescale 1ns / 1ps

// --- Hazard Unit ---
module HazardUnit (
    input        ID_EX_mem_read,
    input  [2:0] ID_EX_rd,
    input  [2:0] IF_ID_rs1,
    input  [2:0] IF_ID_rs2,
    input        cache_stall,
    input        axi_stall,
    input        branch_taken_ex,
    output       load_use_stall,
    output       full_stall,
    output       flush
);
    assign load_use_stall = ID_EX_mem_read && ((ID_EX_rd == IF_ID_rs1) || (ID_EX_rd == IF_ID_rs2));
    assign full_stall = cache_stall | axi_stall;
    assign flush = branch_taken_ex; 
endmodule

// --- Main Processor Module ---
module ProcessorCache (
    input  wire        clk,
    input  wire        reset,
    input  wire        axi_init,
    output wire [15:0] pc_out,
    output wire [15:0] instruction,
    output wire [7:0]  alu_result,

    // AXI4-Lite Interface
    output wire [31:0] M_AXI_AWADDR, output wire [2:0]  M_AXI_AWPROT,
    output wire        M_AXI_AWVALID, input  wire        M_AXI_AWREADY,
    output wire [31:0] M_AXI_WDATA,  output wire [3:0]  M_AXI_WSTRB,
    output wire        M_AXI_WVALID, input  wire        M_AXI_WREADY,
    input  wire [1:0]  M_AXI_BRESP,  input  wire        M_AXI_BVALID,
    output wire        M_AXI_BREADY, output wire [31:0] M_AXI_ARADDR,
    output wire [2:0]  M_AXI_ARPROT, output wire        M_AXI_ARVALID,
    input  wire        M_AXI_ARREADY,input  wire [31:0] M_AXI_RDATA,
    input  wire [1:0]  M_AXI_RRESP,  input  wire        M_AXI_RVALID,
    output wire        M_AXI_RREADY
);

    // --- Wire Declarations ---
    wire axi_busy, cache_stall, load_use_stall, full_stall, flush;
    wire branch_taken_ex;
    wire [15:0] branch_target_ex;
    
    wire pc_en      = !(full_stall | load_use_stall);
    wire if_id_en   = !(full_stall | load_use_stall);
    wire ex_mem_en  = !full_stall;
    wire mem_wb_en  = !full_stall;

    // --- Hazard Unit ---
    HazardUnit hazard_unit (
        .ID_EX_mem_read(ID_EX_mem_read), .ID_EX_rd(ID_EX_rd),
        .IF_ID_rs1(IF_ID_instr[11:9]), .IF_ID_rs2(IF_ID_instr[8:6]),
        .cache_stall(cache_stall), .axi_stall(axi_busy),
        .branch_taken_ex(branch_taken_ex), .load_use_stall(load_use_stall),
        .full_stall(full_stall), .flush(flush)
    );

    // --- IF Stage ---
    wire [15:0] instr_IF, pc_IF;
    InstructionFetch if_stage (
        .clk(clk), .reset(reset), .en(pc_en),
        .branch_taken(branch_taken_ex), .br_target(branch_target_ex),
        .instruction(instr_IF), .pc_out(pc_IF)
    );
    assign pc_out = pc_IF;
    assign instruction = instr_IF;

    reg [15:0] IF_ID_instr, IF_ID_pc;
    always @(posedge clk or posedge reset) begin
        if (reset || flush) begin
            IF_ID_instr <= 16'h0; IF_ID_pc <= 16'h0;
        end else if (if_id_en) begin
            IF_ID_instr <= instr_IF; IF_ID_pc <= pc_IF;
        end
    end

    // --- ID Stage ---
    wire [3:0] opcode = IF_ID_instr[15:12];
    reg [2:0] alu_control;
    reg reg_write, mem_read_dec, mem_write_dec, is_branch_dec;
    wire [15:0] imm_ext = {{10{IF_ID_instr[5]}}, IF_ID_instr[5:0]};

    always @(*) begin
        reg_write = 1'b0; mem_read_dec = 1'b0; mem_write_dec = 1'b0; 
        is_branch_dec = 1'b0; alu_control = 3'b000;
        case (opcode)
            4'b0000: begin reg_write = 1'b1; alu_control = 3'b000; end // ADD
            4'b0001: begin reg_write = 1'b1; alu_control = 3'b001; end // SUB
            4'b0010: begin reg_write = 1'b1; alu_control = 3'b010; end // AND
            4'b0011: begin reg_write = 1'b1; alu_control = 3'b011; end // OR
            4'b0100: begin reg_write = 1'b1; mem_read_dec = 1'b1; alu_control = 3'b000; end // LOAD (Needs ADD)
            4'b0101: begin mem_write_dec = 1'b1; alu_control = 3'b000; end // STORE (Needs ADD)
            4'b0110: begin alu_control = 3'b001; is_branch_dec = 1'b1; end // BEQ
        endcase
    end

    wire [7:0] read_data1, read_data2;
    wire MEM_WB_reg_write;
    wire [2:0] MEM_WB_rd;
    wire [7:0] write_back_data;

    RegisterFile rf (
        .clk(clk), .write_enable(MEM_WB_reg_write),
        .read_reg1(IF_ID_instr[11:9]), .read_reg2(IF_ID_instr[8:6]),
        .write_reg(MEM_WB_rd), .write_data(write_back_data),
        .read_data1(read_data1), .read_data2(read_data2)
    );

    reg [7:0] ID_EX_A, ID_EX_B;
    reg [2:0] ID_EX_rs1, ID_EX_rs2, ID_EX_rd, ID_EX_alu_control;
    reg [15:0] ID_EX_pc, ID_EX_imm;
    reg ID_EX_reg_write, ID_EX_mem_read, ID_EX_mem_write, ID_EX_is_branch;

    always @(posedge clk or posedge reset) begin
        if (reset || load_use_stall || flush) begin
            ID_EX_reg_write <= 0; ID_EX_mem_read <= 0; ID_EX_mem_write <= 0;
            ID_EX_is_branch <= 0; ID_EX_rd <= 0;
        end else if (!full_stall) begin
            ID_EX_A <= read_data1; ID_EX_B <= read_data2;
            ID_EX_rs1 <= IF_ID_instr[11:9]; ID_EX_rs2 <= IF_ID_instr[8:6];
            
            // CORRECTED RD Selection: Only set RD if instruction actually writes to regfile
            if (opcode == 4'b0100)      ID_EX_rd <= IF_ID_instr[8:6]; // LOAD destination
            else if (reg_write)         ID_EX_rd <= IF_ID_instr[5:3]; // R-Type destination
            else                        ID_EX_rd <= 3'b000;           // STORE/BRANCH/HALT
            
            ID_EX_alu_control <= alu_control;
            ID_EX_reg_write <= reg_write;
            ID_EX_mem_read <= mem_read_dec;
            ID_EX_mem_write <= mem_write_dec;
            ID_EX_is_branch <= is_branch_dec;
            ID_EX_pc <= IF_ID_pc;
            ID_EX_imm <= imm_ext;
        end
    end

    // --- EX Stage ---
    wire [1:0] forwardA, forwardB;
    wire [7:0] EX_MEM_alu;
    wire EX_MEM_reg_write;
    wire [2:0] EX_MEM_rd;

    ForwardingUnit fwd (
        .EX_MEM_reg_write(EX_MEM_reg_write), .MEM_WB_reg_write(MEM_WB_reg_write),
        .EX_MEM_rd(EX_MEM_rd), .MEM_WB_rd(MEM_WB_rd),
        .ID_EX_rs1(ID_EX_rs1), .ID_EX_rs2(ID_EX_rs2),
        .forwardA(forwardA), .forwardB(forwardB)
    );

    wire [7:0] fwd_A = (forwardA == 2'b10) ? EX_MEM_alu : (forwardA == 2'b01) ? write_back_data : ID_EX_A;
    wire [7:0] fwd_B = (forwardB == 2'b10) ? EX_MEM_alu : (forwardB == 2'b01) ? write_back_data : ID_EX_B;
    
    // Address uses Immediate; Store Data uses fwd_B
    wire [7:0] alu_operand_b = (ID_EX_mem_read || ID_EX_mem_write) ? ID_EX_imm[7:0] : fwd_B;

    wire [7:0] alu_out;
    wire alu_zero;

    ALU1 alu_inst (
        .A(fwd_A), .B(alu_operand_b), .alu_op(ID_EX_alu_control), 
        .result(alu_out), .zero(alu_zero),
        .carry(), .negative(), .overflow()
    );

    assign branch_taken_ex = ID_EX_is_branch && (alu_out == 8'h0);
    assign branch_target_ex = ID_EX_pc + ID_EX_imm;
    assign alu_result = alu_out;

    reg [7:0] EX_MEM_alu_reg, EX_MEM_store_data_reg;
    reg [2:0] EX_MEM_rd_reg;
    reg EX_MEM_reg_write_reg, EX_MEM_mem_read_reg, EX_MEM_mem_write_reg;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            EX_MEM_alu_reg <= 0; EX_MEM_reg_write_reg <= 0;
            EX_MEM_mem_read_reg <= 0; EX_MEM_mem_write_reg <= 0;
            EX_MEM_store_data_reg <= 0;
        end else if (ex_mem_en) begin
            EX_MEM_alu_reg <= alu_out;
            EX_MEM_rd_reg  <= ID_EX_rd;
            EX_MEM_reg_write_reg <= ID_EX_reg_write;
            EX_MEM_mem_read_reg  <= ID_EX_mem_read;
            EX_MEM_mem_write_reg <= ID_EX_mem_write;
            EX_MEM_store_data_reg <= fwd_B; // The data from RS2 to be stored
        end
    end

    assign EX_MEM_alu = EX_MEM_alu_reg;
    assign EX_MEM_rd = EX_MEM_rd_reg;
    assign EX_MEM_reg_write = EX_MEM_reg_write_reg;

    // --- MEM Stage ---
    wire [7:0] cache_read_data;
    CacheMemory #(.DATA_WIDTH(8), .ADDR_WIDTH(8)) cache_inst (
        .clk(clk), .reset(reset), .mem_read(EX_MEM_mem_read_reg),
        .mem_write(EX_MEM_mem_write_reg), .address(EX_MEM_alu_reg),
        .write_data(EX_MEM_store_data_reg), .read_data(cache_read_data),
        .stall(cache_stall)
    );

    axi_lite_master vdma_config_unit (
        .init_transaction(axi_init), .busy(axi_busy), .M_AXI_ACLK(clk), .M_AXI_ARESETN(~reset),
        .M_AXI_AWADDR(M_AXI_AWADDR), .M_AXI_AWPROT(M_AXI_AWPROT), .M_AXI_AWVALID(M_AXI_AWVALID),
        .M_AXI_AWREADY(M_AXI_AWREADY), .M_AXI_WDATA(M_AXI_WDATA), .M_AXI_WSTRB(M_AXI_WSTRB),
        .M_AXI_WVALID(M_AXI_WVALID), .M_AXI_WREADY(M_AXI_WREADY), .M_AXI_BRESP(M_AXI_BRESP),
        .M_AXI_BVALID(M_AXI_BVALID), .M_AXI_BREADY(M_AXI_BREADY), .M_AXI_ARADDR(M_AXI_ARADDR),
        .M_AXI_ARPROT(M_AXI_ARPROT), .M_AXI_ARVALID(M_AXI_ARVALID), .M_AXI_ARREADY(M_AXI_ARREADY),
        .M_AXI_RDATA(M_AXI_RDATA), .M_AXI_RRESP(M_AXI_RRESP), .M_AXI_RVALID(M_AXI_RVALID), .M_AXI_RREADY(M_AXI_RREADY)
    );

    // --- WB Stage ---
    reg [7:0] MEM_WB_alu_reg, MEM_WB_cache_data_reg;
    reg [2:0] MEM_WB_rd_reg;
    reg MEM_WB_reg_write_reg, MEM_WB_is_load_reg;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            MEM_WB_reg_write_reg <= 0; MEM_WB_is_load_reg <= 0;
        end else if (mem_wb_en) begin
            MEM_WB_alu_reg <= EX_MEM_alu;
            MEM_WB_cache_data_reg <= cache_read_data;
            MEM_WB_rd_reg <= EX_MEM_rd;
            MEM_WB_reg_write_reg <= EX_MEM_reg_write;
            MEM_WB_is_load_reg <= EX_MEM_mem_read_reg;
        end
    end

    assign write_back_data = MEM_WB_is_load_reg ? MEM_WB_cache_data_reg : MEM_WB_alu_reg;
    assign MEM_WB_rd = MEM_WB_rd_reg;
    assign MEM_WB_reg_write = MEM_WB_reg_write_reg;

endmodule