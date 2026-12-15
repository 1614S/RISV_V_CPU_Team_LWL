# 27 key signals from interface spec 8.9 -- add before run so the wdb records data
# usage: xsim <snapshot> -tclbatch sim/waves_tb_cpu_mem_branch.tcl -wdb <out.wdb>
add_wave /tb_cpu_mem_branch/clk
add_wave /tb_cpu_mem_branch/rst
add_wave /tb_cpu_mem_branch/pc
add_wave /tb_cpu_mem_branch/instr
add_wave /tb_cpu_mem_branch/illegal
add_wave /tb_cpu_mem_branch/dut/pc_next
add_wave /tb_cpu_mem_branch/dut/reg_write
add_wave /tb_cpu_mem_branch/dut/rd_addr
add_wave /tb_cpu_mem_branch/dut/wb_sel
add_wave /tb_cpu_mem_branch/dut/wb_data
add_wave /tb_cpu_mem_branch/dut/rs1_addr
add_wave /tb_cpu_mem_branch/dut/rs1_data
add_wave /tb_cpu_mem_branch/dut/rs2_addr
add_wave /tb_cpu_mem_branch/dut/rs2_data
add_wave /tb_cpu_mem_branch/dut/imm
add_wave /tb_cpu_mem_branch/dut/alu_a
add_wave /tb_cpu_mem_branch/dut/alu_b
add_wave /tb_cpu_mem_branch/dut/alu_result
add_wave /tb_cpu_mem_branch/dut/alu_zero
add_wave /tb_cpu_mem_branch/dut/mem_read
add_wave /tb_cpu_mem_branch/dut/mem_write
add_wave /tb_cpu_mem_branch/dut/u_dmem/addr
add_wave /tb_cpu_mem_branch/dut/u_dmem/wdata
add_wave /tb_cpu_mem_branch/dut/u_dmem/rdata
add_wave /tb_cpu_mem_branch/dut/branch
add_wave /tb_cpu_mem_branch/dut/branch_ne
add_wave /tb_cpu_mem_branch/dut/jump
run all
quit
