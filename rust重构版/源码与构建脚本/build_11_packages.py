# -*- coding: utf-8 -*-
"""build_11_packages.py — 官方 11.0.0.4909 底座，出两个单文件安装器。

来源：build_tmp\base11\（官方 NSIS 安装包静态解包，签名已验证）。
白名单：build_tmp\base11_manifest.md（用户已批准）+ deps11_out.txt 依赖验证结论：
  sgutil.dll / SearchCand*.dll / HWSignature.dll 被引擎共用 → 保留 + 防火墙封死；
  ImageMagik.dll / SGCurlHelper.dll 无核心引用 → 删除。

两个变体：
  lite : core（无任何联网组件落地，全部 exe 封出站）
  full : core + Cloud（云同步+云候选，默认勾选）+ Optional（颜文字/富输入）+ HandInput（独立手写）

尾部布局（与 16.11 管线一致）：
  [exe][payload.7z][int64 len][8B 'SGPKGAI1'][7zr.exe][int64 len][8B 'SGPKGAX1']

用法：
  python build_11_packages.py            # 两版都打
  python build_11_packages.py lite       # 只打无组件版
  python build_11_packages.py --payload-only --output ../build_tmp/payload_offline
  python build_11_packages.py --from-payload ../build_tmp/payload_offline --output ../build_tmp/release
  python build_11_packages.py stage      # 只组装并报告体积（不打包，向导未就绪时用）
"""
import argparse, tempfile, zipfile
import os, sys, shutil, struct, hashlib, subprocess, time
if not __debug__:
    raise RuntimeError('禁止使用 -O 构建，内容自检依赖 assert。')
if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..'))
BASE = os.path.join(OUT, 'build_tmp', 'base11')
VER = '11.0.0.4909'
BODY = os.path.join(BASE, VER)
SCRIPT_DIR = os.path.join(HERE, 'pkg_stage_11')
WIZDIR = os.path.join(OUT, 'build_tmp', 'variant11')

SEVEN_ZIP = os.environ.get('SEVEN_ZIP', r'C:\Program Files\7-Zip-Zstandard\7z.exe')
sys.path.insert(0, HERE)
from build_variants import SEVEN_R

# ---- core：安装目录本体白名单（相对 11.0.0.4909\）----
CORE_FILES = {
    # 引擎与语言栏
    'SogouPY7.ime', 'SogouTSF.dll', 'ImeFunc.dll', 'Resource.dll',
    # 候选检索（引擎共用，防火墙封死）
    'SearchCand.dll', 'SearchCand64.dll',
    # 语言模型与本地词库
    'sysmodel.bin',
    'sgim_py.bin', 'sgim_hz.bin', 'sgim_eng.bin', 'sgim_annex.bin', 'sgim_simtra.bin',
    'sgim_ur.bin', 'sgim_tip.bin', 'sgim_quick.bin', 'sgim_adjcache.bin',
    'sgim_fix_first.bin', 'sgim_usr_v3new.bin', 'sgim_numFreqAdjust.bin',
    'sgim_numFreqAdjust_v1.bin', 'sgim_ath_v2.bin', 'sgim_gl.bin', 'sgim_eng_pre.bin',
    'sgim_infokey.bin', 'sgim_phrases.bin', 'sgim_phrases_b6.bin', 'sgim_blackIfk.bin',
    # 压缩库 / 设置界面 / 本地修复
    'ZipLib.dll', 'ZipLib64.dll',
    'Config.cupf', 'Default.cupf', 'default_repair.cupf', 'SogouImeRepair.exe',
    # 工具与我的输入法（本地词库管理）
    'SGTool.exe', 'SGMyInput.exe',
    # 官方注册助手：每用户 CTF 装配（ImmInstallIME + Assemblies），装完即出现在输入法列表的关键
    'Install64.exe',
    # 本地 URL 词库数据（非联网组件；引擎 open file fail 刷屏的根因就是误删了它）
    'sgim_url.bin',
    # 皮肤：唯一官方默认皮肤
    'UIPlugin.dll', 'Skin.dat',
    # 共用库（依赖验证：引擎引用 → 保留；sgutil 联网行为由防火墙封死）
    'sgutil.dll', 'HWSignature.dll',
    # 配置
    'Fuzzy.dat', 'MoHuYin.ini', 'Punctures.ini', 'Correction.ini',
    'runtime.ini', 'ProtectConfig.ini',
    # 软键盘界面（25KB，11.0 自带，并入 core）
    'SoftKeyBoard.cupf',
    # 界面依赖（被引擎/SGTool 引用）
    'SetupUi.cupf', 'Wizard.cupf', 'diffXP', 'BrandScdConfig.ini',
    'FlashSkinPreview.ini', 'scdlist.ini',
    '旗黑55扩B6字.ttf',
}
# core 目录（整目录收，FlashPreview 例外只收默认皮肤三件）
CORE_DIRS = {'ShuangPinSchemes', 'Eudc', 'scd', 'scdicon', 'SkinPreview'}
FLASH_KEEP = {'默认皮肤图.png', '默认皮肤图big.svg', '默认图片外框.png'}

