# -*- coding: utf-8 -*-
"""build_single_exe.py — v2：以成品主 zip（已含全部内容与 CEFRuntime）+ Optional.zip
作为载荷拼到 SogouSetup.exe 尾部，生成单文件安装程序。
尾部格式: [exe][zip payload][int64 payload_len LE][8B marker 'SGPKGAI1']
（v1 依赖的 sogou16_package 源目录已按清理要求删除；现在以主 zip 为唯一内容源，
砍单结果已固化在 zip 里：bigram/umodel/UserExportDll* 仍不在包内，
SGWebRender/SGMiniBrowserHelperHost 及 CEFRuntime 网页引擎已恢复内置；
三个联网库 networkbase/SGCurlHelper/shiply 已被 rebuild_pkg.py 移入
Quarantine_NetworkLibs/，安装时不会落地。）"""
import io, sys, os, zipfile, hashlib, struct
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

OUT_DIR = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
ICO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'sogou_purple.ico')
EXE = os.path.join(OUT_DIR, 'SogouSetup.exe')
ZIP = os.path.join(OUT_DIR, '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.zip')
OPT = os.path.join(OUT_DIR, 'Optional.zip')
OUT = os.path.join(OUT_DIR, os.environ.get('SOGOUAI_OUT_NAME', '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）.exe'))
MARKER = b'SGPKGAI1'

def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()

base = open(EXE, 'rb').read()
assert len(base) > 16 and base[:2] == b'MZ', 'not an exe'
assert base[-8:] != MARKER, 'exe already carries a payload'

zin = zipfile.ZipFile(ZIP, 'r')
entries = [(i.filename, zin.read(i.filename)) for i in zin.infolist()
           if not i.filename.endswith('/') and i.filename != 'SogouSetup.exe']
zin.close()

buf = io.BytesIO()
with zipfile.ZipFile(buf, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for n, d in sorted(entries):
        z.writestr(n, d)
    z.writestr('Optional.zip', open(OPT, 'rb').read())
payload = buf.getvalue()

data = base + payload + struct.pack('<q', len(payload)) + MARKER
with open(OUT, 'wb') as f:
    f.write(data)

# ---- verify by parsing back ----
chk = open(OUT, 'rb').read()
assert chk[-8:] == MARKER
plen = struct.unpack('<q', chk[-16:-8])[0]
assert plen == len(payload)
zb = chk[len(chk) - 16 - plen: len(chk) - 16]
z = zipfile.ZipFile(io.BytesIO(zb))
names = z.namelist()
assert z.testzip() is None
need = ['ProgramFiles/16.11.0.6387/SGTool.exe', 'ProgramFiles/16.11.0.6387/SGWebRender.exe',
        'Quarantine_NetworkLibs/shiply.dll', 'Quarantine_NetworkLibs/networkbase.dll',
        'Quarantine_NetworkLibs/SGCurlHelper.dll',
        'CEFRuntime/libcef.dll', 'CEFRuntime/locales/zh-CN.pak',
        'System32/SogouPy.ime', 'SysWOW64/SogouPy.ime', 'IME_SogouPY/SogouImeBroker.exe',
        'DictSeed/sgim_gd_em_ext.bin', 'DictSeed/符号颜文字短语包_v2.txt',
        'install.reg', 'uninstall.ps1', 'install.ps1', 'apply_reg.ps1', 'README.md', 'Optional.zip']
missing = [n for n in need if n not in names]
assert not missing, missing
# 三个联网库必须只在隔离区，不能回到 ProgramFiles
leaked = ['ProgramFiles/16.11.0.6387/' + lib for lib in ('networkbase.dll', 'SGCurlHelper.dll', 'shiply.dll')
          if 'ProgramFiles/16.11.0.6387/' + lib in names]
assert not leaked, 'network libs leaked back into ProgramFiles: %s' % leaked

print('base exe      : %.2f MB' % (len(base) / 1048576))
print('payload zip   : %.2f MB (%d entries, testzip OK)' % (len(payload) / 1048576, len(names)))
print('SINGLE EXE    : %.2f MB' % (len(data) / 1048576))
print('output        : %s' % os.path.abspath(OUT))
print('SHA256        : %s' % sha256(OUT))
