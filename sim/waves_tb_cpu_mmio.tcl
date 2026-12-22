# MMIO CPU-level directed TB key signals
# usage: xsim <snapshot> -tclbatch sim/waves_tb_cpu_mmio.tcl -wdb <out.wdb>
add_wave /tb_cpu_mmio/clk
add_wave /tb_cpu_mmio/rst
add_wave /tb_cpu_mmio/pc
add_wave /tb_cpu_mmio/instr
add_wave /tb_cpu_mmio/illegal
add_wave /tb_cpu_mmio/mmio_out
add_wave /tb_cpu_mmio/dut/mem_write
add_wave /tb_cpu_mmio/dut/mem_read
add_wave /tb_cpu_mmio/dut/alu_result
add_wave /tb_cpu_mmio/dut/u_dmem/addr
add_wave /tb_cpu_mmio/dut/u_dmem/wdata
add_wave /tb_cpu_mmio/dut/u_dmem/rdata
add_wave /tb_cpu_mmio/dut/u_mmio/we
add_wave /tb_cpu_mmio/dut/u_mmio/addr
add_wave /tb_cpu_mmio/dut/u_mmio/wdata
run all
quit
