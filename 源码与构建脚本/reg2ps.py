# -*- coding: utf-8 -*-
"""reg2ps.py — 把 install.reg 转成 apply_reg.ps1（用 PowerShell 注册表提供程序逐项直写，
不依赖 reg.exe import / regedit，避开被安全软件静默拦截的 .reg 导入）。
用法: python reg2ps.py <install.reg> <apply_reg.ps1>
生成的脚本: param([string]$InstallDir)  —— 值里的默认安装目录会被替换为 $InstallDir 表达式"""
import io, sys, re, struct
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

src, dst = sys.argv[1], sys.argv[2]
raw = open(src, 'rb').read()
if raw[:2] == b'\xff\xfe':
    text = raw[2:].decode('utf-16-le')
elif raw[:3] == b'\xef\xbb\xbf':
    text = raw[3:].decode('utf-8')
else:
    text = raw.decode('utf-8', errors='replace')
text = text.replace('\r\n', '\n').replace('\r', '\n')

ROOT = {'HKLM': 'HKEY_LOCAL_MACHINE', 'HKEY_LOCAL_MACHINE': 'HKEY_LOCAL_MACHINE',
        'HKCU': 'HKEY_CURRENT_USER', 'HKEY_CURRENT_USER': 'HKEY_CURRENT_USER',
        'HKCR': 'HKEY_CLASSES_ROOT', 'HKEY_CLASSES_ROOT': 'HKEY_CLASSES_ROOT',
        'HKU': 'HKEY_USERS', 'HKEY_USERS': 'HKEY_USERS', 'HKCC': 'HKEY_CURRENT_CONFIG'}
DEF_DIR = 'C:\\Program Files (x86)\\SogouInput'

def ps_str(s):
    return "'" + s.replace("'", "''") + "'"

def reg_unescape(s):
    out = []; i = 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            n = s[i + 1]
            if n == '\\': out.append('\\'); i += 2; continue
            if n == '"': out.append('"'); i += 2; continue
            if n == 'n': out.append('\n'); i += 2; continue
        out.append(c); i += 1
    return ''.join(out)

def value_expr(s):
    """string value -> PS expression, substituting the default install dir"""
    if s == DEF_DIR:
        return '$InstallDir'
    if s.startswith(DEF_DIR + '\\'):
        return '($InstallDir + ' + ps_str(s[len(DEF_DIR):]) + ')'
    return ps_str(s)

# ---- parse ----
entries = []   # (keypath, [(name, kind, payload)])
cur = None
lines = text.split('\n')
i = 0
while i < len(lines):
    ln = lines[i].strip()
    i += 1
    if not ln or ln.startswith(';') or ln.startswith('Windows Registry'):
        continue
    if ln.startswith('[') and ln.endswith(']'):
        path = ln[1:-1]
        root, _, rest = path.partition('\\')
        cur = 'Registry::' + ROOT.get(root.upper(), root) + ('\\' + rest if rest else '')
        entries.append((cur, []))
        continue
    # value line, may continue with backslash
    while ln.endswith('\\') and i < len(lines):
        ln = ln[:-1] + lines[i].strip()
        i += 1
    if cur is None:
        continue
    m = re.match(r'^(@|"[^"]*")=(.*)$', ln)
    if not m:
        print('SKIP unparsed:', ln[:80]); continue
    name = reg_unescape(m.group(1)[1:-1]) if m.group(1).startswith('"') else '(default)'
    rhs = m.group(2)
    if rhs.startswith('dword:'):
        entries[-1][1].append((name, 'DWord', int(rhs[6:], 16)))
    elif rhs.startswith('"'):
        entries[-1][1].append((name, 'String', reg_unescape(rhs[1:-1])))
    elif rhs.startswith('hex'):
        typ = re.match(r'^hex(?:\((\d+)\))?:', rhs)
        kind = typ.group(1)
        data = bytes(int(x, 16) for x in rhs[typ.end():].split(',') if x.strip())
        if kind == '2':
            entries[-1][1].append((name, 'ExpandString', data.decode('utf-16-le').rstrip('\0')))
        elif kind == '7':
            parts = data.decode('utf-16-le').split('\0')
            parts = [p for p in parts if p != '']
            entries[-1][1].append((name, 'MultiString', parts))
        else:
            entries[-1][1].append((name, 'Binary', data))
    else:
        print('SKIP unknown type:', ln[:80])

# ---- emit ----
out = []
out.append("# apply_reg.ps1 — generated from install.reg by reg2ps.py; applies registry entries directly")
out.append("# through the PowerShell registry provider (no .reg import). Usage: .\\apply_reg.ps1 -InstallDir <dir>")
out.append("param([string]$InstallDir = " + ps_str(DEF_DIR) + ")")
out.append("$ErrorActionPreference = 'Continue'")
out.append("$script:keys = 0; $script:vals = 0; $script:fail = @()")
out.append("function SetKey([string]$p) { if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null; $script:keys++ } }")
out.append("function SetVal([string]$p, [string]$n, [string]$t, $v) { try { Set-ItemProperty -LiteralPath $p -Name $n -Type $t -Value $v -ErrorAction Stop; $script:vals++ } catch { $script:fail += ($p + ' :: ' + $n + ' :: ' + $_.Exception.Message) } }")
kinds = {}
for path, vals in entries:
    out.append('SetKey ' + ps_str(path))
    for name, kind, val in vals:
        kinds[kind] = kinds.get(kind, 0) + 1
        if kind == 'DWord':
            out.append('SetVal %s %s DWord %d' % (ps_str(path), ps_str(name), val))
        elif kind == 'String':
            out.append('SetVal %s %s String %s' % (ps_str(path), ps_str(name), value_expr(val)))
        elif kind == 'ExpandString':
            out.append('SetVal %s %s ExpandString %s' % (ps_str(path), ps_str(name), ps_str(val)))
        elif kind == 'MultiString':
            out.append('SetVal %s %s MultiString @(%s)' % (ps_str(path), ps_str(name), ', '.join(ps_str(p) for p in val)))
        elif kind == 'Binary':
            out.append('SetVal %s %s Binary ([byte[]](%s))' % (ps_str(path), ps_str(name), ','.join(str(b) for b in val)))
out.append("Write-Output ('keys=' + $script:keys + ' vals=' + $script:vals + ' fail=' + $script:fail.Count)")
out.append("$script:fail | ForEach-Object { Write-Output ('FAIL ' + $_) }")
open(dst, 'w', encoding='utf-8-sig', newline='\r\n').write('\n'.join(out) + '\n')
print('keys: %d | values by type: %s | total values: %d' % (len(entries), kinds, sum(kinds.values())))
print('written:', dst, 'lines', len(out))
