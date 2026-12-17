# -*- coding: utf-8 -*-
"""build_zip.py — 【历史脚本，仅供参考】一次性构建：staging 文件入包、Optional.zip 加 SkinBox、
按砍单重打主 zip (level 9) + 7z 变体，输出体积与 SHA256。

它依赖的 staging 源目录（sogou16_package）已按清理要求删除，现在请改用 rebuild_pkg.py
（以现有成品 zip 为唯一基做幂等重建）。下面三个路径原先写死的是作者本机路径，
已改成环境变量/占位，避免把个人目录带进仓库。"""
import io, sys, os, shutil, zipfile, hashlib, glob
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

PKG  = os.environ.get('SOGOUAI_PKG_DIR', r'C:\sogou16_package')   # 原 staging 源目录（已删除）
ROOT = os.path.dirname(PKG)                       # 项目根（zip 输出地）
STG  = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'pkg_stage')
V2   = os.environ.get('SOGOUAI_PHRASE_TXT',
                      os.path.join(os.path.expanduser('~'), 'Documents', '符号颜文字短语包_v2.txt'))
SKB  = r'C:\Program Files (x86)\SogouInput\Components\SkinBox'
ZNAME = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.zip'
ZIP  = os.path.join(ROOT, ZNAME)
Z7   = os.path.join(ROOT, ZNAME[:-4] + '.7z')

# 砍单（相对包根）
CUT = {
    'ProgramFiles/16.11.0.6387/sgim_gd_bigram.bin',
    'ProgramFiles/16.11.0.6387/sgim_gd_umodel.bin',
    'ProgramFiles/16.11.0.6387/UserExportDll.dll',
    'ProgramFiles/16.11.0.6387/UserExportDll64.dll',
    'ProgramFiles/16.11.0.6387/SGMiniBrowserHelperHost.dll',
    'ProgramFiles/16.11.0.6387/SGWebRender.exe',
}
CUT_DIR_PREFIX = 'ProgramFiles/Components/AppBox/'

def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()

print('=== 1. staging -> package ===')
shutil.copy2(os.path.join(STG, 'install.ps1'), os.path.join(PKG, 'install.ps1'))
shutil.copy2(os.path.join(STG, 'README.md'),  os.path.join(PKG, 'README.md'))
shutil.copy2(os.path.join(STG, '短语导入说明.txt'), os.path.join(PKG, 'DictSeed', '短语导入说明.txt'))
shutil.copy2(V2, os.path.join(PKG, 'DictSeed', '符号颜文字短语包_v2.txt'))
shutil.copy2(os.path.join(STG, 'SogouSetup.exe'), os.path.join(PKG, 'SogouSetup.exe'))
shutil.copy2(os.path.join(STG, 'apply_reg.ps1'), os.path.join(PKG, 'apply_reg.ps1'))
shutil.copy2(os.path.join(STG, 'uninstall.ps1'), os.path.join(PKG, 'uninstall.ps1')) if os.path.exists(os.path.join(STG, 'uninstall.ps1')) else None
print('  install.ps1 / apply_reg.ps1 / SogouSetup.exe / README.md / 短语导入说明.txt / 符号颜文字短语包_v2.txt -> OK; README.txt removed')

print('=== 2. Optional.zip += SkinBox (level 9 rebuild) ===')
opt = os.path.join(ROOT, 'Optional.zip')
zin = zipfile.ZipFile(opt, 'r')
entries = [(i.filename, zin.read(i.filename)) for i in zin.infolist()]
zin.close()
skin_files = glob.glob(os.path.join(SKB, '1.0.0.436', '*'))
if skin_files:
    entries = [(n, d) for n, d in entries if not n.startswith('SkinBox/')]
    for p in skin_files:
        if os.path.isfile(p):
            entries.append(('SkinBox/1.0.0.436/' + os.path.basename(p), open(p, 'rb').read()))
else:
    print('  (live SkinBox dir absent -> keeping existing SkinBox entries in zip)')
with zipfile.ZipFile(opt, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name, data in entries:
        z.writestr(name, data)
print('  Optional.zip: %d entries, %.1f MB' % (len(entries), os.path.getsize(opt) / 1048576))

print('=== 3. main zip (level 9, cut list applied) ===')
if os.path.exists(ZNAME and os.path.join(ROOT, ZNAME)) or os.path.exists(ZIP):
    bak = ZIP + '.old82MB.bak'
    if os.path.exists(ZIP) and not os.path.exists(bak):
        os.replace(ZIP, bak)
        print('  old zip -> %s' % os.path.basename(bak))
files = []
for dirpath, dirnames, filenames in os.walk(PKG):
    for fn in filenames:
        full = os.path.join(dirpath, fn)
        arc = os.path.relpath(full, PKG).replace('\\', '/')
        if arc in CUT or arc.startswith(CUT_DIR_PREFIX):
            continue
        files.append((full, arc))
files.sort(key=lambda x: x[1])
with zipfile.ZipFile(ZIP, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for full, arc in files:
        z.write(full, arc)
zv = zipfile.ZipFile(ZIP, 'r')
bad = zv.testzip()
names = zv.namelist()
tot_unc = sum(i.file_size for i in zv.infolist())
tot_cmp = sum(i.compress_size for i in zv.infolist())
zv.close()
print('  entries: %d | testzip: %s' % (len(names), 'OK' if bad is None else 'BAD:' + bad))
print('  raw %.1f MB -> zip %.1f MB (ratio %.2f)' % (tot_unc / 1048576, os.path.getsize(ZIP) / 1048576, tot_unc / tot_cmp))
print('  SHA256: %s' % sha256(ZIP))

print('=== 4. 7z variant (py7zr LZMA2 ultra) ===')
try:
    import py7zr
except ImportError:
    print('  py7zr not installed -> skip (pip install py7zr to enable)')
    sys.exit(0)
if os.path.exists(Z7):
    os.remove(Z7)
with py7zr.SevenZipFile(Z7, 'w', filters=[{'id': py7zr.FILTER_LZMA2, 'preset': 9 | py7zr.PRESET_EXTREME}]) as z:
    for full, arc in files:
        z.write(full, arc)
print('  7z: %.1f MB | SHA256: %s' % (os.path.getsize(Z7) / 1048576, sha256(Z7)))
print('DONE')