# ---- cloud：仅 full 且勾选云同步时落地 ----
CLOUD_FILES = {
    'userNetSchedule.exe', 'UserExportDll.dll',
    'PersonalCenter.cupf', 'PersonalCenter.ini',
    'ThirdPassport.ini', 'SogouCloud.exe',
}
CLOUD_DIRS = {'ThirdPassportIcon'}

# ---- opt：full 可选（颜文字 / 富输入，纯本地）----
OPT_FILES = {'SGKaomoji.exe', 'SGKaomoji.cupf', 'kaomoji_sugg.bin', 'richinput.cupf'}
OPT_DIRS = {'RichInput'}

# ---- 系统 IME（C盘必要项）----
# 解包时 $SYSDIR 下同名文件会被最后的 ARM 版覆盖。使用官方带明确位数的插件副本。
IME_MAP = [
    (os.path.join(BASE, '$PLUGINSDIR', 'SogouPY64.ime'),  'System32/SogouPY.ime'),
    (os.path.join(BASE, '$PLUGINSDIR', 'SogouTSF64.ime'), 'System32/SogouTSF.ime'),
    (os.path.join(BASE, '$SYSDIR', 'IME', 'SogouPY', 'SogouImeBroker.exe'),
     'System32/IME/SogouPY/SogouImeBroker.exe'),
    # Win10 每用户 TSF 装配助手（asInvoker 免管理员；官方装完即用靠它）
    (os.path.join(BASE, '$SYSDIR', 'IME', 'SogouPY', 'SogouWin10Setup.exe'),
     'System32/IME/SogouPY/SogouWin10Setup.exe'),
    (os.path.join(BASE, '$SYSDIR', 'IME', 'SogouPY', 'SogouWin10Setup.exe'),
     'SysWOW64/IME/SogouPY/SogouWin10Setup.exe'),
    (os.path.join(BASE, '$PLUGINSDIR', 'SogouPY.ime'),  'SysWOW64/SogouPY.ime'),
    (os.path.join(BASE, '$PLUGINSDIR', 'SogouTSF.ime'), 'SysWOW64/SogouTSF.ime'),
]

# ---- 额外映射：官方装在安装根\SogouExe\ 的状态栏/候选栏 UI 宿主 ----
# SogouExe.exe 不是纯守护：TSF/PY7/UIPlugin/Broker 都靠它弹状态栏和候选栏，
# 上一版误判进黑名单导致「列表里有搜狗但无候选栏」。必须恢复（539KB 11.0 版），
# 其 version.txt 更新检查由防火墙 Block + hosts 双封。SogouSvc/HWSignatureEx 仍禁。
EXTRA_MAP = [
    (os.path.join(BASE, 'SogouExe', 'SogouExe.exe'),
     'ProgramFiles/SogouExe/SogouExe.exe'),
]

