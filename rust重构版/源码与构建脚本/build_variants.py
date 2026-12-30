"""Expand both R4 installer editions from one template. No installer is executed."""
from pathlib import Path
import base64
import hashlib
import os
import re
import shutil
import sys
import tomllib

HERE = Path(__file__).resolve().parent
SHARED = HERE / 'shared'
SEVEN_R = Path(os.environ.get('SEVEN_R') or shutil.which('7zr.exe') or HERE.parent / 'build_tmp' / '7zr.exe')
PROFILES = {
    '11': ('11.0.0.4909', '11.0'),
    '16': ('16.11.0.6387', '16.11'),
}
ART = {
    '11': {
        'full': dict(anchor=.48, tone='285F91', tint='EAF3FC', paper='F1F6FA', art='11_full.jpg',
                     credit='Pixiv 153612548', url='https://www.pixiv.net/artworks/153612548'),
        'lite': dict(anchor=.74, tone='994268', tint='FCF0F6', paper='FAF4F6', art='11_lite.jpg',
                     credit='Pixiv 153634557', url='https://www.pixiv.net/artworks/153634557'),
    },
    '16': {
        'full': dict(anchor=.36, tone='B53558', tint='FFF0F4', paper='FCF5F1', art='16_full.jpg',
                     credit='X @SeKZpeODgeODjg', url='https://x.com/SeKZpeODgeODjg/status/2136138823830745162'),
        'lite': dict(anchor=.56, tone='067666', tint='E8F7F3', paper='F0F7F4', art='16_lite.jpg',
                     credit='Pixiv 153682876', url='https://www.pixiv.net/artworks/153682876'),
    },
}


def source(path):
    return path.read_text(encoding='utf-8-sig')


def image(name):
    return base64.b64encode((HERE / 'holiday' / name).read_bytes()).decode('ascii')


def insert(text, marker, value):
    if text.count(marker) != 1:
        raise ValueError(f'模板插入点缺失或重复 {marker}')
    return text.replace(marker, value)


def script_hashes(major):
    other = '11' if major == '16' else '16'
    stage = HERE / f'pkg_stage_{major}'
    generated = HERE.parent / 'build_tmp' / 'native'
    files = {
        'ime_support.ps1': SHARED / 'ime_support.ps1',
        'apply_reg.ps1': stage / 'apply_reg.ps1',
        f'repair_{major}.ps1': stage / f'repair_{major}.ps1',
        'uninstall.ps1': generated / stage.name / 'uninstall.ps1',
        'undo_install.ps1': generated / stage.name / 'undo_install.ps1',
        'uninstall_other.ps1': generated / f'pkg_stage_{other}' / 'uninstall.ps1',
    }
    return {key: hashlib.sha256(path.read_bytes()).hexdigest() for key, path in files.items()}


def build(major):
    version, label = PROFILES[major]
    dest = HERE.parent / 'build_tmp' / f'variant{major}'
    dest.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(HERE))
    from build_core import checked_module
    template = source(HERE / 'setup_gui.ps1')
    # 无工具时仍可预览 UI。封装时必须使用与向导摘要一致的解包程序。
    digest = hashlib.sha256(SEVEN_R.read_bytes()).hexdigest().upper() if SEVEN_R.is_file() else 'PREVIEW_ONLY'
    helpers = insert(source(HERE / 'expand_payload.ps1'), '__EXTRACTOR_SHA256__', digest)
    template = insert(template, '# INSERT_ARCHIVE_HELPERS', helpers)
    template = insert(template, '# INSERT_EMBEDDED_CORE', source(HERE / 'embedded_core.ps1'))
    template = insert(template, '# INSERT_REMOVAL_RETRY', source(HERE / 'removal_retry.ps1'))
    ui = source(HERE / 'ui' / 'installer.ps1')
    # 只嵌入明确列出的界面源文件，不动态加载外部 DLL。
    modules = ('Controls.cs', 'Winter.cs', 'Window.cs', 'LogReport.cs', 'LogWindow.cs')
    ui = insert(ui, '__CONTROLS_CS__', '\n'.join(source(HERE / 'ui' / name) for name in modules))
    template = insert(template, '# INSERT_SETUP_UI', ui)
    template = insert(template, '# INSERT_ENTRY_ACTIONS', source(HERE / 'ui/entry_actions.ps1'))
    hashes = ';'.join(f"'{key}'='{value}'" for key, value in script_hashes(major).items())
    template = insert(template, '__SCRIPT_HASHES__', '@{' + hashes + '}')
    template = insert(template, '# INSERT_INSTALL_SAFETY', source(checked_module()))
    tools = [source(SHARED / name) for name in ('ime_support.ps1', 'cloud_maintenance.ps1', 'network_cache.ps1')]
    tools.append("$script:SgCloudInventory=@'\n" + source(SHARED / 'cloud_inventory.json') + "\n'@")
    template = insert(template, '        # INSERT_CLOUD_TOOLS', '\n'.join(tools))
    manifest = tomllib.loads(source(HERE.parent / 'native' / 'Cargo.toml'))
    core_version = manifest['package']['version']
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?', core_version):
        raise ValueError('无法在向导中显示核心版本')
    common = dict(VERSION=version, MAJOR=major, LABEL=label, COREVERSION=core_version)
    for kind, config in ART[major].items():
        values = dict(common, ANCHOR=str(config['anchor']), COLOR=config['tone'], TINT=config['tint'],
                      PAPER=config['paper'], CREDIT=config['credit'],
                      URL=config['url'], ART=image(config['art']))
        text = insert(template, "$BuildVariant = 'full'", f"$BuildVariant = '{kind}'")
        out = re.sub(r'__([A-Z][A-Z0-9]*)__', lambda m: values[m.group(1)], text)
        # 让维护者能区分同一版本的多次改动。短编号仅用于定位向导源码，成品校验仍用完整摘要。
        wizard_id = hashlib.sha256(out.encode('utf-8')).hexdigest()[:10]
        out = insert(out, '@SG_WIZARD_ID@', wizard_id)
        path = dest / f'setup_gui_{major}_{kind}.ps1'
        tmp = path.with_suffix('.ps1.new')
        tmp.write_text(out, encoding='utf-8-sig', newline='\n')
        os.replace(tmp, path)
        print(f'生成 {path}')


if __name__ == '__main__':
    for major in sys.argv[1:] or PROFILES:
        build(major)
