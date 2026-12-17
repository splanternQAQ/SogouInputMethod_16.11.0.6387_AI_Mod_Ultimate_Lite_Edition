# -*- coding: utf-8 -*-
"""v3 清理: ①菜单死项文本抹除(上下文守卫) ②死cupf删除 ③AppBox清单3项
④生成符号+颜文字短语导入包 ⑤重压zip"""
import io, sys, os, re, shutil, zipfile, hashlib
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8')

PKG = 'sogou16_package'
INST = os.path.join(PKG, '16.11.0.6387')
BLANK = '\u3000'

def u16(w): return w.encode('utf-16-le')

def blank_all(d_bytes, word):
    """全部替换, 返回(新bytes, 次数)"""
    kw = u16(word); rep = u16(BLANK * len(word))
    c = d_bytes.count(kw)
    return d_bytes.replace(kw, rep), c

def blank_guarded(d_bytes, word, radius=20):
    """仅当命中点前后 radius 字符窗口内出现 >=4 连续小写ascii(拼音键/资源名)时替换"""
    kw = u16(word); rep = u16(BLANK * len(word))
    out = d_bytes; n = 0; i = 0
    pat = re.compile(rb'[a-z]{4,}')
    while True:
        i = out.find(kw, i)
        if i < 0: break
        before = out[max(0, i - radius * 2):i]
        after = out[i + len(kw): i + len(kw) + radius * 2]
        if pat.search(before) or pat.search(after):
            out = out[:i] + rep + out[i + len(kw):]
            n += 1
        else:
            i += len(kw)
    return out, n

targets = {
    'SGTool.exe': None,
    'UIPlugin.dll': None,
    'ImeFunc.dll': None,
}
GLOBAL = ['语音输入', '符号大全', '软键盘', '图片表情', '专业模式', '跨屏输入',
          '皮肤商城', '皮肤中心', '更新到新版', '帮助反馈', '工具箱',
          '跨设备复制粘贴', '生僻字输入', '在线翻译', '关闭广告', '用户体验改进计划']
GUARDED = ['修复输入法', '生僻字', '颜文字']
for fn in targets:
    p = os.path.join(PKG, 'ProgramFiles', '16.11.0.6387', fn)
    d = bytearray(open(p, 'rb').read())
    log = []
    for w in GLOBAL:
        d, c = blank_all(d, w)
        if c: log.append('%s×%d' % (w, c))
    for w in GUARDED:
        d, c = blank_guarded(d, w)
        log.append('%s×%d(守卫)' % (w, c))
    open(p, 'wb').write(d)
    print(fn, ':', ' '.join(log))

# 验证
print('\n== 验证 ==')
for fn in targets:
    d = open(os.path.join(PKG, 'ProgramFiles', '16.11.0.6387', fn), 'rb').read()
    remain = {w: d.count(u16(w)) for w in GLOBAL + GUARDED if d.count(u16(w))}
    print(fn, '残留:', remain or '无')

# ② 死 cupf 删除
dead_cupf = ['SoftKeyBoard.cupf', 'SGKaomoji.cupf', 'screencapture.cupf', 'Wizard.cupf',
             'default_repair.cupf', 'pandorabox.cupf', 'skin_recommend.cupf',
             'skin_btn_tips.cupf', 'SmartInfo.cupf']
for f in dead_cupf:
    p = os.path.join(PKG, 'ProgramFiles', '16.11.0.6387', f)
    if os.path.isfile(p): os.remove(p); print('deleted', f)

# ③ AppBox 清单 → 3 项
AB = os.path.join(PKG, 'ProgramFiles', 'Components', 'AppBox')
KEEP = ['handinputBundle', 'inputstatisticsBundle', 'configBundle.configCom']

def parse_ini(s):
    setting, items, cur = {}, [], None
    for block in re.split(r'\r?\n(?=\[)', s):
        m = re.match(r'\[(\w+)\]\r?\n?(.*)', block, re.S)
        if not m: continue
        name, body = m.group(1), m.group(2)
        d = {}; order = []
        for line in body.splitlines():
            if '=' in line:
                k, v = line.split('=', 1)
                d[k] = v; order.append(k)
        d['__order__'] = order
        if name == 'setting': setting = d
        else: items.append(d)
    return setting, items