# 黑名单抽查：这些名字绝不允许出现在任何载荷里
BANNED = {
    'PinyinUp.exe', 'SGDownload.exe', 'sogou_torrent.dll',
    'Install_ARM.exe', 'Install64_ARM.exe', 'SGMedalLoader.exe', 'crashrpt.exe',
    'SGSmartAssistant.exe', 'SGSpeechSSR.dll', 'SGSpeechTranslate.dll', 'ssasr.dll',
    'SGMiniBrowserHelperHost.dll', 'SGWebRender.exe', 'SGCurlHelper.dll',
    'SGDeviceModule.dll', 'screencapture.exe', 'SogouToolkits.exe',
    'SogouToolkitsCore.dll', 'ImageMagik.dll', 'SogouSvc.exe',
    'HWSignatureEx.dll', 'Uninstall.exe.nsis',
    'SmartInfo.cupf', 'pandorabox.cupf', 'CompanyBox.cupf', 'RightPopmenu.cupf',
    'screencapture.cupf', 'sgim_smartInfo.bin', 'sgim_urlGuide.bin',
    'UrlSignatureV.dat', 'urlBaseG.enc',
}
# 16.11 可加组件版单列云同步运行库。不要把这些文件混进通用 EXTRA_MAP。
CLOUD_RUNTIME = {}
BANNED_DIRS = {'AllSkin', 'UrlGuideIcon', 'FlashPreview之外'}  # FlashPreview 单独过滤

TARGETS = [
    # (键, 向导 exe, 带 cloud/opt, 输出文件名)
    ('lite', os.path.join(WIZDIR, 'Setup_lite.exe'), False,
     '搜狗输入法11.0_AI魔改精简版（无组件）.exe'),
    ('full', os.path.join(WIZDIR, 'Setup_full.exe'), True,
     '搜狗输入法11.0_AI魔改精简版（可加组件）.exe'),
]


def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def copy_to(src, pkg, arc):
    dst = os.path.join(pkg, arc.replace('/', os.sep))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copyfile(src, dst)


def classify(rel):
    """rel 是相对本体目录的路径（/ 分隔）。返回 'core'/'cloud'/'opt'/'drop'。"""
    parts = rel.split('/')
    top = parts[0]
    if len(parts) == 1:
        if rel in CORE_FILES: return 'core'
        if rel in CLOUD_FILES: return 'cloud'
        if rel in OPT_FILES: return 'opt'
        return 'drop'
    if top == 'FlashPreview':
        return 'core' if parts[-1] in FLASH_KEEP else 'drop'
    if top in CORE_DIRS: return 'core'
    if top in CLOUD_DIRS: return 'cloud'
    if top in OPT_DIRS: return 'opt'
    return 'drop'


def maintenance_script(name, other=False):
    major = VER.split('.')[0]
    if other:
        major = '11' if major == '16' else '16'
    return os.path.join(OUT, 'build_tmp', 'native', f'pkg_stage_{major}', name)


def stage_hand_input(pkg):
    # R4 的两版手写文件一致。保留历史 Optional.zip 输入，也可直接用同版官包的组件。
    source = os.path.join(OUT, 'Optional.zip')
    prefix = 'HandInput/1.1.0.3449/'
    if os.path.isfile(source):
        if sha256(source) != 'd41711ffa54201c5c0bb951ba2b7b0e8c2d941112d23d90f4aadfa967c8aa47b':
            raise ValueError('手写组件来源发生变化，请核对版本')
        with zipfile.ZipFile(source) as z:
            items = [n for n in z.namelist() if n.startswith(prefix) and not n.endswith('/')]
            if len(set(items)) != 13 or len(items) != 13:
                raise ValueError('手写组件清单异常')
            for n in items:
                z.extract(n, pkg)
        return

    source = os.path.join(OUT, 'build_tmp', 'dual', 'base16', '$Var16', 'HandInput_1.1.0.3449.scpf')
    if sha256(source) != '10aebb02d733405e4d591c47bc916cdc456f677f7bd8130e2904fd74ac794649':
        raise ValueError('手写组件来源发生变化，请核对版本')
    dest = os.path.join(pkg, prefix)
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(source) as z:
        for n in z.namelist():
            if n == 'install.ini':
                continue
            if not n or os.path.basename(n) != n or n in ('.', '..'):
                raise ValueError('无效的手写文件名')
            name = 'icon.png' if n == 'handinput.png' else n
            with z.open(n) as src, open(os.path.join(dest, name), 'xb') as out:
                shutil.copyfileobj(src, out)


