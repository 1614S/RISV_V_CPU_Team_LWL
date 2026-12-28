"""使用 XSim 运行 DMEM 全地址测试及 8 个独立变异。"""
import argparse
import csv
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = HERE / 'out' / 'dmem'
RTL = ROOT / 'rtl' / 'dmem.v'
TOP = 'tb_dmem_full'

# 每个元组给出变异名称、原文、替换文本、预期命中次数。源文件变化时拒绝静默漏测。
FAULTS = [
    ('读口恒为零', '? mem[addr[9:2]]', "? 32'b0", 1),
    ('漏检对齐', "(addr[1:0] == 2'b00)", "1'b1", 1),
    ('漏检越界', "(addr[31:10] == 22'b0)", "1'b1", 1),
    ('忽略写使能', 'if (we &&', "if (1'b1 &&", 1),
    ('错误的字索引', 'addr[9:2]', 'addr[8:1]', 2),
    ('下降沿写入', 'posedge clk', 'negedge clk', 1),
    ('漏掉初始化', "mem[i] = 32'b0;", 'begin end', 1),
    ('忽略读使能', '(re &&', "(1'b1 &&", 1),
]


def executable(name):
    suffix = '.bat' if os.name == 'nt' else ''
    paths = [os.getenv('VIVADO_BIN'), os.getenv('XILINX_VIVADO') and
             str(Path(os.environ['XILINX_VIVADO']) / 'bin')]
    if shutil.which(name + suffix):
        paths.append(str(Path(shutil.which(name + suffix)).parent))
    for folder in paths:
        if folder and (Path(folder) / (name + suffix)).is_file():
            return str(Path(folder) / (name + suffix))
    raise RuntimeError('找不到 ' + name + '，请设置 VIVADO_BIN 为 Vivado 的 bin 文件夹。')


def simulate(tag, rtl=None):
    """独立工作目录避免仿真快照串用。编译错误、没跑完均不算检出。"""
    with tempfile.TemporaryDirectory(prefix='dm_' + tag + '_') as tmp:
        work = Path(tmp)
        if rtl is None:
            shutil.copyfile(RTL, work / 'dmem.v')
        else:
            (work / 'dmem.v').write_bytes(rtl.encode('utf-8'))
        shutil.copyfile(ROOT / 'sim' / (TOP + '.v'), work / (TOP + '.v'))
        files = ['dmem.v', TOP + '.v']
        commands = [['xvlog'] + files, ['xelab', TOP, '-s', 'snapshot', '-timescale', '1ns/1ps'],
                    ['xsim', 'snapshot', '-runall']]
        for cmd in commands:
            run = subprocess.run([executable(cmd[0])] + cmd[1:], cwd=work, timeout=240,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            log = run.stdout.decode('utf-8', 'replace').replace('\r','')
            if cmd[0] != 'xsim' and (run.returncode or 'ERROR:' in log):
                (OUT / (tag+'.error.txt')).write_text(log, encoding='utf-8')
                raise RuntimeError(tag + ' 编译失败\n' + log[-1100:])
        lines = [s for s in log.splitlines() if s.startswith(
            ('FULL ', 'COVERAGE ', 'MISMATCH ', 'RESULT:', 'Fatal:', 'ERROR:'))]
        (OUT / (tag+'.txt')).write_bytes(('\n'.join(lines)+'\n').encode('utf-8'))
        flags = re.findall(r'^RESULT: (PASS|FAIL)\s*$', log, re.M)
        if (flags == ['PASS'] and 'FULL checks=7188 errors=0' in lines
                and run.returncode == 0 and not re.search(
                r'^(?:MISMATCH |FAIL |Fatal:|FATAL:|ERROR:)', log, re.M)):
            return 'PASS', lines
        if (flags == ['FAIL'] and re.search(r'^MISMATCH ', log, re.M)
                and re.search(r'^FULL checks=7188 errors=[1-9]\d*', log, re.M)):
            return 'DETECTED', lines
        raise RuntimeError(tag + ' 未获得有效结论\n' + log[-1000:])


def mutate(item):
    i, (title, old, new, count) = item
    tag = 'M%d' % i
    source = RTL.read_text(encoding='utf-8-sig')
    if source.count(old) != count:
        raise RuntimeError(tag + ' 替换位置与本版 dmem.v 不符，请检查源文件')
    status, lines = simulate(tag, source.replace(old, new))
    first = next((s for s in lines if s.startswith('MISMATCH ')), '')
    verdict = 'DETECTED' if status == 'DETECTED' else 'SURVIVED'
    print(tag, verdict, first, flush=True)
    return tag, title, verdict, first


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['full', 'mutation'], default='mutation', nargs='?')
    parser.add_argument('--jobs', type=int, choices=[1, 2, 3, 4], default=2)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    if args.mode == 'mutation':
        (OUT / 'mutations.csv').unlink(missing_ok=True)
    status, lines = simulate('full')
    print(*lines, sep='\n', flush=True)
    if status != 'PASS':
        raise SystemExit('原始 dmem.v 未通过全地址测试，停止变异测试')
    if args.mode == 'full':
        return

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        rows = list(pool.map(mutate, enumerate(FAULTS, 1)))
    with (OUT/'mutations.csv').open('w',newline='',encoding='utf-8-sig') as f:
        csv.writer(f, lineterminator='\n').writerows([('编号','故障','结果','首次不匹配')] + rows)
    score = sum(r[2]=='DETECTED' for r in rows)
    print('MUTATIONS %d/%d' % (score,len(rows)), flush=True)
    if score != len(rows):
        raise SystemExit('存在未检出的故障，请查看 mutations.csv')


if __name__ == '__main__':
    main()
