"""Exercise Sparkle end-to-end with a throwaway host, loopback server and key."""
import argparse
import functools
import http.server
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'Tools'))
from appcast import make_feed, sparkle, verify_signatures


class Server(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def invoke(*argv):
    subprocess.run(argv, check=True, stdout=subprocess.DEVNULL)


def build(host, metadata, binary, sdk):
    (host / 'Contents/MacOS').mkdir(parents=True)
    (host / 'Contents/Resources').mkdir()
    shutil.copy(binary, host / 'Contents/MacOS/Probe')
    (host / 'Contents/Info.plist').write_bytes(plistlib.dumps(metadata))
    invoke('Tools/embed-sparkle.sh', sdk, host, '-')
    # This test-only identity is never used by build.sh or by the publisher.
    invoke('codesign', '--force', '--sign', '-', host)
    invoke('codesign', '--verify', '--deep', '--strict', host)


def run(tmp, sdk, server, legacy):
    info = plistlib.loads(Path('Resources/Info.plist').read_bytes())
    target = info['CFBundleVersion']
    if legacy:
        previous, version = '7', '0.4.3'
    else:
        item = ET.parse('docs/appcast.xml').find('channel/item')
        previous = item.findtext(sparkle('version'))
        version = item.findtext(sparkle('shortVersionString'))
        if previous == target:
            # Immediately after publication the live feed already points to this build.
            previous, version = '9', '0.5.0'
    if int(previous) >= int(target):
        raise SystemExit('Expected an earlier starting build for the Sparkle probe.')
    print(f'Isolated Sparkle host {version} ({previous}) → {info["CFBundleShortVersionString"]} ({target})', flush=True)
    test_id = 'local.lenslate.SparkleTest.' + uuid.uuid4().hex
    prefix = 'http://127.0.0.1:' + str(server.server_port) + '/'
    key, public = subprocess.check_output([
        'swift', '-module-cache-path', '.build/cache', '-e',
        'import CryptoKit; let k = Curve25519.Signing.PrivateKey(); '
        'print(k.rawRepresentation.base64EncodedString()); '
        'print(k.publicKey.rawRepresentation.base64EncodedString())'
    ]).splitlines()
    info.update(ProbeTarget=target, CFBundleIdentifier=test_id, CFBundleName='LenslateProbe', CFBundleDisplayName='LenslateProbe',
                CFBundleExecutable='Probe', SUPublicEDKey=public.decode(), SUFeedURL=prefix + 'appcast.xml',
                SUEnableAutomaticChecks=False, LSUIElement=True,
                NSAppTransportSecurity={'NSAllowsLocalNetworking': True})
    info.pop('CFBundleIconFile', None)
    binary = tmp / 'probe'
    invoke('clang', '-fobjc-arc', '-F', sdk, '-framework', 'Sparkle', '-framework', 'AppKit',
           '-Wl,-rpath,@executable_path/../Frameworks', 'Tests/UpdateProbe.m', '-o', binary)
    host = tmp / 'installed/LenslateProbe.app'
    image = tmp / 'source/LenslateProbe.app'
    build(host, dict(info, CFBundleVersion=previous, CFBundleShortVersionString=version), binary, sdk)
    build(image, info, binary, sdk)
    archive = tmp / 'web/Probe.dmg'
    invoke('hdiutil', 'create', '-quiet', '-format', 'UDZO', '-volname', 'LenslateProbe',
           '-srcfolder', image.parent, archive)
    feed = tmp / 'web/appcast.xml'
    make_feed(info, archive, prefix, '仅用于本机更新测试', feed, sdk, test_key=key)
    verify_signatures(info, feed, archive)
    log = host.parent / 'result.log'

    def check(expected):
        log.write_text('')
        # Own the initial child so a startup failure cannot leave a probe running.
        # The relaunch must still be performed by Sparkle itself.
        process = subprocess.Popen([host / 'Contents/MacOS/Probe'], cwd=tmp)
        try:
            deadline = time.monotonic() + 70
            while time.monotonic() < deadline:
                report = log.read_text()
                if expected in report or 'error ' in report or 'current' in report:
                    break
                if process.poll() is not None and 'ready' not in report:
                    report = log.read_text()
                    break
                time.sleep(.25)
            if process.wait(timeout=8) != 0:
                raise SystemExit('Probe exited early: ' + report[:500])
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
        if expected not in report:
            print(report[:900], flush=True)
            raise SystemExit('Sparkle test failed, expected ' + expected)
        print(' → '.join(line[:35] for line in report.splitlines()[:10]), flush=True)
        return report

    # Verify the "already current" case with a valid feed for the same build.
    current = tmp / 'web/current.xml'
    old = tmp / 'web/Current.dmg'
    invoke('hdiutil', 'create', '-quiet', '-format', 'UDZO', '-volname', 'CurrentProbe',
           '-srcfolder', host.parent, old)
    make_feed(info, old, prefix, '当前已是最新版', current, sdk, test_key=key)
    verify_signatures(info, current, old)
    original = feed.read_bytes()
    feed.write_bytes(current.read_bytes())
    assert 'downloading' not in check('current')
    # Same-length changes must be rejected by the updater before installation.
    feed.write_bytes(original.replace(b'LenslateProbe', b'LenslateProbx', 1))
    report = check('error ')
    assert '1000' in report and 'found ' not in report and 'downloading' not in report
    feed.write_bytes(original)
    with archive.open('r+b') as f:
        byte = f.read(1)
        f.seek(0)
        f.write(bytes([byte[0] ^ 1]))
    report = check('error ')
    assert '4005' in report and 'downloading' in report and 'ready' not in report
    with archive.open('r+b') as f:
        f.write(byte)
    report = check('launched ' + target)
    assert all(word in report for word in ['launched ' + previous,'found ' + target,'downloading','ready'])
    assert plistlib.loads((host / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == target
    invoke('codesign', '--verify', '--deep', '--strict', host)
    print(f'Sparkle update and relaunch passed for isolated build {previous} → {target}.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--from-043', action='store_true', help='从首个支持 Sparkle 的版本开始')
    args = parser.parse_args()
    os.chdir(ROOT)
    sdk = Path(subprocess.check_output(['Tools/sparkle.sh'], text=True).strip())
    # The relaunched test app must not need access to the user's Documents folder.
    with tempfile.TemporaryDirectory(prefix='lenslate-update-test.') as work:
        tmp = Path(work)
        (tmp / 'web').mkdir()
        handler = functools.partial(Server, directory=str(tmp / 'web'))
        with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                run(tmp, sdk, server, args.from_043)
            finally:
                server.shutdown()