def stage(with_cloud_opt, scratch):
    # Callers own their temporary directory, and an existing package is never reused.
    pkg = os.path.join(scratch, 'pkg')
    os.makedirs(pkg)
    stats = {'core': 0, 'cloud': 0, 'opt': 0, 'drop': 0}
    dropped = []
    for dp, _, fs in os.walk(BODY):
        for f in fs:
            src = os.path.join(dp, f)
            rel = os.path.relpath(src, BODY).replace(os.sep, '/')
            cat = classify(rel)
            if cat == 'drop' or (cat in ('cloud', 'opt') and not with_cloud_opt):
                stats['drop'] += 1
                dropped.append(rel)
                continue
            if cat == 'core':
                arc = 'ProgramFiles/%s/%s' % (VER, rel)
            elif cat == 'cloud':
                arc = 'Cloud/%s' % rel
            else:
                arc = 'Optional/%s' % rel
            copy_to(src, pkg, arc)
            if rel == 'FlashSkinPreview.ini' and VER == '11.0.0.4909':
                # 官方配置枚举 6 款已删主题皮肤（cnt=6 + flash0..5）。
                # 只留官方默认皮肤：cnt=0、删掉全部 flashN 节，保留当前默认预览。
                dst = os.path.join(pkg, arc.replace('/', os.sep))
                new = '[seting]\r\ncnt=0\r\n[flashcurrent]\r\nsmall=默认皮肤图.png\r\n'
                with open(dst, 'wb') as f:
                    f.write(new.encode('gb18030'))
            stats[cat] += 1
    if with_cloud_opt:
        for arc, (path, digest) in CLOUD_RUNTIME.items():
            if sha256(path).upper() != digest:
                raise ValueError('云运行库来源发生变化：' + arc)
            copy_to(path, pkg, arc)
        stage_hand_input(pkg)
        copy_to(os.path.join(HERE, 'shared', 'SgDaily.html'), pkg, 'Optional/RichInput/SgDaily.html')
    # 系统 IME
    for src, arc in IME_MAP:
        assert os.path.isfile(src), '缺系统 IME：' + src
        copy_to(src, pkg, arc)
    # 状态栏/候选栏 UI 宿主（安装根\SogouExe\）
    for src, arc in EXTRA_MAP:
        assert os.path.isfile(src), '缺 UI 宿主：' + src
        assert os.path.getsize(src) > 0, 'UI 宿主是 0 字节占位，不可进包：' + src
        copy_to(src, pkg, arc)
    # 安装/卸载/回退/注册表脚本（#14 产出后自动进包）
    for name in ('uninstall.ps1', 'undo_install.ps1'):
        copy_to(maintenance_script(name), pkg, name)
    for name in ('apply_reg.ps1', REPAIR):
        copy_to(os.path.join(SCRIPT_DIR, name), pkg, name)
    sys.path.insert(0, HERE)
    from build_core import checked_module
    copy_to(str(checked_module()), pkg, 'install_safety.ps1')
    for name in ('install.ps1', 'ime_support.ps1', 'network_cache.ps1', 'cloud_maintenance.ps1', 'cloud_inventory.json'):
        copy_to(os.path.join(HERE, 'shared', name), pkg, name)
    copy_to(maintenance_script('uninstall.ps1', other=True), pkg, 'uninstall_other.ps1')
    print('组装：core %d / cloud %d / opt %d / 删 %d' %
          (stats['core'], stats['cloud'], stats['opt'], stats['drop']))
    # 体积报告
    total = 0
    for dp, _, fs in os.walk(pkg):
        for f in fs:
            total += os.path.getsize(os.path.join(dp, f))
    print('载荷原始体积：%.1f MB' % (total / 1048576))
    return pkg, dropped


