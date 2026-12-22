# MMIO unit TB key signals
# usage: xsim <snapshot> -tclbatch sim/waves_tb_mmio.tcl -wdb <out.wdb>
add_wave /tb_mmio/clk
add_wave /tb_mmio/rst
add_wave /tb_mmio/we
add_wave /tb_mmio/addr
add_wave /tb_mmio/wdata
add_wave /tb_mmio/out
run all
quit