def write_ini(path, setting, items, enc='utf-16'):
    lines = ['[setting]']
    for k in setting['__order__']:
        lines.append('%s=%s' % (k, setting[k]))
    for i, it in enumerate(items):
        lines.append(''); lines.append('[item%d]' % i)
        for k in it['__order__']:
            lines.append('%s=%s' % (k, it[k]))
    open(path, 'w', encoding=enc).write('\r\n'.join(lines) + '\r\n')

for fname in ('sa_pandora_list.ini', 'sa_pandora_local.ini', 'list.ini', 'local.ini', 'recommend.ini'):
    p = os.path.join(AB, fname)
    raw = open(p, 'rb').read()
    enc = 'utf-16' if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf-8'
    setting, items = parse_ini(raw.decode(enc))
    kept = sorted([it for it in items if it.get('id') in KEEP], key=lambda it: KEEP.index(it['id']))
    setting['cnt'] = str(len(kept))
    write_ini(p, setting, kept, enc)
    print('%s -> %d 项' % (fname, len(kept)))

# ④ 符号+颜文字短语导入包
kaomoji = [
 ('weixiao','(^_^)'),('kaixin','(≧▽≦)'),('daxiao','╰(°▽°)╯'),('haohaoxia','( ´∀｀)'),
 ('touxiang','(๑´ㅂ`๑)'),('haixiu','(⁄ ⁄•⁄ω⁄•⁄ ⁄)'),('aimi','(๑•́ ₃ •̀๑)'),('momo','(づ￣ 3￣)づ'),
 ('biyan','(￣▽￣)'''),('wuzhu','(´･_･`)'),('wunai','╮(╯▽╰)╭'),('tuyang','(￣▽＼)'),
 ('tanqi','(￣o￣) . z Z'),('fanle','(╯°□°）╯︵ ┻━┻'),('shengqi','(￣^￣)ゞ'),('niuqu',' QAQ'),
 ('kuku','(T_T)'),('liulei','(；´д｀)'),('daku','(ノД`)・゜・。'),('shangxin','(┯_┯)'),
 ('kelian','(っ˘̩╭╮˘̩)っ'),('haipa','(auty-ω-ʸ〻)'),(('jingya' if False else 'jingya'),'Σ(°△°|||)'),
 ('mengbi','(⊙_⊙)'),('wuyu','…(|||￣￣)'),('yilou','(・∀・)'),('deyi','(￣▽￣)～■□～(￣▽￣)'),
 ('dezhi','(¬_¬)'),('xieyanxiao','(￣∇￣")'),('jianxiao',':)'),('weikan','╮(￣▽￣)╭'),
 ('zhuangku','(￣﹃￣)'),('chifan','(￣～￣)'),('xiangshui','( ¯﹃¯ )'),('liukoushui','(¯﹃¯)'),
 ('shuijiao','(￣o￣). z Z'),('leilei','(´-ω-`)'),('wucao','(°口°！)'),('kongbu','((((；゜Д゜)))))'),
 ('huachi','(☆▽☆)'),('liangyan','(*≧ω≦)'),('touxiao','(￣y▽￣)╭'),('daka','(๑•̀ㅂ•́)و✧'),
 ('jiayou','(๑•̀ㅂ•́)و'),('quan','ヾ(◍°∇°◍)ﾉﾞ'),('bixin','(๑¯◡¯๑)'),('bishou','(´▽`ʃ♡ƪ)'),
 ('shouhua','(◍•ᴗ•◍)❤'),('qinwen','(っ°Д°;)っ'),('anwei','(つ✧ω✧)つ'),('baobao','(っ˘ω˘ς)'),
 ('gaoxing','(＾▽＾)'),('manzu','(￣▽￣)'),('keai','(=^･ω･^=)'),('maomao','=^..^='),
 ('gouzi','˚₊‧(๑ᵔ⤙ᵔ๑)‧₊'),('xiaogou','ᶻ 𝗓 𐰁'),('zhu','(´,,•ω•,,)♡'),('tuzi','(⁎˃ᆺ˂)'),
 ('xiong','ʕ•ᴥ•ʔ'),('niao','(⌒(oo)⌒)'),(('yu' if False else 'yu'),'゜゜・。。・'),(('hua' if False else 'hua'),'✿‿✿'),
 ('wanshan','(๑˃̵ᴗ˂̵)و'),('sayhi','( •̀ ω •́ )✧'),('nihao','ヾ(＾▽＾)ノ'),('zaoshang','( ´ ▽ ` )ﾉ'),
 ('wanan','(￣o￣) . z Z'),('zaijian','(￣▽￣)ノ'),('xieixie' if False else 'xiexie','( ´ ▽ ` )ﾉ THANKS'),
 ('sorry','m(_ _)m'),('buhao','(´°̥̥̥̥̥̥̥̥ω°̥̥̥̥̥̥̥̥`)'),('daiti','(・_・;)'),('sikao','(・_・?)'),
 ('linglei','◔_◔'),('dieluole','(￣∇￣")'),('zhuangbi','( ￣▽￣)σ'),('wanshi','Σ(ﾟдﾟ;)'),
 ('bengkui','(((;꒪ꈊ꒪;)))'),('fanku','(ㄒoㄒ)'),('maitong','(╬￣皿￣)=○'),('daofa','(#`Д´)'),
 ('biyanzhuang','(¬‿¬)'),('touxu','( ⚆ _ ⚆ )'),('yaowu','(⊙⊙;)'),('xuexi','( ˘•ω•˘ )'),
 ('huaquanjiuquan','(๑´ㅂ`๑)'),('ganbei','(˶‾᷄ ⁻̫ ‾᷅˵)'),('chabuduo','(￣ω￣)'),('woqu','(Σ｡ÝωÝ)Σ'),
 ('zhenbang','(๑•̀ω•́๑)'),('qiang','(ง •̀_•́)ง'),('daka2','ᕕ( ᐛ )ᕗ'),('fanqie','(ﾉ≧∀≦)ﾉ'),
 ('maimeng','(๑°3°๑)'),('chiwa','( ˙꒳˙ )'),('zhongcao','(๑´ㅁ`๑)·°'),('moshou','(´,,,horse,,,`)'),
 ('jianpan','(⌐■_■)'),('mojing','(¬_¬)ﾉ'),('gaosu','( ｀д´)'),(('baiyan' if False else 'baiyan'),'(－－;)'),
 ('xianmu','(⊙﹏⊙)'),('shengming','(๑ô㉨ô๑)'),('ganga','(*/ω＼*)'),('wuzelong','( ﾉ•ω• )ﾉ'),
 ('xiaochou','(๑•̌.•̑๑)ˀ̣ˀ̣'),('maimeng2','(₌ᾆ₌ʹ)'),('dengdai','(･_･;)'),('guibule','(＞﹏＜)'),
]
# 去重拼音
seen=set(); km_lines=[]
for py,kx in kaomoji:
    if py in seen: continue
    seen.add(py); km_lines.append('%s,%s'%(py,kx))