CORE_REQUIRED=['SogouPY7.ime','sysmodel.bin','sgutil.dll']
REPAIR='repair_11.ps1'
def check_removal_catalog(pkg, names, full):
    """每次打包核对 Rust 内置路径和实际文件，组件缺失或摘要漂移时拒绝发行。"""
    import json
    with open(os.path.join(OUT, 'native', 'src', 'removal', 'catalog.json'), encoding='utf-8') as file:
        catalog = json.load(file)[VER]
    roots = {'ProgramFiles': '', 'Cloud': VER, 'Optional': VER, 'HandInput': r'Components\HandInput'}
    program = {'apply_reg.ps1': sha256(os.path.join(pkg, 'apply_reg.ps1')).upper()}
    for name in names:
        part, _, rel = name.partition('/')
        if part in roots:
            dst = os.path.join(roots[part], rel).replace('/', '\\')
            program[dst] = sha256(os.path.join(pkg, name)).upper()
    for name, digest in program.items():
        if catalog['program'].get(name) != digest:
            raise ValueError(f'文件与 Rust 卸载清单不一致 {name}')
    if full:
        expected = {k for k, v in catalog['program'].items() if v != hashlib.sha256(b'').hexdigest().upper()}
        if expected != set(program):
            raise ValueError(f'卸载清单有遗漏 {expected ^ set(program)}')
    for name, digest in catalog['system'].items():
        source = os.path.join(pkg, name)
        if not os.path.isfile(source) and name.startswith('SysWOW64\\IME\\'):
            source = os.path.join(pkg, name.replace('SysWOW64', 'System32'))
        if sha256(source).upper() != digest:
            raise ValueError(f'系统文件与 Rust 卸载清单不一致 {name}')


