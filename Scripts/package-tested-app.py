from pathlib import Path
import os
import subprocess, tempfile, shutil, hashlib, json, plistlib, difflib, datetime
root=Path(os.environ.get('MUSELINK_ROOT', Path(__file__).resolve().parent.parent))
app=root/'.build-cache/MuseLinkMac.app'
out=Path(os.environ.get('MUSELINK_OUTPUT_DIR', str(root/'dist')))
suffix=os.environ.get('MUSELINK_PACKAGE_SUFFIX', '').strip()
out.mkdir(parents=True, exist_ok=True)
evidence=root/'Evidence/packaging'
evidence.mkdir(parents=True,exist_ok=True)
log=evidence/'verification.log'
log.write_text('Packaging the existing tested app; no rebuild or signing.\n',encoding='utf-8')
def run(args):
    p=subprocess.run([str(a) for a in args],capture_output=True,text=True)
    with log.open('a') as f:
        f.write('\nCOMMAND: '+repr([str(a) for a in args])+'\n'+p.stdout+p.stderr+'\nEXIT: '+str(p.returncode)+'\n')
    print(p.stdout+p.stderr,flush=True)
    if p.returncode: raise RuntimeError(f'Command failed: {args[0]} (exit {p.returncode}); see {log}')
    return p.stdout

def verify_code_state(path):
    """Accept either an intentionally unsigned build or a real signature.

    Ad-hoc signatures are explicitly rejected: they are neither a release
    identity nor a useful substitute for Developer ID/notarization.
    """
    p=subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict','--verbose=2',str(path)],capture_output=True,text=True)
    output=p.stdout+p.stderr
    if p.returncode == 0:
        detail=subprocess.run(['/usr/bin/codesign','-dv','--verbose=4',str(path)],capture_output=True,text=True).stderr
        if 'Authority=Ad Hoc' in detail or 'Signature=adhoc' in detail:
            raise RuntimeError('Ad-hoc signing is not accepted; use a real identity or leave the app unsigned.')
        with log.open('a') as f: f.write('\nSIGNATURE: real code signature verified for '+str(path)+'\n')
        return
    if 'code object is not signed at all' in output or 'code object is not signed' in output:
        with log.open('a') as f: f.write('\nSIGNATURE: intentionally unsigned build accepted for '+str(path)+'\n')
        return
    raise RuntimeError('Code signature verification failed for '+str(path)+': '+output)

def manifest(folder):
    return {str(p.relative_to(folder)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(folder.rglob('*')) if p.is_file()}

before=manifest(app)
(evidence/'app-original-sha256.json').write_text(json.dumps(before,indent=2)+'\n')
info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
name='MuseLinkMac-'+info['CFBundleShortVersionString']+('-'+suffix if suffix else '')+'-universal'
verify_code_state(app)
run(['/usr/bin/lipo','-info',app/'Contents/MacOS/MuseLinkMac'])
with tempfile.TemporaryDirectory(prefix='muselink-package-') as tmp:
    tmp=Path(tmp)
    payload=tmp/'payload'; payload.mkdir()
    run(['/usr/bin/ditto',app,payload/'MuseLinkMac.app'])
    assert manifest(payload/'MuseLinkMac.app')==before
    install_note=out/'安装说明.txt'
    if not install_note.exists():
        install_note.write_text('''MuseLinkMac v1.2.0 build（macOS 13+，Apple Silicon / Intel 通用版）

本构建保持未签名，不使用 ad-hoc signing。首次打开请在 Finder 中右键 App → 打开，并按 macOS 提示确认。

本版本将远程桌面命令改为“SSH → MuseLinkMac 本地网关 → agent-desktop”：SSH 子进程只作转发，常驻 MuseLinkMac 负责启动 agent-desktop。向导和 status 会显示 Accessibility、Screen Recording、Automation 三项状态；unknown 不等于 granted。

agent-desktop 会优先使用 MuseLinkMac.app/Contents/Helpers/agent-desktop；若安装位置不可写，则使用 ~/Library/Application Support/MuseLinkMac/tools/agent-desktop 这一固定兼容路径。新通道只需给 MuseLinkMac 授予辅助功能和屏幕录制，不要把 sshd-keygen-wrapper 或 SSH 启动的裸 CLI 当成授权对象。

本包未包含 agent-desktop 上游二进制；可在向导中下载并校验官方 v1.4.0 包。Tailscale Standalone、App Store 和 Homebrew 形态请分别由用户实测。

控制端请使用连接 Markdown 里给出的 MuseLinkMac --remote-agent status/screenshot 命令。截图含私人内容，请勿上传到公开位置。DMG 与 ZIP 内均为本次构建的同一份 App；首次运行前请阅读向导与 README 的权限风险说明。
''', encoding='utf-8')
    shutil.copy2(install_note,payload/'安装说明.txt')
    (payload/'Applications').symlink_to('/Applications')
    dmg=out/(name+'.dmg')
    zipped=out/(name+'.zip')
    assert not dmg.exists() and not zipped.exists(), 'Package already exists; preserve it before rerunning.'
    run(['/usr/bin/hdiutil','create','-volname','MuseLinkMac','-srcfolder',payload,'-format','UDZO','-ov','-o',dmg])
    run(['/usr/bin/ditto','-c','-k','--sequesterRsrc','--keepParent',payload/'MuseLinkMac.app',zipped])
    run(['/usr/bin/hdiutil','verify',dmg])
    mount=tmp/'mounted'; mount.mkdir()
    run(['/usr/bin/hdiutil','attach','-readonly','-nobrowse','-mountpoint',mount,dmg])
    try:
        assert manifest(mount/'MuseLinkMac.app')==before, 'DMG app content mismatch'
        assert (mount/'Applications').is_symlink()
        assert (mount/'安装说明.txt').read_bytes()==(out/'安装说明.txt').read_bytes()
        verify_code_state(mount/'MuseLinkMac.app')
    finally:
        run(['/usr/bin/hdiutil','detach',mount])
    extract=tmp/'zip-extracted'
    run(['/usr/bin/ditto','-x','-k',zipped,extract])
    assert manifest(extract/'MuseLinkMac.app')==before, 'ZIP app content mismatch'
    verify_code_state(extract/'MuseLinkMac.app')
    assert manifest(app)==before, 'Original app changed'
    sums=[]
    for artifact in (dmg,zipped):
        sums.append(hashlib.sha256(artifact.read_bytes()).hexdigest()+'  '+artifact.name)
    (out/'SHA256SUMS.txt').write_text('\n'.join(sums)+'\n')
with log.open('a') as f: f.write('\nPASS: DMG and ZIP app contents match the original tested app byte for byte; both extracted app signatures verify; original remains unchanged.\n')
print('PACKAGING VERIFIED',flush=True)
print('\n'.join(str(p) for p in sorted(out.iterdir())),flush=True)
