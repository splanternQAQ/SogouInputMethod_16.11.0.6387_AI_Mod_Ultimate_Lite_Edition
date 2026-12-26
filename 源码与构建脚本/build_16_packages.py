"""16.11 x64 native build. Run from this folder after generating and compiling the GUI variants."""
import os,sys,struct,hashlib
from pathlib import Path as P
import build_11_packages as base
src=P(__file__).resolve().parent
root=src.parent
ver='16.11.0.6387'
official=root/'build_tmp/dual/base16'
orig=official/ver
runtime=root/'build_tmp/pack/pkg/CEFRuntime'
seed=root/'build_tmp/pack/pkg/DictSeed/sgim_gd_em_ext.bin'
assert base.sha256(official.parent/'sogou_pinyin_guanwang16.11.exe').upper()=='DD07708DE02883DC155CCCB7BC61F44BD9BDAD635BC7AE87930B7F804891D743'
base.IME_MAP=[(str(official/P(path).relative_to(base.BASE)),rel) for path,rel in base.IME_MAP]
base.EXTRA_MAP=[(str(official/'SogouExe/SogouExe.exe'),'ProgramFiles/SogouExe/SogouExe.exe')]
base.BASE=str(official)
base.VER=ver
base.BODY=str(orig)
base.WORK=str(root/'build_tmp/pack16_native')
base.STAGE11=str(src/'pkg_stage_16')
base.WIZDIR=str(root/'build_tmp/variant16')
base.TARGETS=[(key,str(P(base.WIZDIR)/P(path).name),co,name.replace('11.0','16.11')) for key,path,co,name in base.TARGETS]
base.CORE_FILES=(base.CORE_FILES-{ 'SogouPY7.ime','sysmodel.bin','sgutil.dll','Punctures.ini' }) | {
 'punctures.ini','ImageMagik.dll','Sogoulog.dll','Sogoulog64.dll','feature_config.bin',
 'SkinDark.dat','TrendySkin.dat','TrendySkinDark.dat','HYZhongHeiTi-197.ttf','RightPopmenu.cupf',

}
base.CORE_FILES.update(p.name for p in orig.glob('sgim_*') if p.name not in {'sgim_gd_bigram.bin','sgim_gd_umodel.bin','sgim_urlGuide.bin','sgim_gd_smartInfo.bin','sgim_gd_cloud_ca_convert.bin'})
base.CORE_FILES.remove('SGMyInput.exe')
base.CLOUD_FILES.update({'SGMyInput.exe','SGMiniBrowserHelperHost.dll','SGWebRender.exe','networkbase.dll','SGCurlHelper.dll','UserExportDll64.dll','skin_recommend.cupf',
                         'skin_btn_tips.cupf','sgim_gd_cloud_ca_convert.bin'})
base.BANNED-=base.CORE_FILES | base.CLOUD_FILES
base.BANNED.update({'sgim_gd_bigram.bin','sgim_gd_umodel.bin','model.legacy.xnet','sysmodel.bin','SogouCloud_1.exe','networkbase_1.dll','SGMiniBrowserHelperHost1.0.0.8.dll','SkinBox.exe','SkinBox.ico','sg16h.dll','sg16w.dll','sg16i.dll','SogouComMgr.exe','SGBizLauncher.exe'})
base.FLASH_KEEP.update(p.name for p in (orig/'FlashPreview').glob('*'))
base.EXTRA_MAP.append((str(src/'FlashPreviewFallback/default.png'),f'ProgramFiles/{ver}/FlashPreview/默认皮肤图.png'))
base.REPAIR='repair_16.ps1'
base.CORE_REQUIRED=['ImageMagik.dll','SogouTSF.dll','sgim_sys.bin','sgim_gd_em_ext.bin',
                    'Data/runtime.ini','Data/ProtectConfig.ini','SkinDark.dat','sgim_gd_em.bin',
                    'sgim_em.bin','sgim_py.bin','sgim_lm.bin']
old_classify=base.classify
def classify(rel):
    if rel=='Data/PersonalCenter.ini':return 'cloud'
    if rel in {'Data/runtime.ini','Data/ProtectConfig.ini','Data/sgim_ath_v2.bin','Data/sgim_gl.bin'}:return 'core'
    return old_classify(rel)
base.classify=classify
manifest={
 'cef.pak':'F7C12B789CD28AD0879B848CC31CF91AFCF4FB6CC27D6F26CB0311A3782CFECC',
 'chrome_elf.dll':'4C4667303BB292633CFDFEE58EB2386287893844A292189BFD94BDF862684EC9',
 'icudtl.dat':'594637E10B8F5C97157413528F0CBF5BC65B4AB9E79F5FA34FE268092655EC57',
 'libcef.dll':'942E638C91A4AF33723E46138080FF34476BDF0DBCF31A3CDECE29027693A6FB',
 'natives_blob.bin':'1CAE202ADA016CF455ABF69D583524A1D37A1371AD4EFDFAC4BAED07C6402BDD',
 'snapshot_blob.bin':'D1E85849C44DF27A0BBD4A05A795125AE29799830BEEBF600B6C800C9E07DDFE',
 'v8_context_snapshot.bin':'A286E620BDFB4487A0F38FEC7FD4858CA8ADE90DBA28C3A67F4BC7FEF6CA7D16',
 'locales/en-US.pak':'77062A07B1F242A19E8B917C5FC6D34F7B9BA294BA014143983475CC5189994A',
 'locales/zh-CN.pak':'4EEF78CB12CFB5385DB3F1DEC7252DA7670D3A0D9A860517CB1EA66B2C7C7696'}
