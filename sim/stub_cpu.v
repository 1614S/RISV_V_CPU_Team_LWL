`timescale 1ns/1ps
`default_nettype none

// ===========================================================================
//  stub_cpu.v -- COMPILE-ONLY STUB for tb_cpu.v, NOT part of the CPU design.
//
//  Purpose: before #5 delivers rtl/cpu.v, #7 can still syntax-check the TB
//  (tasks, includes, format strings, clock/reset sequence):
//
//      xvlog -d TB_NO_INTERNAL sim/tb_cpu.v sim/stub_cpu.v
//      xelab -debug typical tb_cpu -s tb_cpu_stub
//      xsim tb_cpu_stub -runall          # RESULT: FAIL is expected
//
//  This proves only that the TB compiles and runs; it does NOT check the
//  dut.u_* hierarchy names and does NOT test any CPU behaviour.
//
//  When #5's skeleton arrives, compile the real thing WITHOUT TB_NO_INTERNAL:
//      xvlog rtl/*.v sim/tb_cpu.v
//
//  Do NOT put this file in rtl/, do NOT submit it, and never compile it
//  together with the real rtl/*.v (duplicate module cpu).
// ===========================================================================

module cpu (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc,
    output wire [31:0] instr,
    output wire        illegal
);

  assign pc      = 32'h0000_0000;
  assign instr   = 32'h0000_0000;
  assign illegal = 1'b0;

endmodule

`default_nettype wire