# 通用表情 bqN
extra_km=['(๑ᵔ◡ᵔ๑)','( •̀ᴗ•́ )و ̑̑','( ˃̶᷇ ‸ ˂̶᷆ ๑)','(๑ ╹◡╹๑)…','ᕕ( ᐛ )ᕗ','(∩_∩)','(￣3￣)','( ｡̀ᴗ-)✧',
 '(✿◡‿◡)','(◡ᴗ◡✿)','(◍´◡`◍)','( ˘ ³˘)♥','( ˘͈ ᵕ ˘͈♡)','(っ˘κ˘ς)','(ᵔᴥᵔ)','( ´ •̥̥̥ ω •̥̥̥` )',
 '(ᗒᗩᗕ)','(ᗒᗣᗕ)՞','(ꐦ°᷄д°᷅)','( ˘̴͈́꒳˘̴͈̀)ᲄᲄ','(๑ᵒ̷̶́꒳ᵒ̷̶◝)','(ᵕ̤ᴗᵕ̤)','(ᵕ̣̣̣̣̣̣﹏ᵕ̣̣̣̣̣̣)','(｡•́︿•̀｡)',
 '(｡◕‿◕｡)','(´ ∀ ` *)','( ˊᵕˋ )',['',''][0],'(｡•ᴗ-)','(⌒ω⌒)','(ㅅ´ ³ `)♡','(๑⁼̴̀ᴗ⁼̴́)','( ˃̣̣̥⌂˂̣̣̥ )']
for i,kx in enumerate(extra_km):
    if kx: km_lines.append('bq%d,%s'%(i+1,kx))