def check_content(pkg, with_cloud_opt):
    want = sorted(os.path.relpath(os.path.join(dp, f), pkg).replace(os.sep, '/')
                  for dp, _, fs in os.walk(pkg) for f in fs)
    check_removal_catalog(pkg, want, with_cloud_opt)
    names = {f.rsplit('/', 1)[-1] for f in want}
    import json
    with open(os.path.join(pkg,'cloud_inventory.json'),encoding='utf-8') as meta:
        inventory = json.load(meta)[VER]
    actual = {f.replace('/','\\') for f in want if f.startswith(('Cloud/','CEFRuntime/'))}
    assert actual == (set(inventory) if with_cloud_opt else set()), actual ^ set(inventory)
    for rel in actual:
        path = os.path.join(pkg,rel)
        assert sha256(path).upper()==inventory[rel]['sha'] and os.path.getsize(path)==inventory[rel]['size'], rel
    runtime = {f for f in want if f.lower().startswith('cefruntime/')}
    expected = set(CLOUD_RUNTIME) if with_cloud_opt else set()
    if runtime != expected:
        raise ValueError('CEF 清单不符：' + repr(runtime ^ expected))
    for arc in runtime:
        if sha256(os.path.join(pkg,arc)).upper() != CLOUD_RUNTIME[arc][1]:
            raise ValueError('CEF 资源校验失败：' + arc)
    for f in set(want) - runtime:
        if f.rsplit('/',1)[-1].lower() in {'libcef.dll','cef.pak','chrome_elf.dll','icudtl.dat'}:
            raise ValueError('运行库混入其他目录：' + f)
    for script, origin in [('uninstall.ps1', maintenance_script('uninstall.ps1')),
                           ('uninstall_other.ps1', maintenance_script('uninstall.ps1', other=True))]:
        digest = sha256(origin)
        if script not in want or sha256(os.path.join(pkg,script)) != digest:
            raise ValueError('卸载脚本内容不符：' + script)
        undo = os.path.join(os.path.dirname(origin), 'undo_install.ps1')
        with open(undo, encoding='utf-8-sig') as f:
            if digest not in f.read().lower():
                raise ValueError('回退入口中的卸载脚本摘要未更新 ' + origin)
    leaked = names & BANNED
    assert not leaked, '黑名单文件漏进载荷：%s' % leaked
    assert not any('/AllSkin/' in f or f.startswith('AllSkin/') for f in want), 'AllSkin 漏进包'
    assert not any('_ARM' in f for f in want), 'ARM 变体漏进包'
    assert not any(f.endswith('.ime~') for f in want), 'IME 备份对不该随包发行'
    need = ['System32/SogouPY.ime', 'System32/SogouTSF.ime',
            'System32/IME/SogouPY/SogouImeBroker.exe',
            'SysWOW64/SogouPY.ime', 'SysWOW64/SogouTSF.ime',
            'ProgramFiles/%s/SGTool.exe' % VER,
            'ProgramFiles/%s/UIPlugin.dll' % VER,
            'ProgramFiles/%s/Skin.dat' % VER,
            'ProgramFiles/%s/SoftKeyBoard.cupf' % VER,
            'ProgramFiles/%s/Install64.exe' % VER,
            'ProgramFiles/%s/sgim_url.bin' % VER,
            'System32/IME/SogouPY/SogouWin10Setup.exe',
            'SysWOW64/IME/SogouPY/SogouWin10Setup.exe',
            'ProgramFiles/SogouExe/SogouExe.exe']
    need += ['ProgramFiles/%s/%s' % (VER,n) for n in CORE_REQUIRED]
    need += ['install_safety.ps1', 'ime_support.ps1', REPAIR, 'apply_reg.ps1', 'install.ps1', 'undo_install.ps1', 'network_cache.ps1']
    if any(f.startswith('RepairTools/') for f in want):
        raise ValueError('R4 已移除官包修复工具')
    if with_cloud_opt:
        page = 'Optional/RichInput/SgDaily.html'
        if page not in want or sha256(os.path.join(pkg, page)) != sha256(os.path.join(HERE, 'shared', 'SgDaily.html')):
            raise ValueError('富输入页面缺失或内容不符')
        if sum(f.startswith('HandInput/1.1.0.3449/') for f in want) != 13:
            raise ValueError('手写组件清单异常')
    for n in need:
        assert n in want, '缺少 ' + n
    for folder, machine in [('System32', 0x8664), ('SysWOW64', 0x014c)]:
        for filename in ('SogouPY.ime', 'SogouTSF.ime'):
            with open(os.path.join(pkg, folder, filename), 'rb') as stream:
                stream.seek(60)
                stream.seek(struct.unpack('<I', stream.read(4))[0])
                if stream.read(6) != struct.pack('<4sH', b'PE', machine):
                    raise ValueError(f'{folder}/{filename} 架构不匹配')
    # 唯一皮肤：Skin.dat 之外不允许任何 ssf / 皮肤 dat
    skins = [f for f in want if f.lower().endswith('.ssf')]
    assert not skins, '不该带任何 ssf 皮肤：%s' % skins
    if with_cloud_opt:
        for n in ('Cloud/userNetSchedule.exe', 'Cloud/SogouCloud.exe',
                  'Cloud/PersonalCenter.cupf', 'Cloud/UserExportDll.dll',
                  'Optional/SGKaomoji.exe', 'HandInput/1.1.0.3449/handinput.exe',
                  'HandInput/1.1.0.3449/singleEngine.dll', 'HandInput/1.1.0.3449/overlapEngine.dll'):
            assert n in want, '可加组件版缺少 ' + n
    else:
        assert not any(f.startswith(('Cloud/', 'Optional/', 'HandInput/')) for f in want), \
            '无组件版不该带 cloud/opt 任何文件'
        for bad in ('userNetSchedule.exe', 'SogouCloud.exe', 'PersonalCenter.cupf',
                    'PersonalCenter.ini', 'ThirdPassport.ini', 'UserExportDll.dll',
                    'SGKaomoji.exe'):
            assert bad not in names, '无组件版漏了联网/组件文件：' + bad
    # 皮肤预览配置引用校验（编码自适应）
    ini_p = os.path.join(pkg, 'ProgramFiles', VER, 'FlashSkinPreview.ini')
    raw = open(ini_p, 'rb').read()
    txt = None
    for enc in ('utf-8-sig', 'gb18030', 'utf-16'):
        try:
            t = raw.decode(enc)
            if '=' in t:
                txt = t
                break
        except (UnicodeDecodeError, UnicodeError):
            continue
    assert txt is not None, 'FlashSkinPreview.ini 无法解码'
    refs = [ln.split('=', 1)[1].strip() for ln in txt.splitlines()
            if '=' in ln and ln.split('=', 1)[0].strip() in ('small', 'big')]
    fp = os.path.join(pkg, 'ProgramFiles', VER, 'FlashPreview')
    missing = [r for r in refs if not os.path.isfile(os.path.join(fp, r))]
    assert not missing, '皮肤预览引用缺文件：%s' % missing
    print('内容自检通过（%d 项；预览引用 %d 个）' % (len(want), len(refs)))
    return want


