# 5-Stage Pipelined CPU with 4-Way Set-Associative Cache & AXI4-Lite Master

A custom 8-bit RISC-style processor written in Verilog HDL, with a classic 5-stage pipeline, full data forwarding, hazard detection, a 4-way set-associative write-back cache with LRU replacement, and an AXI4-Lite master that configures a Xilinx AXI VDMA.

![Processor architecture](docs/architecture.png)

## Highlights

| | |
|---|---|
| **Pipeline** | IF → ID → EX → MEM → WB with registered inter-stage latches |
| **ISA** | Custom 16-bit fixed-width instructions, 7 opcodes, 8 × 8-bit registers (R0 hardwired to 0) |
| **Forwarding** | EX→EX and MEM→EX bypass: RAW hazards resolved with **zero stall cycles** |
| **Hazards** | **1-cycle** load-use stall · **2-cycle** flush on taken branches (resolved in EX) |
| **Cache** | 4-way set-associative, write-back, LRU replacement via per-way rank counters, 5-state controller FSM |
| **Bus** | AXI4-Lite master: 3 configuration writes + 3 read-backs to a Xilinx VDMA (640 × 480) |
| **Stall network** | `full_stall = cache_stall \| axi_busy` freezes the PC and every pipeline register |
| **Verification** | Self-checking testbenches: **32/32** program runs pass, AXI sequence passes with 0 errors |

## Instruction set

All instructions are 16 bits wide.

```
R-type:  [15:12] opcode | [11:9] rs1 | [8:6] rs2 | [5:3] rd | [2:0] unused
Branch:  [15:12] 0110   | [11:9] rs1 | [8:6] rs2 | [5:0] imm6 (signed)
```

| Opcode | Mnemonic | Operation |
|---|---|---|
| `0000` | ADD   | rd ← rs1 + rs2 |
| `0001` | SUB   | rd ← rs1 − rs2 |
| `0010` | AND   | rd ← rs1 & rs2 |
| `0011` | OR    | rd ← rs1 \| rs2 |
| `0100` | LOAD  | rd ← Mem[address] |
| `0101` | STORE | Mem[address] ← rs2 |
| `0110` | BEQ   | if rs1 == rs2: PC ← PC + imm6 |

## Hazard handling

**Data hazards (forwarding).** The forwarding unit compares the source registers of the instruction in EX with the destinations in EX/MEM and MEM/WB, and routes the result straight into the ALU without waiting for write-back. Writes to R0 are never forwarded.

```verilog
if (EX_MEM_reg_write && (EX_MEM_rd != 0) && (EX_MEM_rd == ID_EX_rs1))
    forwardA = 2'b10;   // just-computed ALU result
if (MEM_WB_reg_write && (MEM_WB_rd != 0) && (MEM_WB_rd == ID_EX_rs1))
    forwardA = 2'b01;   // value about to be written back
```

**Load-use hazards.** If the instruction after a LOAD reads the loaded register, the hazard unit freezes the PC and IF/ID for one cycle and injects a bubble into ID/EX. After that, the value is forwarded from MEM/WB.

**Control hazards.** BEQ resolves in EX. A taken branch flushes IF/ID and ID/EX, which costs 2 cycles.

## Cache

| Parameter | Value |
|---|---|
| Associativity | 4 ways |
| Sets | 2 (1 index bit) |
| Block size | 4 bytes (2 offset bits) |
| Tag | 5 bits |
| Write policy | Write-back with dirty bits |
| Replacement | LRU (2-bit rank per way; the victim is the way with rank 3) |
| Miss latency | Configurable through the `MISS_CYCLES` parameter |

Controller FSM: `IDLE → LOOK → (hit: IDLE) | (miss, dirty: WRITEB → FILL) | (miss, clean: FILL) → REPLAY → LOOK`. The `stall` output holds the whole pipeline until the miss is serviced.

## AXI4-Lite master

On a rising edge of `axi_init`, the master runs a 7-state FSM that configures a Xilinx AXI VDMA and then reads every register back:

| Step | Register | Address | Data |
|---|---|---|---|
| Write | VDMACR | `0x30` | `0x03` |
| Write | MM2S_HSIZE | `0xA4` | 640 |
| Write | MM2S_VSIZE | `0xA0` | 480 |
| Read  | VDMACR, MM2S_HSIZE, MM2S_VSIZE | `0x30`, `0xA4`, `0xA0` | — |