symbols=['★','☆','✦','✧','✩','✪','✫','✬','✭','✮','☀','☁','☂','☃','☄','☎','☑','☒','⚓','⚔','⚠','⚡',
 '⛄','⛄','⚛','⚠','✅','✎','✏','✐','✒','✔','✘','✖','❖','❀','❁','❃','❋','✿','✾','☘','☾','☽','❄','❅','❆',
 '♥','❤','♦','♣','♠','♤','♧','♡','☿','♀','♂','♁','⚕','⚖','⚗','⚘','⚙','⚛','☆','♨','♩','♪','♫','♬',
 '♭','♮','♯','†','‡','•','※','∞','≈','≠','≤','≥','±','×','÷','√','∑','∏','∪','∩','∈','⊥','∠','⊿',
 '°','℃','℉','㎡','㎏','‰','§','№','◎','⊙','◇','◆','□','■','△','▲','▼','▽','◀','▶','◐','◑','◉','○','●',
 '→','←','↑','↓','↔','↵','⇒','⇔','➔','➢','➤','⇦','⇨','⇧','⇩','α','β','γ','δ','ε','ζ','η','θ','ι','κ',
 'λ','μ','ν','ξ','ο','π','ρ','σ','τ','υ','φ','χ','ψ','ω','Ω','Α','Β','Γ','Δ','Θ','Λ','Ξ','Π','Σ','Φ','Ψ',
 'Ⅰ','Ⅱ','Ⅲ','Ⅳ','Ⅴ','Ⅵ','Ⅶ','Ⅷ','Ⅸ','Ⅹ','〇','㊙','㊗','Ⓐ','Ⓑ','Ⓒ','①','②','③','④','⑤','⑥','⑦','⑧','⑨','⑩',
 '｢','｣','｀','＠','＃','＄','％','＆','＊','＋','－','／','＼','＾','～','｜','〓','〔〕','【】','〖〗','〘〙','「」','『』']
fh_lines=[]
named={'wujiaoxing':'★','kongxinwujiao':'☆','shixin':'♥','kongxin':'♡','aixin':'❤','meigui':'❀',
 'duigou':'✔','cuowu':'✘','dianhua':'☎','weijian':'✉','yinyue':'♪','taiyang':'☀','yueliang':'☾',
 'xuehua':'❄','sanxing':'✦','fangkuai':'■','yuanquan':'●','nan':'♂','nv':'♀','shuangjian':'↔',
 'jianyu':'→','zuojian':'←','shangjian':'↑','xiajian':'↓','xifang':'Ψ','yuanbao':'∮','baixing':'☆',
 'duigou2':'☑','wenda':'？','ganmao':'♨'}
for py,s in named.items(): fh_lines.append('%s,%s'%(py,s))
for i,s in enumerate(symbols): fh_lines.append('fh%d,%s'%(i+1,s))
os.makedirs(os.path.join(PKG,'DictSeed'),exist_ok=True)
phrase_path=os.path.join(PKG,'DictSeed','符号颜文字短语包.txt')
open(phrase_path,'w',encoding='utf-8-sig').write(
 ';搜狗自定义短语导入包: 设置中心→高级→自定义短语设置→导入本文件\n'
 ';拼音触发: weixiao/kaixin/kuku/bq1..N(表情)/fh1..N(符号)/wujiaoxing/aixin 等\n'+'\n'.join(km_lines+fh_lines)+'\n')
print('短语包: %d 行 -> %s'%(len(km_lines)+len(fh_lines)+3,phrase_path))

# ⑤ 重压
Z='搜狗输入法16.11.0.6387 AI魔改无广告版.zip'
os.remove(Z)
zf=zipfile.ZipFile(Z,'w',zipfile.ZIP_DEFLATED,compresslevel=9)
n=0
for root,_,fs in os.walk(PKG):
    for f in fs:
        fp=os.path.join(root,f)
        zf.write(fp,os.path.relpath(fp,PKG)); n+=1
zf.close()
h=hashlib.sha256()
with open(Z,'rb') as fh:
    for c in iter(lambda: fh.read(1<<20),b''): h.update(c)
print('主包: %d files, %.1fMB, SHA256=%s'%(n,os.path.getsize(Z)/1048576,h.hexdigest()))