def build_archive(pkg, out_7z):
    t0 = time.time()
    cmd = [SEVEN_ZIP, 'a', '-t7z', '-mx5', '-ms=on', '-m0=BCJ', '-m1=LZMA2',
           os.path.abspath(out_7z), 'pkg\\*', '-bso0', '-bsp0', '-r']
    r = subprocess.run(cmd, capture_output=True, text=True, cwd=os.path.dirname(pkg))
    if r.returncode != 0:
        raise RuntimeError('7z 打包失败：%s' % (r.stderr or r.stdout))
    print('  7z(BCJ+LZMA2 mx5) 耗时 %.0f 秒 -> %.1f MB'
          % (time.time() - t0, os.path.getsize(out_7z) / 1048576))


def verify(out_exe, pkg, want):
    from build_core import checked_worker
    from package_format import CORE, EXTRACTOR, PAYLOAD, read_blocks

    with open(out_exe, 'rb') as stream:
        blocks = read_blocks(stream.read())
    if blocks[CORE] != checked_worker():
        raise ValueError('内置 Rust 核心与本次构建不一致')
    with open(SEVEN_R, 'rb') as stream:
        if blocks[EXTRACTOR] != stream.read():
            raise ValueError('内置 7zr 与打包工具不一致')
    blob = blocks[PAYLOAD]
    for tool in (SEVEN_R, 'tar'):
        tmp = os.path.join(os.path.dirname(pkg), 'verify_' + os.path.basename(tool).replace('.', '_'))
        os.makedirs(tmp, exist_ok=False)
        arc = os.path.join(tmp, 'p.7z')
        with open(arc, 'wb') as f:
            f.write(blob)
        if tool == 'tar':
            cmd = [os.path.join(os.environ['SystemRoot'], 'System32', 'tar.exe'), '-xf', arc, '-C', tmp]
        else:
            cmd = [tool, 'x', arc, '-o' + tmp, '-y', '-bso0', '-bsp0']
        r = subprocess.run(cmd, capture_output=True, text=True)
        assert r.returncode == 0, '%s 解包失败：%s' % (tool, (r.stderr or r.stdout)[:300])
        vpkg = os.path.join(tmp, 'pkg')
        got = sorted(os.path.relpath(os.path.join(dp, f), vpkg).replace(os.sep, '/')
                     for dp, _, fs in os.walk(vpkg) for f in fs)
        assert got == want, '%s 解出的清单不一致' % tool
        for f in got:
            a = sha256(os.path.join(pkg, f.replace('/', os.sep)))
            b = sha256(os.path.join(vpkg, f.replace('/', os.sep)))
            assert a == b, '%s 内容不一致：%s' % (tool, f)
        # Cleaned up by the owning TemporaryDirectory.
    print('  校验通过：7zr.exe 与系统 tar.exe 双解逐文件哈希一致（%d 项）' % len(want))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['lite','full','stage'], nargs='?')
    parser.add_argument('--output', help='另存目录')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--payload-only', action='store_true')
    group.add_argument('--from-payload', help='使用已生成的载荷，仍与最新源码逐文件验证')
    args = parser.parse_args()
    if args.mode == 'stage':
        if args.payload_only or args.from_payload or args.output:
            parser.error('stage 仅适用于组装自检')
        for variant, _, with_co, _ in TARGETS:
            print('\n== %s（仅组装）==' % variant)
            with tempfile.TemporaryDirectory(prefix='sg_check_', dir=os.path.join(OUT, 'build_tmp')) as tmp:
                pkg, _ = stage(with_co, tmp)
                check_content(pkg, with_co)
        return
    if args.payload_only and not args.output:
        parser.error('--payload-only 需要 --output')
    output = os.path.abspath(args.output or OUT)
    os.makedirs(output, exist_ok=True)
    sys.path.insert(0, HERE)
    if os.path.exists(os.path.join(output, 'sg-r4-core.exe')):
        raise ValueError('输出目录含旧版独立核心，请指定新目录，避免混用两种构建。')
    for variant, wizard, with_co, out_name in TARGETS:
        if args.mode and variant != args.mode:
            continue
        print('\n== %s ==' % variant)
        assert os.path.isdir(SCRIPT_DIR), '缺安装脚本：' + SCRIPT_DIR
        with tempfile.TemporaryDirectory(prefix='sg_' + variant + '_', dir=os.path.join(OUT,'build_tmp')) as tmp:
            pkg, _ = stage(with_co, tmp)
            want = check_content(pkg, with_co)
            arc_name = 'payload_%s_%s.7z' % (VER, variant)
            if args.from_payload:
                arc = os.path.join(os.path.abspath(args.from_payload), arc_name)
            else:
                arc = os.path.join(tmp, 'payload.7z')
                build_archive(pkg, arc)
            if args.payload_only:
                final_arc = os.path.join(output, arc_name)
                shutil.copyfile(arc, final_arc + '.new')
                os.replace(final_arc + '.new', final_arc)
                print('  载荷：%s' % final_arc)
                continue
            if not os.path.isfile(wizard):
                raise FileNotFoundError('向导 exe 未就绪：' + wizard)
            merge_wizard(wizard, arc, os.path.join(output, out_name), pkg, want)