for rel,digest in manifest.items():
    base.CLOUD_RUNTIME['CEFRuntime/'+rel] = (runtime/rel, digest)
helper=orig/'SGMiniBrowserHelperHost.dll'
assert base.sha256(helper).upper()=='601D5D07D10CA401736FF468FE36ABBF4FB596ED6B498D89BCEFE7B1CF5DB348'
for rel in [helper.name,'SGMiniBrowserHelperHost1.0.0.10.dll','SG1.0.0.10.dll']:
    base.CLOUD_RUNTIME['CEFRuntime/'+rel] = (helper, '601D5D07D10CA401736FF468FE36ABBF4FB596ED6B498D89BCEFE7B1CF5DB348')
assert base.sha256(seed).upper()=='7DE4327E3872D51A049688A2DA3F66E30420126626BA67A96DBA78983A085F9B'
base.EXTRA_MAP.append((str(seed),'DictSeed/'+seed.name))
# Only the Global Settings entry in the two SogouPY menus changes. SGTool and TSF remain stock.
MENU = {
 'System32': ('EACF4451D4D90047FE91FEEDC2DD29CF0987D61CDCBBFD31702FF6BECB42ADEF',
              '54C105315E8E64553B7910D0B39267FC009D78D61621B9037A2BFAC5C0FF8534',
              [(0x3c43f2,'5aae2f01','da2b2f01'), (0x3c4427,'d5273301','8dec2f01')]),
 'SysWOW64': ('9CB165F2B24CD3069C5265A5A07340D8F9AB7C8D64916C80D261B6443356F243',
              '9C129D070FED4F9660CFEA25400DEB503B9F0588B7540D768AD576BB6781A8AD',
              [(0x319d4e,'0832c710','64bfc610'), (0x319d49,'641dca10','085cc710')])
}
old_stage=base.stage
def stage(*args,**kwargs):
    pkg,dropped=old_stage(*args,**kwargs)
    for folder,(before,after,changes) in MENU.items():
        file=P(pkg)/folder/'SogouPY.ime'
        buf=bytearray(file.read_bytes())
        if hashlib.sha256(buf).hexdigest().upper()!=before:
            raise ValueError('SogouPY 版本不符，未写入 '+folder)
        for offset,old,new in changes:
            if buf[offset:offset+4]!=bytes.fromhex(old):
                raise ValueError('菜单引用不符 '+folder)
            buf[offset:offset+4]=bytes.fromhex(new)
        if hashlib.sha256(buf).hexdigest().upper()!=after:
            raise ValueError('菜单验证失败 '+folder)
        temp=file.with_suffix('.ime.new')
        temp.write_bytes(buf)
        temp.replace(file)
    return pkg,dropped
base.stage=stage
old_check=base.check_content
def check(pkg,co):
    names=old_check(pkg,co)
    for folder,(_,after,_) in MENU.items():
        if base.sha256(P(pkg)/folder/'SogouPY.ime').upper()!=after:
            raise ValueError('菜单文件不匹配 '+folder)
    preview=P(pkg)/'ProgramFiles'/ver/'FlashPreview'
    assert len(list(preview.glob('*')))==14
    assert (preview.parent/'FlashSkinPreview.ini').read_bytes()==(orig/'FlashSkinPreview.ini').read_bytes()
    for f in (orig/'FlashPreview').glob('*'):assert (preview/f.name).read_bytes()==f.read_bytes()
    for rel in [f'ProgramFiles/{ver}/{x}' for x in ['SGTool.exe','UIPlugin.dll','ImageMagik.dll']]:
        assert base.sha256(P(pkg)/rel)==base.sha256(orig/P(rel).name)
    for n in ['SGMyInput.exe','SGWebRender.exe','SGMiniBrowserHelperHost.dll']:
        assert not (P(pkg)/'ProgramFiles'/ver/n).exists()
        assert (P(pkg)/'Cloud'/n).is_file()==co
    if co:
        assert len(base.CLOUD_RUNTIME) == 12, '16.11 可加组件版需完整的云运行库'
        for f in ['SogouCloud.exe','networkbase.dll','SGCurlHelper.dll','UserExportDll64.dll','Data/PersonalCenter.ini','sgim_gd_cloud_ca_convert.bin','skin_recommend.cupf']:
            assert 'Cloud/'+f in names,f
        for f,m in [('SogouCloud.exe',0x8664),('networkbase.dll',0x8664),('userNetSchedule.exe',0x14c),('UserExportDll64.dll',0x8664),('UserExportDll.dll',0x14c)]:
            b=(P(pkg)/'Cloud'/f).read_bytes()
            assert struct.unpack_from('<H',b,struct.unpack_from('<I',b,60)[0]+4)[0]==m,f
    assert not any('skinbox' in f.lower() or 'cloudlogin' in f.lower() for f in names)
    return names
base.check_content=check
if __name__=='__main__':base.main()