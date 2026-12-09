#!/usr/bin/env bash
# Runs all testbenches with Icarus Verilog (iverilog >= 11).
# Usage: ./sim/run_all.sh   (from the repository root)
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/build

echo "== Power-of-two program, N = 1..32 (self-checking) =="
iverilog -g2012 -o sim/build/tb_power_of_two rtl/*.v tb/tb_power_of_two.v
vvp -n sim/build/tb_power_of_two | tail -3

echo
echo "== AXI4-Lite master: VDMA configuration (self-checking) =="
iverilog -g2012 -o sim/build/tb_axi_master rtl/axi_lite_master.v tb/tb_axi_master.v
vvp -n sim/build/tb_axi_master | tail -9

echo
echo "== Full processor trace (original testbench) =="
iverilog -g2012 -o sim/build/tb_processor rtl/*.v tb/tb_processor.v
vvp -n sim/build/tb_processor | head -16
