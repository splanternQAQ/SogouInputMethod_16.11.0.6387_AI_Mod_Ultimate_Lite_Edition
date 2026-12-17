# -*- coding: utf-8 -*-
"""restore_inputs.py — 从已发布的单文件安装器里还原构建输入。

单文件安装器的结构（build_single_exe.py 写入的格式）：
    [SogouSetup.exe 外壳][zip 载荷][int64 载荷长度 LE][8B 标记 'SGPKGAI1']
载荷 zip 里 = 主 zip 的全部条目（但不含 SogouSetup.exe 本身）+ Optional.zip

还原出三样东西（默认写回 成品\\，也可用参数指定别的目录）：
    SogouSetup.exe   ← 外壳（安装向导本体，可直接拿去重新拼包）
    <主 zip>         ← 载荷去掉 Optional.zip、再补回 SogouSetup.exe
    Optional.zip     ← 载荷里的那个条目

为什么需要它：成品目录为了推仓库只保留"用户真正会用的两个 exe"，
主 zip / Optional.zip / SogouSetup.exe 都不入库；要重新打包时先跑本脚本还原，
再跑 rebuild_pkg.py / build_single_exe.py。

用法：
    python 源码与构建脚本\\restore_inputs.py            # 还原到 成品\\
    python 源码与构建脚本\\restore_inputs.py D:\\tmp     # 还原到指定目录
"""
import io, os, sys, struct, zipfile, hashlib
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, '..'))
ZNAME = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.zip'
ENAME = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.exe'
MARKER = b'SGPKGAI1'

src = os.path.join(OUT_DIR, ENAME)
dst_dir = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else OUT_DIR
if not os.path.exists(src):
    print('ERROR: 找不到单文件安装器 %s' % src)
    sys.exit(1)
if not os.path.isdir(dst_dir):
    os.makedirs(dst_dir)

data = open(src, 'rb').read()
if data[-8:] != MARKER:
    print('ERROR: 这个 exe 尾部没有 SGPKGAI1 标记，不是本工具打包的安装器')
    sys.exit(1)
plen = struct.unpack('<q', data[-16:-8])[0]
base = data[:len(data) - 16 - plen]
payload = data[len(data) - 16 - plen: len(data) - 16]
assert base[:2] == b'MZ', '外壳不是有效 exe'

z = zipfile.ZipFile(io.BytesIO(payload))
assert z.testzip() is None
entries = [(i.filename, z.read(i.filename)) for i in z.infolist() if not i.filename.endswith('/')]
z.close()

opt = [(n, d) for n, d in entries if n == 'Optional.zip']
main = [(n, d) for n, d in entries if n != 'Optional.zip']
if not opt:
    print('ERROR: 载荷里没有 Optional.zip')
    sys.exit(1)
main.append(('SogouSetup.exe', base))
main.sort(key=lambda x: x[0])

# 1) 外壳
p_exe = os.path.join(dst_dir, 'SogouSetup.exe')
with open(p_exe, 'wb') as f:
    f.write(base)
# 2) 主 zip
p_zip = os.path.join(dst_dir, ZNAME)
with zipfile.ZipFile(p_zip, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as zo:
    for n, d in main:
        zo.writestr(n, d)
# 3) Optional.zip（按原字节写出，避免二次压缩）
p_opt = os.path.join(dst_dir, 'Optional.zip')
with open(p_opt, 'wb') as f:
    f.write(opt[0][1])

def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()

zv = zipfile.ZipFile(p_zip)
print('还原完成 -> %s' % dst_dir)
print('  SogouSetup.exe  %8.1f KB' % (os.path.getsize(p_exe) / 1024))
print('  主 zip          %8.1f MB | %d 项 | testzip %s'
      % (os.path.getsize(p_zip) / 1048576, len(zv.namelist()), 'OK' if zv.testzip() is None else 'BAD'))
print('  Optional.zip    %8.1f MB' % (os.path.getsize(p_opt) / 1048576))
zv.close()
print('  主 zip SHA256   %s' % sha256(p_zip))
print('提示：zip 是重新压缩的，所以 SHA256 与删掉前那份不同，但每个条目的内容一致；'
      '要校验就比对条目名 + 逐条 SHA256。')
