# -*- coding: utf-8 -*-
"""rebuild_pkg.py — 以现有成品 zip 为唯一基做幂等重建（可重复运行）。

外部源目录（sogou_official / C:\\ProgramData\\SGAIAssistant\\Browser）已按清理要求删除，
所以本脚本不再依赖它们：包内容已经固化在成品主 zip 里，这里只做三件事：

  1. 把 ProgramFiles/16.11.0.6387/ 下的三个搜狗联网库
     networkbase.dll / SGCurlHelper.dll / shiply.dll 迁移到 Quarantine_NetworkLibs/
     —— 不再随程序安装（shiply 是搜狗的组件分发框架，networkbase/SGCurlHelper 是它的
     HTTP 栈；全包 198 项里没有任何二进制静态导入这三个库），但保留在包内随时可拷回。
  2. 用 pkg_stage 里的最新脚本和成品目录里的 README.md / SogouSetup.exe 覆盖包内同名文件。
  3. 覆盖写回同名 zip，testzip 校验 + 报告体积与 SHA256。

已迁移过（zip 里已是 Quarantine_NetworkLibs/）时重复运行不会重复搬，也不会报错。"""
import io, sys, os, zipfile, hashlib
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, '..'))
ZNAME = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.zip'
ZIP = os.path.join(OUT_DIR, ZNAME)
STAGE = os.path.join(HERE, 'pkg_stage')

PF = 'ProgramFiles/16.11.0.6387/'
QUAR = 'Quarantine_NetworkLibs/'
NETLIBS = ['networkbase.dll', 'SGCurlHelper.dll', 'shiply.dll']

# 每次重建都要刷新的包内文件 -> 来源
REFRESH = {
    'install.ps1':   os.path.join(STAGE, 'install.ps1'),
    'uninstall.ps1': os.path.join(STAGE, 'uninstall.ps1'),
    'README.md':     os.path.join(OUT_DIR, 'README.md'),
    'SogouSetup.exe': os.path.join(OUT_DIR, 'SogouSetup.exe'),
}


def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


zin = zipfile.ZipFile(ZIP, 'r')
entries = [(i.filename, zin.read(i.filename)) for i in zin.infolist() if not i.filename.endswith('/')]
zin.close()
print('existing entries: %d (%.1f MB)' % (len(entries), sum(len(d) for _, d in entries) / 1048576))

data = dict(entries)

# 1. 隔离三个联网库（幂等）
moved = []
for lib in NETLIBS:
    src = PF + lib
    dst = QUAR + lib
    if src in data:
        if dst not in data:
            data[dst] = data[src]
        del data[src]
        moved.append(lib)
    elif dst in data:
        print('  already quarantined: ' + lib)
    else:
        print('  [警告] 包内找不到 ' + lib + '（既不在 ProgramFiles 也不在隔离区）')
print('quarantined now: %s' % (', '.join(moved) if moved else 'none (already done)'))

# 2. 刷新脚本 / README / 安装向导
for arc, path in REFRESH.items():
    if not os.path.exists(path):
        print('  [跳过] 本地缺少 %s，未刷新包内 %s' % (os.path.basename(path), arc))
        continue
    data[arc] = open(path, 'rb').read()
    print('  refreshed: %s (%.1f KB)' % (arc, len(data[arc]) / 1024))

# 2b. 把已打"全局设置 -> 原生属性设置"补丁的 SGTool.exe 换进包内。
#     补丁由 patch_menu_native.py 生成（已实测：--appid=config 能弹出属性设置窗口）。
#     源文件放在 pkg_stage/ 下；缺失时保留包内原版并给出提示。
PATCHED_SGTOOL = os.path.join(STAGE, 'SGTool.patched.exe')
if os.path.exists(PATCHED_SGTOOL):
    d = open(PATCHED_SGTOOL, 'rb').read()
    if len(d) == 20497792:
        data[PF + 'SGTool.exe'] = d
        print('  patched: %sSGTool.exe (%.1f MB)' % (PF, len(d) / 1048576))
    else:
        print('  [警告] SGTool.patched.exe 大小 %d 不符（应为 20497792），未替换' % len(d))
else:
    print('  [警告] 找不到 pkg_stage/SGTool.patched.exe —— 包内 SGTool.exe 仍是未打补丁的原版，'
          '状态栏「全局设置」会点不动')

# 3. 写回
final = sorted(data.items(), key=lambda x: x[0])
with zipfile.ZipFile(ZIP, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for n, d in final:
        z.writestr(n, d)

zv = zipfile.ZipFile(ZIP, 'r')
bad = zv.testzip()
names = zv.namelist()
tot = sum(i.file_size for i in zv.infolist())
zv.close()

need = [PF + 'SGWebRender.exe', PF + 'SGMiniBrowserHelperHost.dll', PF + 'Default.cupf',
        PF + 'SGTool.exe', 'System32/SogouPy.ime', 'IME_SogouPY/SogouImeBroker.exe',
        'CEFRuntime/libcef.dll', 'CEFRuntime/locales/zh-CN.pak',
        'CEFRuntime/SGMiniBrowserHelperHost.dll', 'CEFRuntime/SGMiniBrowserHelperHost1.0.0.8.dll',
        'install.ps1', 'uninstall.ps1', 'apply_reg.ps1', 'install.reg', 'README.md', 'SogouSetup.exe',
        'DictSeed/sgim_gd_em_ext.bin'] + [QUAR + lib for lib in NETLIBS]
missing = [n for n in need if n not in names]
leaked = [PF + lib for lib in NETLIBS if PF + lib in names]

print('entries: %d | testzip: %s | missing: %s | still in ProgramFiles: %s'
      % (len(names), 'OK' if bad is None else 'BAD:' + bad, missing or 'none', leaked or 'none'))
print('raw %.1f MB -> zip %.1f MB' % (tot / 1048576, os.path.getsize(ZIP) / 1048576))
print('SHA256: %s' % sha256(ZIP))
if bad is not None or missing or leaked:
    sys.exit(1)