Separate `aw_done`/`w_done`/`ar_done` flags let the address and data channels complete in any order, as AXI allows.

## Demo program: power-of-two checker

The instruction memory is preloaded with a 7-instruction program that sets R5 = 1 if R1 is a power of two, using the identity `N & (N − 1) == 0`. It exercises forwarding (R3 is produced at address 0 and consumed at address 1), branch flushing and R0 hardwiring.

```
0: SUB R3, R1, R2     ; R3 = N - 1
1: AND R4, R1, R3     ; R4 = N & (N - 1)
2: BEQ R4, R0, +3     ; power of two? jump to 5
3: ADD R5, R0, R0     ; R5 = 0  (false)
4: BEQ R0, R0, +2     ; skip to end
5: ADD R5, R0, R2     ; R5 = 1  (true)
6: BEQ R0, R0, +0     ; halt
```

## Verification

Run everything with [Icarus Verilog](https://steveicarus.github.io/iverilog/):

```bash
./sim/run_all.sh
```

| Testbench | What it checks | Result |
|---|---|---|
| `tb/tb_power_of_two.v` | Runs the program for N = 1…32 and checks R5 against the expected answer | **32 / 32 pass** |
| `tb/tb_axi_master.v` | Register-file AXI slave captures the VDMA writes and serves the read-backs | **3 writes, 3 reads, 0 errors** |
| `tb/tb_processor.v` | Cycle-by-cycle trace of PC, instruction, ALU result, stall and R1–R5 | R5 = 1 for N = 8 |

Excerpt from `tb_processor.v`, showing EX→EX forwarding (ALU = 7 one cycle after SUB) and the halt loop after the taken branch:

```
Time   | PC   | Instr | ALU | Stall | R1 | R2 | R3 | R4 | R5
115 ns | 0002 | 6803  |   7 | 0     |  8 |  1 |  0 |  0 |  0
145 ns | 0005 | 00a8  |   0 | 0     |  8 |  1 |  7 |  0 |  0
195 ns | 0007 | 0000  |   0 | 0     |  8 |  1 |  7 |  0 |  1
```

All files also simulate in Vivado (add `rtl/` as design sources and `tb/` as simulation sources).

## FPGA top level

`fpga/Processor_Top.v` wraps the core for a board: it divides a 100 MHz clock down to 2 Hz so execution can be followed by eye, drives the ALU result onto 8 LEDs, and uses a Vivado VIO core to probe the PC, instruction and ALU result and to trigger the AXI sequence. (Generate a VIO IP named `vio_1` with 3 inputs of 16, 16 and 8 bits and one 1-bit output.)

## Repository layout

```
rtl/                 synthesizable design
  ProcessorCache.v     pipeline top level, hazard unit, pipeline registers
  InstructionFetch.v   PC, instruction memory and demo program
  RegisterFile.v       8 × 8-bit registers, R0 = 0
  ALU1.v               ADD/SUB/AND/OR with zero, carry, negative and overflow flags
  ForwardingUnit.v     EX→EX and MEM→EX bypass selection
  CacheMemory.v        4-way set-associative write-back cache with LRU
  DataMemory.v         256-byte backing memory
  axi_lite_master.v    AXI4-Lite master for VDMA configuration
tb/                  testbenches
fpga/                board top level (clock divider, LEDs, VIO)
sim/run_all.sh       runs every testbench
docs/                architecture diagram
```

## Possible extensions

- A branch predictor in IF to remove the 2-cycle taken-branch penalty
- Memory-mapped AXI access from the ISA, so software can drive arbitrary transactions
- Wider datapath through the existing `DATA_WIDTH` parameters
- Split instruction and data caches

## Authors

Rahil Dublish, Pranav Nadukuda and V. Vishal Karthik. Department of Electrical and Computer Engineering, Shiv Nadar University.

Originally developed as a course project; original repository: [vishal-karthik-haha/5-Stage-Pipelined-Processor-Cache-Memory-AXI](https://github.com/vishal-karthik-haha/5-Stage-Pipelined-Processor-Cache-Memory-AXI).