def merge_wizard(wizard, arc, out, pkg, want):
    base = open(wizard, 'rb').read()
    # Refuse a stale ps2exe executable after the template or a pinned script was changed.
    kind = 'full' if 'Cloud' in os.listdir(pkg) else 'lite'
    source = os.path.join(WIZDIR, 'setup_gui_' + VER.split('.')[0] + '_' + kind + '.ps1')
    with open(source, 'rb') as stream:
        gui = stream.read()
    with open(os.path.join(pkg, 'install_safety.ps1'), encoding='utf-8-sig') as core:
        if core.read().encode('utf-8') not in gui:
            raise ValueError('Rust 核心与向导版本不一致，请重新生成并编译向导')
    if gui not in base:
        raise ValueError('向导与生成脚本不同，请重新编译 ' + wizard)
    for name in ('uninstall.ps1', 'uninstall_other.ps1', 'undo_install.ps1', 'apply_reg.ps1', 'ime_support.ps1', REPAIR):
        digest = sha256(os.path.join(pkg, name))
        if ("'%s'='%s'" % (name, digest)).encode('ascii') not in gui:
            raise ValueError('向导中的脚本摘要已过期，请重新生成和编译 ' + name)
    payload = open(arc, 'rb').read()
    sevenr = SEVEN_R.read_bytes()
    extractor_hash = hashlib.sha256(sevenr).hexdigest().upper()
    if f"$expectedHash = '{extractor_hash}'".encode('ascii') not in gui:
        raise ValueError('7zr.exe 与向导摘要不符，请设置 SEVEN_R 后重新生成并编译向导')
    from build_core import checked_worker
    worker = checked_worker()
    if hashlib.sha256(worker).hexdigest().upper().encode('ascii') not in gui:
        raise ValueError('向导未固定本次构建的核心摘要')
    from package_format import assemble
    data = assemble(base, worker, payload, sevenr)
    temp = out + '.new'
    with open(temp, 'wb') as f:
        f.write(data)
    verify(temp, pkg, want)
    os.replace(temp, out)
    print('  单文件   : %s' % out)
    print('  体积     : %.1f MB' % (len(data) / 1048576))
    print('  SHA256   : %s' % sha256(out))


if __name__ == '__main__':
    main()