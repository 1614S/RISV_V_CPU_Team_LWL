# 27 key signals from interface spec 8.9 -- add before run so the wdb records data
# usage: xsim <snapshot> -tclbatch sim/waves_tb_cpu.tcl -wdb <out.wdb>
add_wave /tb_cpu/clk
add_wave /tb_cpu/rst
add_wave /tb_cpu/pc
add_wave /tb_cpu/instr
add_wave /tb_cpu/illegal
add_wave /tb_cpu/dut/pc_next
add_wave /tb_cpu/dut/reg_write
add_wave /tb_cpu/dut/rd_addr
add_wave /tb_cpu/dut/wb_sel
add_wave /tb_cpu/dut/wb_data
add_wave /tb_cpu/dut/rs1_addr
add_wave /tb_cpu/dut/rs1_data
add_wave /tb_cpu/dut/rs2_addr
add_wave /tb_cpu/dut/rs2_data
add_wave /tb_cpu/dut/imm
add_wave /tb_cpu/dut/alu_a
add_wave /tb_cpu/dut/alu_b
add_wave /tb_cpu/dut/alu_result
add_wave /tb_cpu/dut/alu_zero
add_wave /tb_cpu/dut/mem_read
add_wave /tb_cpu/dut/mem_write
add_wave /tb_cpu/dut/u_dmem/addr
add_wave /tb_cpu/dut/u_dmem/wdata
add_wave /tb_cpu/dut/u_dmem/rdata
add_wave /tb_cpu/dut/branch
add_wave /tb_cpu/dut/branch_ne
add_wave /tb_cpu/dut/jump
run all
quit
