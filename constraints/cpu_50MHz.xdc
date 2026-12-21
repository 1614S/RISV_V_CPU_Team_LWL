# CPU 综合时序约束（可选重型部分：综合报告）
# 目标：50 MHz，周期 20 ns，与 tb_cpu.v 的行为仿真时钟口径一致。
# 如果采用其他目标频率，只改 -period 即可。

create_clock -period 20.000 -name clk [get_ports clk]

# 顶层 pc/instr/illegal 在本次验证里是 TB 观测端口；若要做完整 I/O 时序报告，
# 可取消下面两行注释，把输入/输出外部延迟按 0 计入（之后再在报告中注明）。
# set_input_delay  -clock clk 0 [remove_from_collection [all_inputs] [get_ports clk]]
# set_output_delay -clock clk 0 [all_outputs]
