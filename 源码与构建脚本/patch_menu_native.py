# -*- coding: utf-8 -*-
"""patch_menu_native.py — 把状态栏右键菜单的"全局设置"改回原生属性设置页。

背景（实测结论）：
  状态栏右键菜单里的"全局设置"由 SGTool.exe 的菜单构建函数发起，实际启动的是
      SGMyInput.exe  -page=confignormal -from=menu
  这条命令走的是新版 CEF 网页设置页。该页依赖被本魔改版隔离/断网的组件
  （shiply.dll / networkbase.dll / SGCurlHelper.dll + 联网配置），离线必然失败，
  表现为"点了完全没反应"。

  而原生"属性设置"窗口是编译在 SGTool.exe 里的，实测
      SGTool.exe --appid=config
  可以直接弹出，不需要联网、不需要重启。

本脚本对 SGTool.exe 做两处等长/缩短式定点修补（不改变文件大小、不新增节）：
  1. 菜单项的"启动程序"参数：SGMyInput.exe -> SGTool.exe
     （只改这一个菜单项的立即数，不动被 17 处共用的 SGMyInput.exe 字符串本身）
  2. 菜单项的"命令行参数"字符串：'-page=confignormal -from=menu' -> '--appid=config'
     （该字符串全文件仅 1 处引用，原地改写并补 NUL，安全）

用法：
    python patch_menu_native.py <SGTool.exe 路径> [--check]

--check 只校验不写回，用于确认某个 SGTool.exe 是否已打过补丁。
"""
import io
import os
import struct
import sys

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

# ---- 定点常量（针对 16.11.0.6387 的 SGTool.exe，20497792 字节） ----
EXPECTED_SIZE = 20497792

# 菜单项"启动程序"立即数所在文件偏移（push imm32 的 imm 部分）
OFF_EXE_IMM = 0x221885
# 菜单项"命令行参数"立即数所在文件偏移
OFF_ARGS_IMM = 0x221880
# 参数字符串本体所在文件偏移
OFF_ARGS_STR = 0xF6A894

OLD_ARGS = '-page=confignormal -from=menu'
NEW_ARGS = '--appid=config'

# 目标程序名：指向文件内已有的 'SGTool.exe' 字符串（文件偏移 0xE16DAA）
OFF_SGTOOL_STR = 0xE16DAA
VA_SGTOOL_STR = 0x012187AA
# 原程序名 'SGMyInput.exe' 的 VA（用于识别未打补丁的原始状态）
VA_SGMYINPUT_STR = 0x01366714
# 原参数字符串的 VA
VA_OLD_ARGS_STR = 0x0136C294


def read_u16str(buf, off):
    """从 off 起按 UTF-16LE 读到 NUL。"""
    out = []
    i = off
    while i + 1 < len(buf):
        c = buf[i] | (buf[i + 1] << 8)
        if c == 0:
            break
        out.append(chr(c))
        i += 2
    return ''.join(out)


def patch(path, check_only=False):
    if not os.path.exists(path):
        print('ERROR: 找不到 %s' % path)
        return False

    data = bytearray(open(path, 'rb').read())

    if len(data) != EXPECTED_SIZE:
        print('ERROR: 文件大小 %d 与预期 %d 不符，版本可能不是 16.11.0.6387'
              % (len(data), EXPECTED_SIZE))
        return False

    exe_imm = struct.unpack_from('<I', data, OFF_EXE_IMM)[0]
    args_imm = struct.unpack_from('<I', data, OFF_ARGS_IMM)[0]
    args_str = read_u16str(data, OFF_ARGS_STR)
    sgtool_str = read_u16str(data, OFF_SGTOOL_STR)

    print('  exe  imm32 @0x%X = 0x%08X' % (OFF_EXE_IMM, exe_imm))
    print('  args imm32 @0x%X = 0x%08X' % (OFF_ARGS_IMM, args_imm))
    print('  args 字符串 @0x%X = %r' % (OFF_ARGS_STR, args_str))
    print('  目标程序名字符串 @0x%X = %r' % (OFF_SGTOOL_STR, sgtool_str))

    if sgtool_str != 'SGTool.exe':
        print('ERROR: 找不到可用的 SGTool.exe 字符串，放弃修补')
        return False

    already = (exe_imm == VA_SGTOOL_STR and args_str == NEW_ARGS)
    if already:
        print('  状态：已打过补丁（全局设置 -> 原生属性设置）')
        return True

    if exe_imm != VA_SGMYINPUT_STR or args_imm != VA_OLD_ARGS_STR:
        print('ERROR: 菜单项定位与预期不符（exe=0x%08X args=0x%08X），'
              '为避免改坏文件，放弃修补' % (exe_imm, args_imm))
        return False

    if args_str != OLD_ARGS:
        print('ERROR: 参数字符串内容与预期不符：%r' % args_str)
        return False

    if check_only:
        print('  状态：未打补丁（当前指向 SGMyInput.exe 新版网页页）')
        return True

    # 1) 启动程序：SGMyInput.exe -> SGTool.exe
    struct.pack_into('<I', data, OFF_EXE_IMM, VA_SGTOOL_STR)

    # 2) 命令行参数：原地改写为 --appid=config，剩余补 NUL（缓冲区足够长）
    buf = bytearray((len(OLD_ARGS) + 1) * 2)
    enc = NEW_ARGS.encode('utf-16-le')
    if len(enc) > len(buf):
        print('ERROR: 新参数比原缓冲区长，放弃修补')
        return False
    buf[0:len(enc)] = enc
    data[OFF_ARGS_STR:OFF_ARGS_STR + len(buf)] = buf

    with open(path, 'wb') as f:
        f.write(bytes(data))

    # 写回后立即自检
    v = open(path, 'rb').read()
    ok = (struct.unpack_from('<I', v, OFF_EXE_IMM)[0] == VA_SGTOOL_STR
          and read_u16str(v, OFF_ARGS_STR) == NEW_ARGS
          and len(v) == EXPECTED_SIZE)
    print('  修补完成，自检：%s | 大小 %d' % ('OK' if ok else 'FAILED', len(v)))
    return ok


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    target = sys.argv[1]
    chk = '--check' in sys.argv[2:]
    print('目标：%s%s' % (target, '  (仅校验)' if chk else ''))
    sys.exit(0 if patch(target, chk) else 1)
