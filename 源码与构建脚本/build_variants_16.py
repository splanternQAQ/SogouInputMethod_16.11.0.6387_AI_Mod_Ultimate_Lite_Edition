# -*- coding: utf-8 -*-
"""生成 16.11 两个变体的安装向导源码。

full : $BuildVariant = 'full' → 云同步（默认勾选）+ 颜文字/富输入可选
lite : $BuildVariant = 'lite' → 只有安装目录，无任何可加组件
"""
import base64, io, os, sys
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..'))
SRC = os.path.join(HERE, 'setup_gui_16.ps1')
STAGE = os.path.join(OUT, 'build_tmp', 'variant16')
os.makedirs(STAGE, exist_ok=True)

CONF = {
    'full': dict(w=420, tone='7E1D2B', art='16_full.jpg',
                 credit='X @SeKZpeODgeODjg', url='https://x.com/SeKZpeODgeODjg/status/2136138823830745162'),
    'lite': dict(w=340, tone='3A2B52', art='16_lite.jpg',
                 credit='Pixiv 153682876', url='https://www.pixiv.net/artworks/153682876'),
}

text = io.open(SRC, encoding='utf-8-sig').read()
# Offline preview and cleanup do not unpack any program binaries.
tools = []
for rel in ('pkg_stage_16/ime_support.ps1','cloud_maintenance.ps1','pkg_stage_16/network_cache.ps1'):
    with open(os.path.join(HERE,rel),encoding='utf-8-sig') as module:
        tools.append(module.read())
with open(os.path.join(HERE,'cloud_inventory.json'),encoding='utf-8') as inventory:
    tools.append("$script:SgCloudInventory=@'\n"+inventory.read()+"\n'@")
marker='        # INSERT_CLOUD_TOOLS'
assert text.count(marker)==1
text=text.replace(marker,'\n'.join(tools))
assert "$BuildVariant = 'full'" in text, 'setup_gui_16.ps1 里找不到变体开关行'
banner = base64.b64encode(open(os.path.join(HERE, 'holiday', 'banner.png'), 'rb').read()).decode()
ICON_NAMES = ['gift', 'candy', 'tree', 'hat', 'star', 'ribbon', 'flake', 'bell', 'ball', 'holly', 'man']
icons = '@{' + ';'.join(
    "%s='%s'" % (n, base64.b64encode(open(os.path.join(HERE, 'holiday', 'icons', n + '.png'), 'rb').read()).decode())
    for n in ICON_NAMES) + '}'

for name, line in (('full', "$BuildVariant = 'full'"), ('lite', "$BuildVariant = 'lite'")):
    conf = CONF[name]
    out = text.replace("$BuildVariant = 'full'", line)
    photo = open(os.path.join(HERE, 'holiday', conf['art']), 'rb').read()
    out = (out.replace('__WIDTH__', str(conf['w']))
              .replace('__COLOR__', conf['tone'])
              .replace('__CREDIT__', conf['credit'])
              .replace('__URL__', conf['url'])
              .replace('__ART__', base64.b64encode(photo).decode())
              .replace('__BANNER__', banner)
              .replace('__ICONS__', icons))
    path = os.path.join(STAGE, 'setup_gui_16_%s.ps1' % name)
    with io.open(path + '.new', 'w', encoding='utf-8-sig', newline='') as f:
        f.write(out)
    os.replace(path + '.new', path)
    print('生成：%s' % path)
print('完成')
