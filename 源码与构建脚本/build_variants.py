"""Expand both R4 installer editions from one template. No installer is executed."""
from pathlib import Path
import base64
import hashlib
import os
import re
import shutil
import sys

HERE = Path(__file__).resolve().parent
SHARED = HERE / 'shared'
SEVEN_R = Path(os.environ.get('SEVEN_R') or shutil.which('7zr.exe') or HERE.parent / 'build_tmp' / '7zr.exe')
PROFILES = {
    '11': ('11.0.0.4909', '11.0', 'F1F5F8', '008878'),
    '16': ('16.11.0.6387', '16.11', 'F2F2F9', '6A56D8'),
}
ART = {
    '11': {
        'full': dict(w=384, tone='2B4F66', art='11_full.jpg',
                     credit='Pixiv 153612548', url='https://www.pixiv.net/artworks/153612548'),
        'lite': dict(w=440, tone='5E2A34', art='11_lite.jpg',
                     credit='Pixiv 153634557', url='https://www.pixiv.net/artworks/153634557'),
    },
    '16': {
        'full': dict(w=420, tone='7E1D2B', art='16_full.jpg',
                     credit='X @SeKZpeODgeODjg', url='https://x.com/SeKZpeODgeODjg/status/2136138823830745162'),
        'lite': dict(w=340, tone='3A2B52', art='16_lite.jpg',
                     credit='Pixiv 153682876', url='https://www.pixiv.net/artworks/153682876'),
    },
}
ICON_NAMES = ('gift', 'candy', 'tree', 'hat', 'star', 'ribbon', 'flake', 'bell', 'ball', 'holly', 'man')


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
    files = {
        'ime_support.ps1': SHARED / 'ime_support.ps1',
        'apply_reg.ps1': stage / 'apply_reg.ps1',
        f'repair_{major}.ps1': stage / f'repair_{major}.ps1',
        'uninstall.ps1': stage / 'uninstall.ps1',
        'undo_install.ps1': stage / 'undo_install.ps1',
        'uninstall_other.ps1': HERE / f'pkg_stage_{other}' / 'uninstall.ps1',
    }
    return {key: hashlib.sha256(path.read_bytes()).hexdigest() for key, path in files.items()}


def build(major):
    version, label, background, focus = PROFILES[major]
    dest = HERE.parent / 'build_tmp' / f'variant{major}'
    dest.mkdir(parents=True, exist_ok=True)
    template = source(HERE / 'setup_gui.ps1')
    # 无工具时仍可预览 UI。封装时必须使用与向导摘要一致的解包程序。
    digest = hashlib.sha256(SEVEN_R.read_bytes()).hexdigest().upper() if SEVEN_R.is_file() else 'PREVIEW_ONLY'
    helpers = insert(source(HERE / 'expand_payload.ps1'), '__EXTRACTOR_SHA256__', digest)
    template = insert(template, '# INSERT_ARCHIVE_HELPERS', helpers)
    hashes = ';'.join(f"'{key}'='{value}'" for key, value in script_hashes(major).items())
    template = insert(template, '__SCRIPT_HASHES__', '@{' + hashes + '}')
    template = insert(template, '# INSERT_INSTALL_SAFETY', source(SHARED / 'install_safety.ps1'))
    tools = [source(SHARED / name) for name in ('ime_support.ps1', 'cloud_maintenance.ps1', 'network_cache.ps1')]
    tools.append("$script:SgCloudInventory=@'\n" + source(SHARED / 'cloud_inventory.json') + "\n'@")
    template = insert(template, '        # INSERT_CLOUD_TOOLS', '\n'.join(tools))
    icons = ';'.join(f"{n}='{image('icons/' + n + '.png')}'" for n in ICON_NAMES)
    common = dict(VERSION=version, MAJOR=major, LABEL=label, BACKGROUND=background,
                  FOCUS=focus, ICONS='@{' + icons + '}', BANNER=image('banner.png'))
    for kind, config in ART[major].items():
        values = dict(common, WIDTH=str(config['w']), COLOR=config['tone'], CREDIT=config['credit'],
                      URL=config['url'], ART=image(config['art']))
        text = insert(template, "$BuildVariant = 'full'", f"$BuildVariant = '{kind}'")
        out = re.sub(r'__([A-Z][A-Z0-9]*)__', lambda m: values[m.group(1)], text)
        path = dest / f'setup_gui_{major}_{kind}.ps1'
        tmp = path.with_suffix('.ps1.new')
        tmp.write_text(out, encoding='utf-8-sig', newline='\n')
        os.replace(tmp, path)
        print(f'生成 {path}')


if __name__ == '__main__':
    for major in sys.argv[1:] or PROFILES:
        build(major)
